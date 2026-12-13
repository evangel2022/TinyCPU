; =============================================================================
; TinyCPU - win_args.asm
; -----------------------------------------------------------------------------
; Command-line switch parsing for the Windows entry point.
;
; WHY THIS EXISTS
;   `tc_entry` is a CRT-free PE entry and receives no argc/argv. The P5
;   diagnostic switches must work on Windows too, so the raw command line is
;   read with GetCommandLineW.
;
; DEPENDENCY SCOPE
;   GetCommandLineW lives in KERNEL32, which is already the only imported DLL.
;   CommandLineToArgvW would be the obvious choice but it lives in SHELL32, and
;   the P5 requirement is that the KERNEL32-only dependency scope stays
;   unchanged. Therefore this module scans the command line itself:
;     * no allocation, no shell32, no C runtime
;     * ASCII switch names are compared against the UTF-16 text in place
;     * only the switches TinyCPU defines are recognised; anything else is
;       ignored (so a future option never breaks argument handling)
;
; RECOGNISED (must stay in sync with linux_main.asm)
;   --cli / -c / --no-tui / --plain   force the classic CLI
;   --report                          three-layer capability report
;   --cpuid                           deep CPUID dump
;   --features                        instruction-set dependency analysis
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "capability.inc"

extern GetCommandLineW

global tc_win_parse_args
global g_arg_mode

; ARGMODE_* are defined in capability.inc, shared with the Linux entry.

section .bss
alignb 8

section .text

; -----------------------------------------------------------------------------
; tc_win_parse_args : scan the process command line, set g_arg_mode.
;   void tc_win_parse_args(void)
;
; Algorithm: walk the UTF-16 command line token by token. A token is a maximal
; run of non-space characters; a leading quote starts a quoted token. Each token
; is compared (ASCII, case-insensitive) against the known switches.
; -----------------------------------------------------------------------------
tc_win_parse_args:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 56

        mov     dword [g_arg_mode], ARGMODE_AUTO

        call    GetCommandLineW
        test    rax, rax
        jz      .done
        mov     rsi, rax

.next_token:
        ; skip spaces
.skip_sp:
        movzx   eax, word [rsi]
        test    eax, eax
        jz      .done
        cmp     eax, ' '
        jne     .tok_start
        add     rsi, 2
        jmp     .skip_sp

.tok_start:
        ; token begins at RSI. Handle a leading double quote.
        movzx   eax, word [rsi]
        cmp     eax, '"'
        jne     .unquoted
        add     rsi, 2
        ; find closing quote (or end)
.unq_scan:
        movzx   eax, word [rsi]
        test    eax, eax
        jz      .done
        cmp     eax, '"'
        je      .close_q
        add     rsi, 2
        jmp     .unq_scan
.close_q:
        ; RDI = first character AFTER the closing quote, so the "advance past
        ; this token" step in .compare resumes cleanly. Using the quote itself
        ; as the end made the scanner re-read the quote as a fresh token and the
        ; real switches after a quoted argv[0] were never reached - which is why
        ; g_arg_mode stayed AUTO for every --switch.
        lea     rdi, [rsi + 2]
        jmp     .compare

.unquoted:
        mov     rdi, rsi
.unq_adv:
        movzx   eax, word [rdi]
        test    eax, eax
        jz      .compare
        cmp     eax, ' '
        je      .compare
        add     rdi, 2
        jmp     .unq_adv

.compare:
        ; Compare the token [RSI, RDI) against each known switch.
        ; --cli
        lea     rcx, [a_cli2]
        call    tok_eq
        test    eax, eax
        jnz     .set_cli
        lea     rcx, [a_cli1]
        call    tok_eq
        test    eax, eax
        jnz     .set_cli
        lea     rcx, [a_notui]
        call    tok_eq
        test    eax, eax
        jnz     .set_cli
        lea     rcx, [a_plain]
        call    tok_eq
        test    eax, eax
        jnz     .set_cli
        lea     rcx, [a_report]
        call    tok_eq
        test    eax, eax
        jnz     .set_report
        lea     rcx, [a_cpuid]
        call    tok_eq
        test    eax, eax
        jnz     .set_cpuid
        lea     rcx, [a_features]
        call    tok_eq
        test    eax, eax
        jnz     .set_features
        lea     rcx, [a_topology]
        call    tok_eq
        test    eax, eax
        jnz     .set_topology
        lea     rcx, [a_exp_txt]
        call    tok_eq
        test    eax, eax
        jnz     .set_exp_txt
        lea     rcx, [a_exp_csv]
        call    tok_eq
        test    eax, eax
        jnz     .set_exp_csv

        ; No match: advance PAST this token before scanning for the next one.
        ; RDI already holds the token end, so resume the outer scan there.
        ; (Without this the loop re-examined the same token forever and the
        ; program hung on argv[0], the executable path.)
        mov     rsi, rdi
        jmp     .next_token

.set_cli:
        mov     rsi, rdi                ; advance past the matched token
        ; forced CLI never overrides an already-chosen diagnostic view
        cmp     dword [g_arg_mode], ARGMODE_AUTO
        jne     .next_token
        mov     dword [g_arg_mode], ARGMODE_CLI
        jmp     .next_token
.set_report:
        mov     rsi, rdi                ; advance past the matched token
        mov     dword [g_arg_mode], ARGMODE_REPORT
        jmp     .next_token
.set_cpuid:
        mov     rsi, rdi                ; advance past the matched token
        mov     dword [g_arg_mode], ARGMODE_CPUID
        jmp     .next_token
.set_features:
        mov     rsi, rdi                ; advance past the matched token
        mov     dword [g_arg_mode], ARGMODE_FEATURES
        jmp     .next_token
.set_topology:
        mov     rsi, rdi
        mov     dword [g_arg_mode], ARGMODE_TOPOLOGY
        jmp     .next_token
.set_exp_txt:
        mov     rsi, rdi
        mov     dword [g_arg_mode], ARGMODE_EXPORT_TXT
        call    copy_next_path
        jmp     .next_token
.set_exp_csv:
        mov     rsi, rdi
        mov     dword [g_arg_mode], ARGMODE_EXPORT_CSV
        call    copy_next_path
        jmp     .next_token
.done:
        add     rsp, 56
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; tok_eq : RSI = token start (UTF-16), RDI = token end (exclusive),
;          RCX = NUL-terminated ASCII switch.  EAX = 1 if equal.
; Case-insensitive; a token must match the switch in full length.
; -----------------------------------------------------------------------------
tok_eq:
        push    rbx
        push    rsi
        push    rdi
.l:
        mov     al, [rcx]
        test    al, al
        jz      .switch_end
        cmp     rsi, rdi
        jae     .no                     ; token shorter than the switch
        movzx   edx, word [rsi]
        ; ASCII-only fold
        cmp     dl, 'A'
        jb      .no_fold
        cmp     dl, 'Z'
        ja      .no_fold
        add     dl, 32
.no_fold:
        cmp     dl, al
        jne     .no
        add     rsi, 2
        inc     rcx
        jmp     .l
.switch_end:
        cmp     rsi, rdi
        jne     .no                     ; token longer than the switch
        mov     eax, 1
        jmp     .out
.no:
        xor     eax, eax
.out:
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; -----------------------------------------------------------------------------
; copy_next_path : RSI points just past the switch. Skip spaces, then copy the
;   following UTF-16 token into g_arg_export_path as ASCII (NUL-terminated,
;   ARG_PATH_MAX-1 bytes max). A missing argument leaves the path EMPTY, which
;   the dispatcher reports as a usage error rather than attempting an export.
; -----------------------------------------------------------------------------
copy_next_path:
        push    rbp
        mov     rbp, rsp
        push    rsi
        push    rdi
        sub     rsp, 48
skipsp:
        movzx   eax, word [rsi]
        test    eax, eax
        jz      .empty
        cmp     eax, ' '
        jne     .start
        add     rsi, 2
        jmp     skipsp
.start:
        lea     rdi, [g_arg_export_path]
        xor     ecx, ecx
        ; optional surrounding quotes
        movzx   eax, word [rsi]
        cmp     eax, '"'
        jne     .cp
        add     rsi, 2
.cp:
        movzx   eax, word [rsi]
        test    eax, eax
        jz      .end
        cmp     eax, '"'
        je      .end
        cmp     eax, ' '
        je      .end
        cmp     ecx, ARG_PATH_MAX - 1
        jae     .end
        mov     [rdi + rcx], al
        inc     ecx
        add     rsi, 2
        jmp     .cp
.end:
        mov     byte [rdi + rcx], 0
        ; RSI now points at the terminator or spaces; the caller resumes the
        ; outer scan from here.
        add     rsp, 48
        pop     rdi
        pop     rsi
        pop     rbp
        ret
.empty:
        lea     rdi, [g_arg_export_path]
        mov     byte [rdi], 0
        add     rsp, 48
        pop     rdi
        pop     rsi
        pop     rbp
        ret

section .data
a_cli2      db  "--cli", 0
a_cli1      db  "-c", 0
a_notui     db  "--no-tui", 0
a_plain     db  "--plain", 0
a_report    db  "--report", 0
a_cpuid     db  "--cpuid", 0
a_features  db  "--features", 0
a_topology  db  "--topology", 0
a_exp_txt   db  "--export-txt", 0
a_exp_csv   db  "--export-csv", 0
a_argv0     db  "", 0

section .bss
alignb 8
g_arg_mode: resd 1
