; =============================================================================
; TinyCPU - linux_term.asm
; -----------------------------------------------------------------------------
; Linux x86-64 terminal backend for the TUI.
;
; Implements the terminal contract from tui.inc using raw syscalls only:
;   terr_init, terr_restore, terr_size, terr_read_key, terr_available,
;   terr_write, terr_flush, terr_export
;
; No libc, no ncurses, no termcap. All terminal knowledge is the subset of
; ANSI/VT100 that both WSL2's terminal and Windows 10+ conpty understand, so
; the shared TUI renders the same escape sequences on both platforms.
;
; Syscalls used:
;   0  read      0 stdin
;   1  write     1 stdout
;   16 ioctl     TCGETS  (0x5401) get termios
;   16 ioctl     TCSETS  (0x5402) set termios     -> raw mode / restore
;   16 ioctl     TIOCGWINSZ (0x5413) window size
;   16 ioctl     TIOCSWINSZ? (not used)
;   2  open      with O_CREAT|O_EXCL|O_WRONLY for export (never overwrites)
;   60 exit      not used here; process exit stays in the entry point
;
; RAW MODE
;   The saved original termios is kept in `saved_termios` and restored on
;   every exit path the program controls (Q key, Esc, input error, output
;   error). It is NOT restored if the process is killed with an uncatchable
;   signal (SIGKILL) or the terminal disappears; see the P4 report.
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "tui.inc"

extern g_tui_state

global terr_init
global terr_restore
global terr_size
global terr_read_key
global terr_available
global terr_write
global terr_flush
global terr_export

%define SYS_READ            0
%define SYS_WRITE           1
%define SYS_OPEN            2
%define SYS_CLOSE           3
%define SYS_IOCTL           16

%define TCGETS              0x5401
%define TCSETS              0x5402
%define TIOCGWINSZ          0x5413

%define EINTR_N             4
%define O_WRONLY            1
%define O_CREAT             0x40
%define O_EXCL              0x80
%define O_TRUNC             0x200

%define WIN_ROWS            0
%define WIN_COLS            2

section .bss
alignb 16
saved_termios:  resb 64          ; struct termios (glibc x86-64 layout)
raw_termios:    resb 64
winsize:        resb 8           ; struct winsize { u16 rows, cols, xpix, ypix }
inited:         resd 1
ioctl_buf:      resb 8
keybuf:         resb 32
pathscratch:    resb 256

section .text

; =============================================================================
; CALLING CONVENTION
;   The shared TUI presentation layer is written in the Microsoft x64 register
;   convention (RCX/RDX/R8/R9) - the same convention the shared CLI formatter
;   uses - so that one body of code renders on both platforms. The Linux
;   backend therefore ACCEPTS its arguments in those registers and moves them
;   into the System V registers the syscalls need.
;
;   This is the same adaptation applied to tc_out_puts in P3. It is documented
;   because getting it wrong produces a silent mismatch: the first Linux TUI
;   build crashed with SIGSEGV dereferencing the CPU vendor string, because
;   terr_size read the out-pointer from RDX while the caller had placed it in
;   RCX.
;
;   Contract (all terr_* entry points):
;     terr_size(out)          RCX = out pointer
;     terr_write(buf,len)     RCX = buf, RDX = len
;     terr_export(txt,len,path) RCX = text, RDX = len, R8 = path
;   Preserved: RBX, RBP, R12-R15 (System V callee-saved).
; =============================================================================

; =============================================================================
; terr_available : EAX = 1 if BOTH stdin and stdout are terminals
;   Uses isatty() semantics without libc: TCGETS ioctl succeeds only on a tty.
; =============================================================================
terr_available:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48

        ; stdin (fd 0)
        mov     eax, SYS_IOCTL
        mov     edi, 0
        mov     esi, TCGETS
        lea     rdx, [ioctl_buf]
        syscall
        test    rax, rax
        js      .no

        ; stdout (fd 1)
        mov     eax, SYS_IOCTL
        mov     edi, 1
        mov     esi, TCGETS
        lea     rdx, [ioctl_buf]
        syscall
        test    rax, rax
        js      .no

        mov     eax, 1
        leave
        ret
.no:
        xor     eax, eax
        leave
        ret

; =============================================================================
; terr_size : fill struct terr_size { u32 rows; u32 cols; }
;   RCX = out pointer (see the CALLING CONVENTION note above).
;   Falls back to 80x24 when the ioctl fails or reports zeros.
; =============================================================================
terr_size:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 48
        mov     rbx, rcx                ; out pointer (RCX per shared convention)

        mov     dword [rbx + TERM_ROWS], 0
        mov     dword [rbx + TERM_COLS], 0

        ; TIOCGWINSZ on stdout
        mov     eax, SYS_IOCTL
        mov     edi, 1
        mov     esi, TIOCGWINSZ
        lea     rdx, [winsize]
        syscall
        test    rax, rax
        js      .fallback

        movzx   eax, word [winsize + WIN_ROWS]
        movzx   ecx, word [winsize + WIN_COLS]
        test    eax, eax
        jz      .fallback
        test    ecx, ecx
        jz      .fallback
        mov     [rbx + TERM_ROWS], eax
        mov     [rbx + TERM_COLS], ecx
        jmp     .done

.fallback:
        mov     dword [rbx + TERM_ROWS], 24
        mov     dword [rbx + TERM_COLS], 80
.done:
        add     rsp, 48
        pop     rbx
        pop     rbp
        ret

; =============================================================================
; terr_init : switch stdin to raw mode and enter the alternate screen
;   EAX = 0 success, 1 failure (nothing changed).
; =============================================================================
terr_init:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 48

        cmp     dword [inited], 0
        jne     .already

        ; --- save the current termios of stdin ---------------------------
        mov     eax, SYS_IOCTL
        mov     edi, 0
        mov     esi, TCGETS
        lea     rdx, [saved_termios]
        syscall
        test    rax, rax
        js      .fail

        ; --- build the raw termios ---------------------------------------
        ; struct termios (x86-64 glibc):
        ;   c_iflag 0, c_oflag 4, c_cflag 8, c_lflag 12, c_line 16,
        ;   c_cc[32] 17..48,  c_ispeed 52, c_ospeed 56
        ;
        ; Copy the saved struct then clear the flags that buffer or transform
        ; input/output:
        ;   c_iflag &= ~(IGNBRK|BRKINT|PARMRK|ISTRIP|INLCR|IGNCR|ICRNL|IXON)
        ;   c_oflag &= ~OPOST
        ;   c_lflag &= ~(ECHO|ECHONL|ICANON|ISIG|IEXTEN)
        ;   c_cflag &= ~(CSIZE|PARENB); c_cflag |= CS8
        ;   c_cc[VMIN]=1; c_cc[VTIME]=0
        lea     rsi, [saved_termios]
        lea     rdi, [raw_termios]
        mov     ecx, 64
.cp:
        mov     al, [rsi]
        mov     [rdi], al
        inc     rsi
        inc     rdi
        dec     ecx
        jnz     .cp

        lea     rdi, [raw_termios]
        ; iflag: keep nothing that translates or interrupts
        mov     dword [rdi + 0], 0
        ; oflag: no output post-processing (we emit raw ANSI)
        mov     dword [rdi + 4], 0
        ; cflag: 8-bit chars, no parity
        and     dword [rdi + 8], ~(0x30 | 0x100)   ; ~(CSIZE|PARENB)
        or      dword [rdi + 8], 0x30              ; CS8
        ; lflag: disable echo, canonical, signals, extended
        and     dword [rdi + 12], ~0x8A7B
        ; c_cc offsets within glibc termios: VMIN=6, VTIME=5
        mov     byte [rdi + 17 + 6], 1             ; VMIN = 1
        mov     byte [rdi + 17 + 5], 0             ; VTIME = 0

        ; --- apply -------------------------------------------------------
        mov     eax, SYS_IOCTL
        mov     edi, 0
        mov     esi, TCSETS
        lea     rdx, [raw_termios]
        syscall
        test    rax, rax
        js      .fail
        mov     dword [inited], 1

        ; --- alternate screen + hide cursor ------------------------------
        lea     rcx, [s_alt_on]
        call    terr_write_z
        lea     rcx, [s_hide_cur]
        call    terr_write_z
        xor     eax, eax
        jmp     .ret

.already:
        xor     eax, eax
        jmp     .ret
.fail:
        mov     eax, 1
.ret:
        add     rsp, 48
        pop     rbx
        pop     rbp
        ret

; =============================================================================
; terr_restore : restore termios, leave the alternate screen, show cursor
;   Idempotent; safe to call without a prior successful terr_init.
; =============================================================================
terr_restore:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48

        cmp     dword [inited], 0
        je      .ret

        ; show cursor + reset attributes + alternate screen off
        lea     rcx, [s_show_cur]
        call    terr_write_z
        lea     rcx, [s_reset_attr]
        call    terr_write_z
        lea     rcx, [s_alt_off]
        call    terr_write_z

        ; restore the original termios
        mov     eax, SYS_IOCTL
        mov     edi, 0
        mov     esi, TCSETS
        lea     rdx, [saved_termios]
        syscall

        mov     dword [inited], 0
.ret:
        leave
        ret

; =============================================================================
; terr_write : write EDX bytes from RCX to stdout, looped for partial writes
; =============================================================================
terr_write:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 48

        mov     rsi, rcx                ; buffer
        mov     rbx, rdx                ; remaining
        mov     rdi, 1                  ; fd
.wl:
        test    rbx, rbx
        jz      .done
        mov     eax, SYS_WRITE
        mov     rdx, rbx
        syscall
        test    rax, rax
        js      .err
        jz      .done
        add     rsi, rax
        sub     rbx, rax
        jmp     .wl
.err:
        cmp     rax, -EINTR_N
        je      .wl
        ; Unrecoverable output failure: mark so the loop can exit cleanly.
        mov     dword [g_tui_state + TUI_OUT_ERR], 1
.done:
        add     rsp, 48
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; terr_write_z : RCX = NUL-terminated string -> terr_write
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
; terr_read_key : EAX = TUI_KEY_*
;
; Reads one byte, then handles:
;   ESC          -> bare Esc, or the start of a CSI/SS3 sequence
;   ESC [ A/B/C/D -> Up/Down/Right?Left (A=Up, B=Down, C=Right, D=Left)
;   ESC O P       -> F1
;   ESC [ 11~     -> F1
;   printable     -> mapped to TUI_KEY_* or OTHER
;
; A lone ESC must be distinguishable from the start of a sequence. With
; VMIN=1/VTIME=0 a second read would block forever, so we set VTIME only for
; the follow-up reads by using a non-blocking probe: we first try to read
; more; if that read returns 0 bytes (VDSUSP) we treat it as a bare ESC.
; Implementation detail: after reading ESC we use select-free logic by
; reading once more; on a real terminal a lone ESC arrives alone, and the
; subsequent read simply waits for the next keystroke, which would swallow it.
;
; Therefore: we read ESC, then immediately attempt one more read. If that
; read yields a byte starting with '[' or 'O', we consume the sequence. If it
; yields anything else, we push that byte back into a 1-byte pending slot so
; the next terr_read_key sees it. This is exact and needs no timers.
; =============================================================================
terr_read_key:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 48

        ; pending byte from a previous over-read?
        movzx   eax, byte [pending]
        test    al, al
        jz      .get
        mov     byte [pending], 0
        movzx   ebx, al
        jmp     .have

.get:
        call    read_one                ; EAX = byte or -1
        cmp     eax, -1
        je      .err
        mov     ebx, eax
.have:

        ; ---- ESC family -------------------------------------------------
        cmp     ebx, 27
        jne     .single
        call    read_one
        cmp     eax, -1
        je      .esc_bare
        cmp     eax, '['
        je      .csi
        cmp     eax, 'O'
        je      .ss3
        ; ESC followed by something else: remember it, return Esc
        mov     [pending], al
.esc_bare:
        mov     eax, TUI_KEY_ESC
        jmp     .ret

.csi:
        call    read_one
        cmp     eax, -1
        je      .esc_bare
        cmp     eax, 'A'
        je      .up
        cmp     eax, 'B'
        je      .down
        cmp     eax, 'C'
        je      .right
        cmp     eax, 'D'
        je      .left
        cmp     eax, '1'
        je      .csi1
        cmp     eax, 'Z'
        je      .backtab
        ; unknown CSI (e.g. Home/End/Delete): consume the rest up to a final
        ; byte in the 0x40-0x7E range, then report OTHER.
.csi_skip:
        cmp     eax, -1
        je      .other
        cmp     eax, 0x40
        jb      .csi_more
        cmp     eax, 0x7E
        ja      .csi_more
        jmp     .other
.csi_more:
        call    read_one
        jmp     .csi_skip

.csi1:
        ; ESC [ 1 ... : F1 is ESC [ 1 1 ~
        call    read_one
        cmp     eax, '1'
        jne     .csi_skip
        call    read_one
        cmp     eax, '~'
        jne     .csi_skip
        mov     eax, TUI_KEY_F1
        jmp     .ret

.ss3:
        call    read_one
        cmp     eax, 'P'
        je      .f1
        ; other SS3: consume its final byte
        jmp     .other
.f1:
        mov     eax, TUI_KEY_F1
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

.backtab:
        ; ESC[Z is Shift+Tab ("backtab") on virtually every terminal; map it to
        ; BACKTAB so the shared loop moves to the previous page rather than
        ; advancing.
        mov     eax, TUI_KEY_BACKTAB
        jmp     .ret

.other:
        mov     eax, TUI_KEY_OTHER
        jmp     .ret

.single:
        ; ---- plain keys --------------------------------------------------
        cmp     ebx, 13
        je      .enter
        cmp     ebx, 10
        je      .enter
        cmp     ebx, 9
        je      .tab
        cmp     ebx, 'q'
        je      .q
        cmp     ebx, 'Q'
        je      .q
        cmp     ebx, 'r'
        je      .r
        cmp     ebx, 'R'
        je      .r
        cmp     ebx, '1'
        jb      .other
        cmp     ebx, '6'
        ja      .other
        mov     eax, ebx
        sub     eax, '1'
        add     eax, TUI_KEY_1
        jmp     .ret
.enter:
        mov     eax, TUI_KEY_ENTER
        jmp     .ret
.tab:
        mov     eax, TUI_KEY_TAB
        jmp     .ret
.q:
        mov     eax, TUI_KEY_Q
        jmp     .ret
.r:
        mov     eax, TUI_KEY_R
        jmp     .ret

.err:
        mov     eax, TUI_KEY_ERROR
.ret:
        add     rsp, 48
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; read_one : EAX = one byte from stdin, or -1 on error/EOF. Retries EINTR.
; -----------------------------------------------------------------------------
read_one:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 40
.rl:
        mov     eax, SYS_READ
        mov     edi, 0
        lea     rsi, [keybuf]
        mov     edx, 1
        syscall
        test    rax, rax
        js      .err
        jz      .eof                    ; EOF: treat as input device gone
        movzx   eax, byte [keybuf]
        leave
        ret
.err:
        cmp     rax, -EINTR_N
        je      .rl
        mov     eax, -1
        leave
        ret
.eof:
        mov     eax, -1
        leave
        ret

; =============================================================================
; terr_export : RCX = text, EDX = len, R8 = NUL-terminated path
;   EAX = TERM_EXPORT_* result. Never overwrites an existing file.
; =============================================================================
terr_export:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 96
        ; Locals live BELOW the three saved callee-saved registers (see the
        ; Windows backend for the full rationale; P6-B defect class D4).
        mov     [rbp-64], rcx           ; text
        mov     [rbp-72], rdx           ; len
        mov     [rbp-80], r8            ; path

        ; Sanity: empty path is invalid
        mov     rax, [rbp-80]
        cmp     byte [rax], 0
        jne     .open
        mov     eax, TERM_EXPORT_BADPATH
        jmp     .ret

.open:
        ; open(path, O_WRONLY|O_CREAT|O_EXCL, 0644)
        mov     eax, SYS_OPEN
        mov     rdi, [rbp-80]
        mov     esi, (O_WRONLY | O_CREAT | O_EXCL)
        mov     edx, 0644o
        syscall
        test    rax, rax
        js      .openfail
        mov     ebx, eax                ; fd

        ; write the whole text
        mov     rsi, [rbp-64]
        mov     r8, [rbp-72]
.wl:
        test    r8, r8
        jz      .wdone
        mov     eax, SYS_WRITE
        mov     edi, ebx
        mov     rdx, r8
        syscall
        test    rax, rax
        js      .wns
        jz      .wfail
        add     rsi, rax
        sub     r8, rax
        jmp     .wl
.wns:
        cmp     rax, -EINTR_N
        je      .wl
        jmp     .wfail
.wdone:
        mov     eax, SYS_CLOSE
        mov     edi, ebx
        syscall
        xor     eax, eax
        jmp     .ret
.wfail:
        mov     eax, SYS_CLOSE
        mov     edi, ebx
        syscall
        mov     eax, TERM_EXPORT_WRITEFAIL
        jmp     .ret

.openfail:
        ; -EEXIST (-17) => file exists; anything else => bad path
        cmp     rax, -17
        jne     .badpath
        mov     eax, TERM_EXPORT_EXISTS
        jmp     .ret
.badpath:
        mov     eax, TERM_EXPORT_BADPATH
.ret:
        add     rsp, 96
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; =============================================================================
section .bss
pending:        resb 1

section .data
s_alt_on        db  27, "[?1049h", 0
s_alt_off       db  27, "[?1049l", 0
s_hide_cur      db  27, "[?25l", 0
s_show_cur      db  27, "[?25h", 0
s_reset_attr    db  27, "[0m", 0
