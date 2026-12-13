; =============================================================================
; TinyCPU - win_output.asm
; -----------------------------------------------------------------------------
; Windows output backend (KERNEL32 only, no C Runtime).
;
; Text encoding is selected at startup:
;
;   MODE 1 (console) : the Win32 console is natively UTF-16. Each ASCII byte
;                      is widened to a 16-bit cell and written with
;                      WriteConsoleW. Required for a real console: writing raw
;                      UTF-8 bytes there produces NUL-interleaved garbage.
;
;   MODE 0 (file/pipe): redirection targets are byte streams. Raw ASCII/UTF-8
;                      bytes are written with WriteFile so redirected output
;                      (Out-File, Set-Content, CI capture) is clean text.
;
; Console detection uses GetConsoleScreenBufferInfo, which succeeds only for
; genuine console handles and has no side effects.
;
; Report formatting lives in main.asm; this file only moves bytes and exits.
;
; Imports from kernel32.dll:
;   GetStdHandle, GetConsoleScreenBufferInfo, WriteConsoleW, WriteFile,
;   ExitProcess
; =============================================================================

bits 64
default rel

; -----------------------------------------------------------------------------
; tc_win_init
;   Initialise the stdout backend and select a text encoding mode.
;
; Signature:  void tc_win_init(void)
;
; MODE 1 (UTF-16, console):  the Windows console is natively UTF-16. Every
;   WriteConsoleW call writes UTF-16 code units, so we widen each ASCII byte
;   to a 16-bit cell. Required when stdout is an actual console; otherwise a
;   console user would see an empty screen (best case) or garbage.
;
; MODE 0 (UTF-8, file/pipe):  redirection targets (Set-Content, Out-File,
;   > file, CI capture) are byte streams. Writing UTF-16 there yields a
;   NUL-interleaved mess, so we emit raw UTF-8/ASCII bytes instead.
;
; Console detection: GetConsoleScreenBufferInfo succeeds only for real
; console handles, which is the documented, side-effect-free test.
;
; Imports used from kernel32.dll:
;   GetStdHandle, GetConsoleScreenBufferInfo, WriteConsoleW, WriteFile,
;   ExitProcess
; -----------------------------------------------------------------------------

bits 64
default rel

extern GetStdHandle
extern GetConsoleScreenBufferInfo
extern WriteConsoleW
extern WriteFile
extern ExitProcess

global tc_win_init
global tc_out_puts
global tc_out_flush
global tc_out_exit

; -----------------------------------------------------------------------------
; Constants
; -----------------------------------------------------------------------------
%define STD_OUTPUT_HANDLE      -11
%define OUTBUF_SIZE            8192

section .data
    h_stdout:       dq      0               ; cached std output handle
    h_stdout_ok:    db      0               ; 1 when handle is usable
    console_mode:   db      0               ; 1 = WriteConsoleW(UTF-16), 0 = WriteFile(UTF-8)

section .bss
    outbuf_len:     resd    1
    widebuf:        resw    OUTBUF_SIZE     ; UTF-16 conversion buffer
    widecnt:        resd    1
    csbi:           resb    64              ; CONSOLE_SCREEN_BUFFER_INFO staging
    byteswritten:   resd    1

; P6-C export capture seam (defined in export6.asm)
extern g_export_sink
extern tc_export_sink_put

section .text

; -----------------------------------------------------------------------------
; tc_win_init
; -----------------------------------------------------------------------------
tc_win_init:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48                 ; shadow space + alignment

        mov     ecx, STD_OUTPUT_HANDLE
        call    GetStdHandle
        mov     [h_stdout], rax
        cmp     rax, -1                 ; INVALID_HANDLE_VALUE
        je      .no_handle
        test    rax, rax                ; NULL
        jz      .no_handle
        mov     byte [h_stdout_ok], 1

        ; Probe: GetConsoleScreenBufferInfo only succeeds for console handles.
        mov     rcx, [h_stdout]
        lea     rdx, [csbi]
        call    GetConsoleScreenBufferInfo
        test    eax, eax
        jz      .file_mode
        mov     byte [console_mode], 1
        jmp     .done
.file_mode:
        mov     byte [console_mode], 0
        jmp     .done
.no_handle:
        mov     byte [h_stdout_ok], 0
        mov     byte [console_mode], 0
.done:
        mov     dword [outbuf_len], 0
        leave
        ret

; -----------------------------------------------------------------------------
; tc_out_puts
;   Emit a NUL-terminated ASCII string.
;
; Signature:  void tc_out_puts(const char *s)
;
; Writes one string per call. In console mode the text is widened to UTF-16
; and written with WriteConsoleW; in file/pipe mode the raw bytes go straight
; out with WriteFile, so redirected output is clean UTF-8/ASCII.
; -----------------------------------------------------------------------------
tc_out_puts:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 64
        ; P6-C export capture: while g_export_sink is set, route the text into
        ; the export buffer instead of the terminal so the TXT export is exactly
        ; what --report prints.
        cmp     dword [g_export_sink], 0
        je      .no_sink_hook
        call    tc_export_sink_put
        leave
        ret
.no_sink_hook:

        mov     [rbp-8], rcx            ; string pointer

        cmp     byte [h_stdout_ok], 0
        je      .ret

        mov     rsi, [rbp-8]
        mov     rdi, rsi                ; first pass: measure length
        xor     ecx, ecx
.measure:
        cmp     byte [rdi + rcx], 0
        je      .measured
        inc     ecx
        cmp     ecx, OUTBUF_SIZE - 1
        jb      .measure
.measured:
        mov     [widecnt], ecx
        test    ecx, ecx
        jz      .ret

        cmp     byte [console_mode], 1
        je      .console

        ; ---- File / pipe: write raw ASCII/UTF-8 bytes --------------------
        mov     dword [byteswritten], 0
        mov     rcx, [h_stdout]
        mov     rdx, [rbp-8]
        mov     r8d, [widecnt]
        lea     r9, [byteswritten]
        mov     qword [rbp-32], 0
        call    WriteFile
        jmp     .ret

.console:
        ; ---- Console: widen ASCII -> UTF-16LE, then WriteConsoleW --------
        mov     rsi, [rbp-8]
        lea     rdi, [widebuf]
        xor     ecx, ecx
.conv:
        movzx   eax, byte [rsi + rcx]
        test    al, al
        jz      .conv_done
        mov     [rdi + rcx*2], ax
        inc     ecx
        cmp     ecx, OUTBUF_SIZE - 1
        jb      .conv
.conv_done:
        mov     [widecnt], ecx
        test    ecx, ecx
        jz      .ret

        mov     dword [byteswritten], 0
        mov     rcx, [h_stdout]
        lea     rdx, [widebuf]
        mov     r8d, [widecnt]
        lea     r9, [byteswritten]
        mov     qword [rbp-32], 0
        call    WriteConsoleW
        test    eax, eax
        jnz     .ret

        ; Console write failed (handle changed under us): fall back to bytes.
        mov     dword [byteswritten], 0
        mov     rcx, [h_stdout]
        mov     rdx, [rbp-8]
        mov     r8d, [widecnt]
        lea     r9, [byteswritten]
        mov     qword [rbp-32], 0
        call    WriteFile
.ret:
        leave
        ret

; -----------------------------------------------------------------------------
; tc_out_flush
;   No-op in P1: output is unbuffered (one write per line).
; -----------------------------------------------------------------------------
tc_out_flush:
        ret

; -----------------------------------------------------------------------------
; tc_out_exit
;   Terminate the process with the given exit code.
;
; Signature:  void tc_out_exit(int code)   [RCX = code]
; Does not return.
; -----------------------------------------------------------------------------
tc_out_exit:
        sub     rsp, 40                 ; shadow space + 8 alignment
        call    ExitProcess
        int3                            ; never reached
        ret
