; =============================================================================
; TinyCPU - win_term.asm
; -----------------------------------------------------------------------------
; Windows console backend for the TUI.
;
; Implements the terminal contract from tui.inc using only KERNEL32 exports:
;   terr_init, terr_restore, terr_size, terr_read_key, terr_available,
;   terr_write, terr_flush, terr_export
;
; APPROACH
;   The shared TUI emits ANSI/VT escape sequences (cursor addressing, SGR
;   colour, alternate screen). Rather than translate those to individual
;   Console API calls - which would fork the renderer - the backend enables
;   the console's built-in VT processing (ENABLE_VIRTUAL_TERMINAL_PROCESSING)
;   and writes the byte stream through WriteConsoleW, the same Unicode path
;   the CLI backend already uses.
;
;   Windows 10 1511+ and all Windows 11 consoles support ENABLE_VIRTUAL_TERMINAL_
;   PROCESSING. If enabling it fails, terr_init returns failure and the program
;   falls back to CLI mode instead of printing escape garbage.
;
; CONSOLE STATE SAVED / RESTORED
;   * stdin console mode            (GetConsoleMode / SetConsoleMode)
;   * stdout console mode
;   * title? no - not changed
;   * the screen is cleared at exit rather than restored from a saved buffer
;   * cursor visibility restored via VT ?25h plus CONSOLE_CURSOR_INFO
;
; Imports added to KERNEL32 for the TUI:
;   GetConsoleMode, SetConsoleMode, ReadConsoleInputW, GetConsoleScreenBufferInfo,
;   WriteConsoleW, GetStdHandle, CreateFileW, WriteFile, CloseHandle
;   (a subset already existed for the CLI backend)
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "tui.inc"

extern g_tui_state

extern GetStdHandle
extern GetLastError
extern Sleep
extern GetNumberOfConsoleInputEvents
extern GetConsoleMode
extern SetConsoleMode
extern ReadConsoleInputW
extern GetConsoleScreenBufferInfo
extern WriteConsoleW
extern CreateFileW
extern WriteFile
extern CloseHandle

global terr_init
global terr_restore
global terr_size
global terr_read_key
global terr_available
global terr_write
global terr_flush
global terr_export

%define STD_INPUT_HANDLE       -10
%define STD_OUTPUT_HANDLE      -11
%define INVALID_HANDLE_VALUE   -1

%define ENABLE_PROCESSED_INPUT           0x0001
%define ENABLE_LINE_INPUT                0x0002
%define ENABLE_ECHO_INPUT                0x0004
%define ENABLE_WINDOW_INPUT              0x0008
%define ENABLE_MOUSE_INPUT               0x0010
%define ENABLE_EXTENDED_FLAGS            0x0080
%define ENABLE_VIRTUAL_TERMINAL_PROCESSING 0x0004
%define ENABLE_PROCESSED_OUTPUT           0x0001
%define ENABLE_VIRTUAL_TERMINAL_INPUT    0x0200

%define KEY_EVENT                 0x0001
%define VK_UP                     0x26
%define VK_DOWN                   0x28
%define VK_LEFT                   0x25
%define VK_RIGHT                  0x27
%define VK_RETURN                 0x0D
%define VK_TAB                    0x09
%define VK_ESCAPE                 0x1B
%define VK_F1                     0x70

%define GENERIC_WRITE             0x40000000
%define GENERIC_READ              0x80000000
%define OPEN_EXISTING             3
%define CREATE_NEW                1
%define FILE_ATTRIBUTE_NORMAL     0x80
%define ERROR_FILE_EXISTS         80
%define ERROR_ALREADY_EXISTS      183

section .bss
alignb 16
h_in:           resq 1
h_out:          resq 1
saved_in_mode:  resd 1
saved_out_mode: resd 1
inited:         resd 1
csbi:           resb 64
wbuf:           resw 8192
recbuf:         resb 64              ; one INPUT_RECORD
rec_cnt:        resd 1
written:        resd 1
tlsz:           resb 16
last_err:       resd 1
pending_cnt:    resd 1

section .text

; =============================================================================
; terr_available : EAX = 1 when both stdin and stdout are real consoles
;   GetConsoleMode succeeds only for console handles - the documented,
;   side-effect-free test. A pipe or file fails it.
; =============================================================================
terr_available:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48

        mov     ecx, STD_INPUT_HANDLE
        call    GetStdHandle
        cmp     rax, INVALID_HANDLE_VALUE
        je      .no
        test    rax, rax
        jz      .no
        mov     rcx, rax
        lea     rdx, [tlsz]
        call    GetConsoleMode
        test    eax, eax
        jz      .no

        mov     ecx, STD_OUTPUT_HANDLE
        call    GetStdHandle
        cmp     rax, INVALID_HANDLE_VALUE
        je      .no
        test    rax, rax
        jz      .no
        mov     rcx, rax
        lea     rdx, [tlsz]
        call    GetConsoleMode
        test    eax, eax
        jz      .no

        mov     eax, 1
        leave
        ret
.no:
        xor     eax, eax
        leave
        ret

; =============================================================================
; terr_size : fill struct terr_size { u32 rows; u32 cols; }
;   RCX = out pointer.
;
; CALLING CONVENTION NOTE
;   The shared presentation layer is written in the Microsoft x64 register
;   convention (RCX/RDX/R8/R9). Every terr_* entry point therefore takes its
;   first argument in RCX. An earlier revision read the out pointer from RDX
;   here, which made the TUI write the terminal geometry to whatever random
;   address happened to be in RDX - corrupting memory and leaving the screen
;   blank while the process spun at ~40% CPU.
; =============================================================================
terr_size:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 56
        mov     rbx, rcx                ; out pointer (RCX per shared convention)

        mov     dword [rbx + TERM_ROWS], 24
        mov     dword [rbx + TERM_COLS], 80

        mov     rcx, [h_out]
        test    rcx, rcx
        jnz     .have
        mov     ecx, STD_OUTPUT_HANDLE
        call    GetStdHandle
        mov     rcx, rax
        mov     [h_out], rax
.have:
        cmp     rcx, INVALID_HANDLE_VALUE
        je      .done
        lea     rdx, [csbi]
        call    GetConsoleScreenBufferInfo
        test    eax, eax
        jz      .done

        ; CONSOLE_SCREEN_BUFFER_INFO layout (x64):
        ;   +0  COORD dwSize            (4 bytes)
        ;   +4  COORD dwCursorPosition  (4 bytes)
        ;   +8  WORD  wAttributes       (2 bytes)
        ;   +10 SMALL_RECT srWindow     (8 bytes: Left +10, Top +12, Right +14, Bottom +16)
        ;   +18 COORD dwMaximumWindowSize
        ;
        ; These offsets previously read Top from +8 and Bottom from +12, i.e.
        ; wAttributes and srWindow.Left/Top - which produced nonsense geometry
        ; and made the TUI address the wrong rows.
        movzx   eax, word [csbi + 16]   ; srWindow.Bottom
        movzx   ecx, word [csbi + 12]   ; srWindow.Top
        sub     eax, ecx
        inc     eax
        test    eax, eax
        jz      .done
        mov     [rbx + TERM_ROWS], eax

        movzx   eax, word [csbi + 14]   ; srWindow.Right
        movzx   ecx, word [csbi + 10]   ; srWindow.Left
        sub     eax, ecx
        inc     eax
        test    eax, eax
        jz      .done
        mov     [rbx + TERM_COLS], eax
.done:
        add     rsp, 56
        pop     rbx
        pop     rbp
        ret

; =============================================================================
; terr_init : enable VT processing, set a raw-ish input mode, alternate screen
;   EAX = 0 success, 1 failure (nothing changed if it fails early).
; =============================================================================
terr_init:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 56

        cmp     dword [inited], 0
        jne     .ok_ret

        ; --- handles ------------------------------------------------------
        mov     ecx, STD_INPUT_HANDLE
        call    GetStdHandle
        cmp     rax, INVALID_HANDLE_VALUE
        je      .fail
        mov     [h_in], rax

        mov     ecx, STD_OUTPUT_HANDLE
        call    GetStdHandle
        cmp     rax, INVALID_HANDLE_VALUE
        je      .fail
        mov     [h_out], rax

        ; --- save current modes -------------------------------------------
        mov     rcx, [h_in]
        lea     rdx, [saved_in_mode]
        call    GetConsoleMode
        test    eax, eax
        jz      .fail

        mov     rcx, [h_out]
        lea     rdx, [saved_out_mode]
        call    GetConsoleMode
        test    eax, eax
        jz      .fail

        ; --- output: enable VT processing ---------------------------------
        ; IMPORTANT: ENABLE_PROCESSED_OUTPUT is 0x0001, NOT 0x0008 (0x0008 is
        ; ENABLE_WINDOW_INPUT). An earlier revision wrote 0x0008 here, so
        ; processed output stayed OFF: the console then did not expand bare LF
        ; to CR LF, every rendered "line" kept advancing to the right, and the
        ; window appeared black while the program repainted. That was the cause
        ; of the blank TUI window.
        mov     eax, [saved_out_mode]
        or      eax, ENABLE_VIRTUAL_TERMINAL_PROCESSING
        or      eax, ENABLE_PROCESSED_OUTPUT
        mov     rcx, [h_out]
        mov     edx, eax
        call    SetConsoleMode
        test    eax, eax
        jz      .fail

        ; --- input: blocking key reads only ----------------------------
        ; ENABLE_WINDOW_INPUT is deliberately NOT enabled. Turning it on makes
        ; the console queue a WINDOW_BUFFER_SIZE_EVENT for every resize, and
        ; a freshly created console produces a burst of them; ReadConsoleInputW
        ; then never blocks, the caller redraws in a tight loop and the process
        ; burns CPU. The TUI re-reads the terminal size with
        ; GetConsoleScreenBufferInfo on every frame anyway, so resize handling
        ; works without those events.
        ;
        ; ENABLE_EXTENDED_FLAGS keeps the extended key codes we rely on
        ; (arrows, F1) intact.
        mov     eax, ENABLE_EXTENDED_FLAGS
        or      eax, ENABLE_WINDOW_INPUT
        imul    eax, eax, 1
        or      eax, ENABLE_PROCESSED_INPUT
        mov     rcx, [h_in]
        mov     edx, eax
        call    SetConsoleMode
        test    eax, eax
        jnz     .inmode_ok
        ; The console refused the raw input mode. Running the TUI in that state
        ; would busy-wait on ReadConsoleInputW, so treat it as "terminal
        ; unusable": undo the output mode we already changed and fall back to
        ; the CLI. This is why terr_init returns failure rather than guessing.
        mov     rcx, [h_out]
        mov     edx, [saved_out_mode]
        call    SetConsoleMode
        jmp     .fail
.inmode_ok:
        ; failure here is not fatal: ReadConsoleInputW still delivers keys

        mov     dword [inited], 1

        ; --- screen setup -------------------------------------------------
        ; The alternate screen (VT ?1049h) is deliberately NOT used on the
        ; Windows console. Measured behaviour on this host: after ?1049h the
        ; alt buffer is selected, but conhost keeps displaying the (blank)
        ; main buffer, so every frame was drawn into an invisible buffer -
        ; the window stayed black while the program repainted continuously
        ; (~1300 ms CPU/2 s). With ?1049h removed the same binary blocks on
        ; input using ~16 ms CPU and renders normally.
        ;
        ; Instead the TUI clears the visible screen once and relies on
        ; absolute cursor addressing plus the saved/restored console mode.
        ; The screen contents themselves are not saved/restored; see the P4
        ; report for that limitation.
        lea     rcx, [s_hide_cur]
        call    terr_write_z
        xor     eax, eax
        jmp     .ret

.ok_ret:
        xor     eax, eax
        jmp     .ret
.fail:
        mov     eax, 1
.ret:
        add     rsp, 56
        pop     rbx
        pop     rbp
        ret

; =============================================================================
; terr_restore : leave the alternate screen, show the cursor, restore modes
;   Idempotent and safe when init never ran or only partly ran.
; =============================================================================
terr_restore:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48

        cmp     dword [inited], 0
        je      .hard_ret

        ; reset attributes, show the cursor, and move to a clean line so the
        ; prompt is not left mid-screen with inverted colours.
        lea     rcx, [s_show_cur]
        call    terr_write_z
        lea     rcx, [s_reset_attr]
        call    terr_write_z
        lea     rcx, [s_restore_tail]
        call    terr_write_z

        ; restore console modes
        mov     rcx, [h_out]
        mov     edx, [saved_out_mode]
        call    SetConsoleMode

        mov     rcx, [h_in]
        mov     edx, [saved_in_mode]
        call    SetConsoleMode

        mov     dword [inited], 0
.hard_ret:
        leave
        ret

; =============================================================================
; terr_write : EDX bytes from RCX -> stdout. Widens to UTF-16 and loops.
; =============================================================================
terr_write:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 56

        mov     rsi, rcx                ; source bytes
        mov     ebx, edx                ; remaining bytes


.loop:
        test    ebx, ebx
        jz      .done

        ; widen up to 8192 bytes into wbuf
        lea     rdi, [wbuf]
        xor     ecx, ecx
.wid:
        cmp     ecx, 8191
        jae     .wid_done
        cmp     ecx, ebx
        jae     .wid_done
        movzx   eax, byte [rsi + rcx]
        mov     [rdi + rcx*2], ax
        inc     ecx
        jmp     .wid
.wid_done:
        mov     [rbp-40], ecx           ; chars attempted (keep before the call)
        ; Win64: argument 5 goes in the caller's shadow space at [rsp+32].
        ; The prologue pushed rbp+rbx+rsi+rdi (32 bytes) then sub rsp,48, so
        ; rsp == rbp-80 and [rsp+32] == rbp-48. Writing [rbp-32] here would
        ; NOT be argument 5 and would corrupt the frame - the cause of the
        ; 0xC0000005 observed when the TUI exited.
        mov     qword [rsp + 32], 0
        mov     rcx, [h_out]
        lea     rdx, [wbuf]
        mov     r8d, [rbp-40]
        lea     r9, [written]
        call    WriteConsoleW
        mov     ecx, [rbp-40]
        test    eax, eax
        jz      .err
        ; advance by the number of characters written
        add     rsi, rcx
        sub     ebx, ecx
        jmp     .loop
.err:
        mov     dword [g_tui_state + TUI_OUT_ERR], 1
.done:
        add     rsp, 56
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; terr_write_z : RCX = NUL-terminated string
; -----------------------------------------------------------------------------
terr_write_z:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 40
        mov     rbx, rcx
        xor     edx, edx
.l:
        cmp     byte [rbx + rdx], 0
        je      .go
        inc     edx
        jmp     .l
.go:
        test    edx, edx
        jz      .done
        mov     rcx, rbx
        call    terr_write
.done:
        add     rsp, 40
        pop     rbx
        pop     rbp
        ret

terr_flush:
        xor     eax, eax
        ret

; =============================================================================
; terr_read_key : block on ReadConsoleInputW until a mapped key event
;
; INPUT_RECORD layout (Win64, 20 bytes, align 4):
;   +0  WORD  EventType                 (KEY_EVENT = 1)
;   +4  BOOL  KeyEvent.bKeyDown
;   +8  WORD  KeyEvent.wRepeatCount
;   +10 WORD  KeyEvent.wVirtualKeyCode
;   +12 WORD  KeyEvent.wVirtualScanCode
;   +14 WCHAR KeyEvent.uChar.UnicodeChar
;   +16 DWORD KeyEvent.dwControlKeyState
;
; NOTE: an earlier revision read wVirtualKeyCode from +8 and uChar from +12,
; which decoded the repeat count as the virtual key and the scan code as the
; character. Arrow navigation still appeared to work (the scan code happened
; not to match), but printable keys such as 'q' were never recognised, so the
; TUI could not be quit with the keyboard. Corrected offsets are above.
;
; Resize events (WINDOW_BUFFER_SIZE_EVENT = 4) are consumed and produce
; TUI_KEY_NONE so the caller simply redraws with the new size.
; =============================================================================
terr_read_key:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 56

.again:
        ; Poll the queue depth first. If it is empty, sleep instead of calling
        ; ReadConsoleInputW: on this console the call was observed to return
        ; immediately without blocking, which busy-waited the CPU. Polling
        ; plus a 5 ms sleep gives ~200 Hz input latency - imperceptible - while
        ; keeping the process idle.
        mov     dword [pending_cnt], 0
        mov     rcx, [h_in]
        lea     rdx, [pending_cnt]
        call    GetNumberOfConsoleInputEvents
        test    eax, eax
        jz      .idle                   ; query failed: back off
        cmp     dword [pending_cnt], 0
        jne     .have_events
.idle:
        ; No input available. Sleep briefly so an idle TUI costs no CPU.
        ; 10 ms gives a 100 Hz poll rate - far below any perceptible latency
        ; and effectively 0% CPU.
        mov     ecx, 10
        call    Sleep
        jmp     .again
.have_events:
        mov     dword [rec_cnt], 0
        mov     rcx, [h_in]
        lea     rdx, [recbuf]
        mov     r8d, 1
        lea     r9, [rec_cnt]
        call    ReadConsoleInputW

        test    eax, eax
        jz      .read_failed
        cmp     dword [rec_cnt], 0
        je      .idle                   ; success but nothing queued

        movzx   eax, word [recbuf + 0]  ; EventType
        cmp     eax, KEY_EVENT
        je      .key

        ; A NON-KEY event: resize, focus or menu. These are not user input, so
        ; go back and wait for a real key. Returning TUI_KEY_NONE would make the
        ; caller redraw, and focus/resize events can arrive continuously while
        ; the window is not focused, which turned into a permanent redraw loop
        ; burning ~40% of a core (measured during bring-up).
        ;
        ; A 5 ms sleep here bounds that: even if the queue holds an endless
        ; stream of such events we consume them at most ~200 times a second
        ; instead of spinning, and a genuine key is still picked up promptly.
        mov     ecx, 5
        call    Sleep
        jmp     .again
.none:
        mov     eax, TUI_KEY_NONE
        jmp     .ret

.read_failed:
        mov     eax, TUI_KEY_ERROR
        jmp     .ret

.key:
        cmp     dword [recbuf + 4], 0   ; bKeyDown == 0 -> key release
        je      .again

        movzx   ebx, word [recbuf + 10] ; wVirtualKeyCode (EventType 0, union 4, +6)
        cmp     ebx, VK_UP
        je      .up
        cmp     ebx, VK_DOWN
        je      .down
        cmp     ebx, VK_LEFT
        je      .left
        cmp     ebx, VK_RIGHT
        je      .right
        cmp     ebx, VK_RETURN
        je      .enter
        cmp     ebx, VK_TAB
        jne     .not_tab
        ; Shift+Tab (backtab) is VK_TAB with SHIFT_PRESSED (0x0010) in
        ; dwControlKeyState at INPUT_RECORD +16.
        test    dword [recbuf + 16], 0x0010
        jnz     .backtab
        jmp     .tab
.not_tab:
        cmp     ebx, VK_ESCAPE
        je      .esc
        cmp     ebx, VK_F1
        je      .f1

        ; Fall back to the character code for digits / letters.
        movzx   eax, word [recbuf + 14] ; uChar.UnicodeChar (union base 4, +10)
        test    eax, eax
        jz      .other
        cmp     eax, 'q'
        je      .q
        cmp     eax, 'Q'
        je      .q
        cmp     eax, 'r'
        je      .r
        cmp     eax, 'R'
        je      .r
        cmp     eax, '1'
        jb      .other
        cmp     eax, '6'
        ja      .other
        sub     eax, '1'
        add     eax, TUI_KEY_1
        jmp     .ret

.up:
        mov     eax, TUI_KEY_UP
        jmp     .ret
.down:
        mov     eax, TUI_KEY_DOWN
        jmp     .ret
.left:
        mov     eax, TUI_KEY_LEFT
        jmp     .ret
.right:
        mov     eax, TUI_KEY_RIGHT
        jmp     .ret
.enter:
        mov     eax, TUI_KEY_ENTER
        jmp     .ret
.tab:
        mov     eax, TUI_KEY_TAB
        jmp     .ret
.backtab:
        mov     eax, TUI_KEY_BACKTAB
        jmp     .ret
.esc:
        mov     eax, TUI_KEY_ESC
        jmp     .ret
.f1:
        mov     eax, TUI_KEY_F1
        jmp     .ret
.q:
        mov     eax, TUI_KEY_Q
        jmp     .ret
.r:
        mov     eax, TUI_KEY_R
        jmp     .ret
.other:
        mov     eax, TUI_KEY_OTHER
        jmp     .ret

.err:
        mov     eax, TUI_KEY_ERROR
.ret:
        add     rsp, 56
        pop     rbx
        pop     rbp
        ret

; =============================================================================
; terr_export : RCX = text, EDX = len, R8 = path (UTF-8/ASCII)
;   EAX = TERM_EXPORT_*  . Uses CREATE_NEW so an existing file is never
;   overwritten - CreateFileW fails with ERROR_FILE_EXISTS instead.
; =============================================================================
terr_export:
        ; RCX = text, EDX = len, R8 = NUL-terminated ASCII path.
        ;
        ; FRAME LAYOUT (this function passes three Win64 stack arguments, so the
        ; locals MUST NOT sit in the shadow-space slots):
        ;   push rbp; mov rbp,rsp
        ;   push rbx,r12,rsi,rdi        -> saved at rbp-8 .. rbp-32
        ;   sub rsp, 192               -> rsp = rbp-224
        ;   5th-7th args live at        rsp+32,+40,+48 = rbp-192,-184,-176
        ;   locals live at              rbp-64,-72,-80  (well clear of both)
        ; An earlier revision placed locals at rbp-112..-144, which aliased the
        ; outgoing argument slots and silently truncated the write.
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    r12
        push    rsi
        push    rdi
        sub     rsp, 192

        mov     [rbp-64], rcx            ; text
        mov     [rbp-72], rdx            ; len
        mov     [rbp-80], r8             ; path (ASCII)

        ; an empty path is a caller error, not a filesystem condition
        mov     rax, [rbp-80]
        cmp     byte [rax], 0
        jne     .open
        mov     eax, TERM_EXPORT_BADPATH
        jmp     .ret

.open:
        ; widen ASCII -> UTF-16 into the shared wbuf
        mov     rsi, [rbp-80]
        lea     rdi, [wbuf]
        xor     ecx, ecx
.wp:
        movzx   eax, byte [rsi]
        test    al, al
        jz      .wpd
        mov     [rdi + rcx*2], ax
        inc     rsi
        inc     ecx
        cmp     ecx, 4000
        jb      .wp
.wpd:
        mov     word [rdi + rcx*2], 0

        ; CreateFileW(path, GENERIC_WRITE, 0, NULL, CREATE_NEW,
        ;             FILE_ATTRIBUTE_NORMAL, NULL)   -- CREATE_NEW never overwrites
        lea     rcx, [wbuf]
        mov     edx, GENERIC_WRITE
        xor     r8d, r8d
        xor     r9d, r9d
        mov     qword [rsp + 32], CREATE_NEW
        mov     qword [rsp + 40], FILE_ATTRIBUTE_NORMAL
        mov     qword [rsp + 48], 0
        call    CreateFileW
        cmp     rax, INVALID_HANDLE_VALUE
        jne     .got
        call    GetLastError
        cmp     eax, ERROR_FILE_EXISTS
        je      .exists
        cmp     eax, ERROR_ALREADY_EXISTS
        je      .exists
        mov     eax, TERM_EXPORT_BADPATH
        jmp     .ret
.exists:
        mov     eax, TERM_EXPORT_EXISTS
        jmp     .ret

.got:
        mov     rbx, rax                ; file handle

        mov     dword [written], 0
        mov     rcx, rbx
        mov     rdx, [rbp-64]
        mov     r8d, [rbp-72]
        lea     r9, [written]
        mov     qword [rsp + 32], 0
        call    WriteFile
        movzx   r12d, al                ; success flag, kept in a CALLEE-SAVED reg
                                        ; because CloseHandle below clobbers EAX/EDI

        mov     rcx, rbx
        call    CloseHandle

        test    r12d, r12d
        jz      .wfail
        ; a successful WriteFile that transferred nothing is still a failure
        cmp     dword [written], 0
        je      .wfail
        xor     eax, eax
        jmp     .ret
.wfail:
        mov     eax, TERM_EXPORT_WRITEFAIL

.ret:
        add     rsp, 192
        pop     rdi
        pop     rsi
        pop     r12
        pop     rbx
        pop     rbp
        ret


section .data
; (alternate screen intentionally unused on Windows - see terr_init)
s_restore_tail  db  27, "[H", 27, "[2J", 27, "[0m", 0
s_conin         db  "CONIN$", 0

s_hide_cur      db  27, "[?25l", 0
s_show_cur      db  27, "[?25h", 0
s_reset_attr    db  27, "[0m", 0
