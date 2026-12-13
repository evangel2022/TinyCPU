; =============================================================================
; TinyCPU - report.asm
; -----------------------------------------------------------------------------
; Platform-independent report formatter.
;
; This module builds and prints the TinyCPU report using the shared detection
; state (g_state) and NOTHING platform-specific except a tiny output contract:
;
;     tc_out_puts   (const char *s)   -> emit a NUL-terminated ASCII string
;     tc_out_flush  (void)            -> flush any buffered output
;
; Each platform provides those two functions:
;   * Windows : src/win_output.asm  (KERNEL32 WriteConsoleW / WriteFile)
;   * Linux   : src/linux_output.asm (sys_write)
;
; The formatter itself contains no OS calls, no libc, and no CRT use. It was
; extracted from the P1 main.asm so that both platforms share exactly one copy
; of the report logic instead of duplicating it.
;
; Line endings are "\n" (LF). Windows consoles and terminals render LF
; correctly, and redirected output on both platforms is then identical apart
; from the newline convention already used by each platform's tools.
;
; P1 NOTE: the Windows build previously emitted CRLF. Windows 10/11 consoles
; handle LF transparently (ENABLE_PROCESSED_OUTPUT expands it), so output is
; visually unchanged while making the shared formatter byte-identical across
; platforms.
;
; Calling convention: internal helpers use the Win64 register conventions,
; which is a superset-compatible arrangement for this pure-integer code and is
; used identically on both platforms. No external ABI is involved here.
; =============================================================================

bits 64
default rel

%include "shared.inc"

extern g_state
extern tc_out_puts
extern tc_out_flush

global tc_report_all
global tc_report_line_count

; =============================================================================
section .bss
alignb 16
linebuf:        resb    256
alignb 4
linepos:        resd    1
alignb 8
linebase:       resq    1

section .text

; -----------------------------------------------------------------------------
; tc_report_init
;   Cache the line buffer base address so line_putc can use indexed stores
;   without generating a 32-bit absolute relocation against .bss (link.exe
;   rejects ADDR32 relocations in a /LARGEADDRESSAWARE image).
; -----------------------------------------------------------------------------
tc_report_init:
        lea     rax, [linebuf]
        mov     [linebase], rax
        mov     dword [linepos], 0
        mov     byte [rax], 0
        ret

; -----------------------------------------------------------------------------
; line_reset : empty the line buffer
; -----------------------------------------------------------------------------
line_reset:
        mov     dword [linepos], 0
        mov     rax, [linebase]
        mov     byte [rax], 0
        ret

; -----------------------------------------------------------------------------
; line_putc : append CL to the line buffer
; -----------------------------------------------------------------------------
line_putc:
        movzx   eax, cl
        test    al, al
        jz      .done
        mov     edx, [linepos]
        cmp     edx, 250
        jae     .done
        mov     rcx, [linebase]
        mov     [rcx + rdx], al
        inc     edx
        mov     [linepos], edx
        mov     byte [rcx + rdx], 0
.done:
        ret

; -----------------------------------------------------------------------------
; line_puts : append a NUL-terminated string (RCX = pointer)
; -----------------------------------------------------------------------------
line_puts:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48
        mov     [rbp-8], rcx
.loop:
        mov     rcx, [rbp-8]
        movzx   eax, byte [rcx]
        test    al, al
        jz      .done
        mov     ecx, eax
        call    line_putc
        inc     qword [rbp-8]
        jmp     .loop
.done:
        leave
        ret

; -----------------------------------------------------------------------------
; line_nl : append a single LF
; -----------------------------------------------------------------------------
line_nl:
        sub     rsp, 40
        mov     ecx, 10
        call    line_putc
        add     rsp, 40
        ret

; -----------------------------------------------------------------------------
; line_emit : write the accumulated line to the platform backend, then reset
; -----------------------------------------------------------------------------
line_emit:
        sub     rsp, 40
        lea     rcx, [linebuf]
        call    tc_out_puts
        call    line_reset
        add     rsp, 40
        ret

; -----------------------------------------------------------------------------
; line_putdec : append unsigned decimal for value in EDX
; -----------------------------------------------------------------------------
line_putdec:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 48

        mov     eax, edx
        lea     rdi, [rbp-32]
        xor     esi, esi
        test    eax, eax
        jnz     .div_loop
        mov     ecx, '0'
        call    line_putc
        jmp     .ret
.div_loop:
        xor     edx, edx
        mov     ebx, 10
        div     ebx
        add     dl, '0'
        mov     [rdi + rsi], dl
        inc     esi
        test    eax, eax
        jnz     .div_loop
.emit_loop:
        dec     esi
        movzx   ecx, byte [rdi + rsi]
        call    line_putc
        test    esi, esi
        jnz     .emit_loop
.ret:
        add     rsp, 48
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; line_puthex32 : append "0x" + 8 lowercase hex digits (EDX)
; -----------------------------------------------------------------------------
line_puthex32:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 80

        mov     [rbp-64], edx
        mov     ecx, '0'
        call    line_putc
        mov     ecx, 'x'
        call    line_putc

        xor     ebx, ebx
.hloop:
        mov     ecx, ebx
        shl     ecx, 2
        mov     eax, 28
        sub     eax, ecx
        mov     ecx, eax
        mov     eax, [rbp-64]
        shr     eax, cl
        and     eax, 0x0F
        lea     rdx, [hexdigits]
        movzx   ecx, byte [rdx + rax]
        call    line_putc
        inc     ebx
        cmp     ebx, 8
        jb      .hloop

        add     rsp, 80
        pop     rbx
        pop     rbp
        ret

; =============================================================================
; STATUS -> TEXT
; =============================================================================
st_text:
        cmp     ecx, ST_SUPPORTED
        je      .s
        cmp     ecx, ST_NOT_SUPPORTED
        je      .ns
        cmp     ecx, ST_NOT_AVAILABLE
        je      .na
        lea     rax, [txt_not_checked]
        ret
.s:
        lea     rax, [txt_supported]
        ret
.ns:
        lea     rax, [txt_not_supported]
        ret
.na:
        lea     rax, [txt_not_available]
        ret

; =============================================================================
; REPORT HELPERS
; =============================================================================

; -----------------------------------------------------------------------------
; report_kv : "label<space>STATUS<LF>"      RCX = label, EDX = status
; -----------------------------------------------------------------------------
report_kv:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48
        mov     [rbp-8], rcx
        mov     [rbp-16], rdx

        call    line_reset
        mov     rcx, [rbp-8]
        call    line_puts
        mov     ecx, ' '
        call    line_putc
        mov     ecx, [rbp-16]
        call    st_text
        mov     rcx, rax
        call    line_puts
        call    line_nl
        call    line_emit
        leave
        ret

; -----------------------------------------------------------------------------
; report_kv_dword : "label<space>0x00000000 (N)<LF>"   RCX = label, EDX = value
; -----------------------------------------------------------------------------
report_kv_dword:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48
        mov     [rbp-8], rcx
        mov     [rbp-16], edx

        call    line_reset
        mov     rcx, [rbp-8]
        call    line_puts
        mov     ecx, ' '
        call    line_putc
        mov     edx, [rbp-16]
        call    line_puthex32
        mov     ecx, ' '
        call    line_putc
        mov     ecx, '('
        call    line_putc
        mov     edx, [rbp-16]
        call    line_putdec
        mov     ecx, ')'
        call    line_putc
        call    line_nl
        call    line_emit
        leave
        ret

; -----------------------------------------------------------------------------
; report_kv_str : "label<space>string<LF>"   RCX = label, RDX = string
; -----------------------------------------------------------------------------
report_kv_str:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48
        mov     [rbp-8], rcx
        mov     [rbp-16], rdx

        call    line_reset
        mov     rcx, [rbp-8]
        call    line_puts
        mov     ecx, ' '
        call    line_putc
        mov     rcx, [rbp-16]
        call    line_puts
        call    line_nl
        call    line_emit
        leave
        ret

; -----------------------------------------------------------------------------
; report_plain : bare line (RCX = text)
; -----------------------------------------------------------------------------
report_plain:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48
        mov     [rbp-8], rcx
        call    line_reset
        mov     rcx, [rbp-8]
        call    line_puts
        call    line_nl
        call    line_emit
        leave
        ret

; -----------------------------------------------------------------------------
; report_blank : empty line
; -----------------------------------------------------------------------------
report_blank:
        sub     rsp, 40
        call    line_reset
        call    line_nl
        call    line_emit
        add     rsp, 40
        ret

; =============================================================================
; tc_report_all
;   Emit the complete TinyCPU report.
;
;   Platform identity lines are supplied by the caller through two globals so
;   that this module stays platform-neutral:
;       g_platform_line  : e.g. "Platform: Windows x86-64"
;       g_env_line       : e.g. "Execution Environment: Native Windows" / WSL2
;
;   Signature: void tc_report_all(void)
; =============================================================================
tc_report_all:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48

        call    tc_report_init

        ; ---- header --------------------------------------------------
        lea     rcx, [txt_title]
        call    report_plain
        mov     rcx, [g_platform_line]
        call    report_plain
        mov     rcx, [g_env_line]
        call    report_plain
        call    report_blank

        ; ---- CPU identity --------------------------------------------
        lea     rcx, [txt_vendor_hdr]
        lea     rdx, [g_state + TC_VENDOR]
        call    report_kv_str

        mov     eax, [g_state + TC_BRAND_OK]
        test    eax, eax
        jz      .brand_na
        lea     rcx, [txt_brand_hdr]
        lea     rdx, [g_state + TC_BRAND]
        call    report_kv_str
        jmp     .fms
.brand_na:
        lea     rcx, [txt_brand_hdr]
        lea     rdx, [txt_na_str]
        call    report_kv_str

.fms:
        mov     eax, [g_state + TC_FMS_OK]
        test    eax, eax
        jz      .fms_na

        lea     rcx, [txt_family_hdr]
        mov     edx, [g_state + TC_FAMILY]
        call    report_kv_dword
        lea     rcx, [txt_model_hdr]
        mov     edx, [g_state + TC_MODEL]
        call    report_kv_dword
        lea     rcx, [txt_stepping]
        mov     edx, [g_state + TC_STEPPING]
        call    report_kv_dword
        jmp     .leaves

.fms_na:
        lea     rcx, [txt_family_hdr]
        lea     rdx, [txt_na_str]
        call    report_kv_str
        lea     rcx, [txt_model_hdr]
        lea     rdx, [txt_na_str]
        call    report_kv_str
        lea     rcx, [txt_stepping]
        lea     rdx, [txt_na_str]
        call    report_kv_str

.leaves:
        call    report_blank
        lea     rcx, [txt_leaf_hdr]
        mov     edx, [g_state + TC_MAX_BASIC]
        call    report_kv_dword
        lea     rcx, [txt_leaf_ext]
        mov     edx, [g_state + TC_MAX_EXT]
        call    report_kv_dword

        ; ---- instruction sets ----------------------------------------
        call    report_blank
        lea     rcx, [txt_iset_hdr]
        call    report_plain

        lea     rcx, [txt_f_mmx]
        mov     edx, [g_state + TC_F_MMX]
        call    report_kv

        lea     rcx, [txt_f_sse]
        mov     edx, [g_state + TC_F_SSE]
        call    report_kv

        lea     rcx, [txt_f_sse2]
        mov     edx, [g_state + TC_F_SSE2]
        call    report_kv

        lea     rcx, [txt_f_sse3]
        mov     edx, [g_state + TC_F_SSE3]
        call    report_kv

        lea     rcx, [txt_f_ssse3]
        mov     edx, [g_state + TC_F_SSSE3]
        call    report_kv

        lea     rcx, [txt_f_sse41]
        mov     edx, [g_state + TC_F_SSE41]
        call    report_kv

        lea     rcx, [txt_f_sse42]
        mov     edx, [g_state + TC_F_SSE42]
        call    report_kv

        lea     rcx, [txt_f_aes]
        mov     edx, [g_state + TC_F_AESNI]
        call    report_kv

        lea     rcx, [txt_f_popcnt]
        mov     edx, [g_state + TC_F_POPCNT]
        call    report_kv

        ; ---- AVX block: four distinct states --------------------------
        lea     rcx, [txt_f_avxhw]
        mov     edx, [g_state + TC_AVX_HW]
        call    report_kv

        lea     rcx, [txt_f_osxsave]
        mov     edx, [g_state + TC_OSXSAVE]
        call    report_kv

        lea     rcx, [txt_f_avxos]
        mov     edx, [g_state + TC_AVX_OS_EN]
        call    report_kv

        lea     rcx, [txt_f_avxuse]
        mov     edx, [g_state + TC_AVX_USABLE]
        call    report_kv

        lea     rcx, [txt_f_avx2hw]
        mov     edx, [g_state + TC_F_AVX2_HW]
        call    report_kv

        lea     rcx, [txt_f_avx2]
        mov     edx, [g_state + TC_F_AVX2]
        call    report_kv

        lea     rcx, [txt_f_fma]
        mov     edx, [g_state + TC_F_FMA]
        call    report_kv

        lea     rcx, [txt_f_bmi1]
        mov     edx, [g_state + TC_F_BMI1]
        call    report_kv

        lea     rcx, [txt_f_bmi2]
        mov     edx, [g_state + TC_F_BMI2]
        call    report_kv

        leave
        ret

; =============================================================================
; DATA
; =============================================================================
section .data
hexdigits       db      "0123456789abcdef"

txt_title       db      "TinyCPU v0.1.0-dev", 0
txt_na_str      db      "N/A", 0

txt_vendor_hdr  db      "CPU Vendor:", 0
txt_brand_hdr   db      "CPU Brand:", 0
txt_family_hdr  db      "Family:", 0
txt_model_hdr   db      "Model:", 0
txt_stepping    db      "Stepping:", 0
txt_leaf_hdr    db      "CPUID Max Leaf (Basic):", 0
txt_leaf_ext    db      "CPUID Max Leaf (Extended):", 0
txt_iset_hdr    db      "Instruction Set:", 0

txt_supported       db  "SUPPORTED", 0
txt_not_supported   db  "NOT_SUPPORTED", 0
txt_not_available   db  "NOT_AVAILABLE", 0
txt_not_checked     db  "NOT_CHECKED", 0

txt_f_mmx       db      "MMX:", 0
txt_f_sse       db      "SSE:", 0
txt_f_sse2      db      "SSE2:", 0
txt_f_sse3      db      "SSE3:", 0
txt_f_ssse3     db      "SSSE3:", 0
txt_f_sse41     db      "SSE4.1:", 0
txt_f_sse42     db      "SSE4.2:", 0
txt_f_aes       db      "AES-NI:", 0
txt_f_popcnt    db      "POPCNT:", 0
txt_f_avxhw     db      "AVX Hardware:", 0
txt_f_osxsave   db      "OSXSAVE:", 0
txt_f_avxos     db      "AVX OS Enabled:", 0
txt_f_avxuse    db      "AVX Usable:", 0
txt_f_avx2hw    db      "AVX2 Hardware:", 0
txt_f_avx2      db      "AVX2:", 0
txt_f_fma       db      "FMA:", 0
txt_f_bmi1      db      "BMI1:", 0
txt_f_bmi2      db      "BMI2:", 0
