; =============================================================================
; TinyCPU - report5.asm
; -----------------------------------------------------------------------------
; P5 deep diagnostic report and the CLI diagnostic views.
;
; Entry points (all produce PLAIN TEXT - never ANSI, never TUI control bytes):
;
;   tc_report5_caps      full three-layer capability matrix + evidence
;   tc_report5_cpuid     deep CPUID dump (leaf, subleaf, raw registers, decoded bits)
;   tc_report5_features  dependency rules + per-capability derivation
;
; All three write through tc_out_puts, the same backend the classic CLI uses,
; so piping and redirection stay byte-clean and the classic 32-line report is
; untouched.
;
; SAFETY: this module only formats data already recorded in g_state /
; g_cpuid_rows. It performs no CPUID, no XGETBV and no other instruction.
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "capability.inc"
%include "environ.inc"

extern g_cpuid_rows
extern g_cx_row_count
extern g_cap_rules

extern g_environ
extern tc_cap_name
extern tc_cap_status_text
extern tc_cap_rule_desc
extern tc_cap_l2_reason_desc
extern tc_out_puts
extern tc_out_flush

; P6-B: these line-assembly helpers are exported so report_topo.asm reuses the
; single existing formatter instead of growing a second private one.
global r5_putc
global r5_puts
global r5_hex32
global r5_dec
global r5_pad
global r5_emit
global r5_blank
global r5_title

global tc_report5_caps
global tc_report5_cpuid
global tc_report5_features
global tc_r5_put_status
global tc_r5_put_hline

section .bss
alignb 8
r5line:     resb 256
r5pos:      resd 1
r5buf:      resb 256

section .text

; -----------------------------------------------------------------------------
; low-level line buffer helpers (independent of report.asm so the classic
; report's formatting is untouched)
; -----------------------------------------------------------------------------

; r5_line_begin : reset the line buffer
r5_line_begin:
        mov     dword [r5pos], 0
        ret

; r5_emit : NUL-terminate and write the current line + CRLF via tc_out_puts
r5_emit:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 40
        mov     eax, [r5pos]
        cmp     eax, 254
        jb      .ok
        mov     eax, 254
.ok:
        lea     rdx, [r5line]
        mov     byte [rdx + rax], 0
        mov     rcx, rdx
        call    tc_out_puts
        lea     rcx, [s_crlf]
        call    tc_out_puts
        mov     dword [r5pos], 0
        leave
        ret

; r5_putc : CL = char
r5_putc:
        mov     eax, [r5pos]
        cmp     eax, 254
        jae     .full
        lea     rdx, [r5line]
        mov     [rdx + rax], cl
        inc     eax
        mov     [r5pos], eax
.full:
        ret

; r5_puts : RCX = NUL-terminated string
r5_puts:
        push    rbp
        mov     rbp, rsp
        push    rsi
        mov     rsi, rcx
.l:
        movzx   ecx, byte [rsi]
        test    cl, cl
        jz      .d
        call    r5_putc
        inc     rsi
        jmp     .l
.d:
        pop     rsi
        pop     rbp
        ret

; r5_hex32 : EAX = value -> append "0xHHHHHHHH"
r5_hex32:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        mov     esi, eax
        lea     rcx, [s_0x]
        call    r5_puts
        mov     ebx, 8
.h:
        dec     ebx
        mov     ecx, ebx
        shl     ecx, 2
        mov     eax, esi
        shr     eax, cl
        and     eax, 0x0F
        lea     rcx, [hexdigits]
        movzx   ecx, byte [rcx + rax]
        call    r5_putc
        test    ebx, ebx
        jnz     .h
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; r5_hex8 : EAX = value -> append "0xHH"
r5_hex8:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        mov     esi, eax
        lea     rcx, [s_0x]
        call    r5_puts
        mov     ebx, 2
.h:
        dec     ebx
        mov     ecx, ebx
        shl     ecx, 2
        mov     eax, esi
        shr     eax, cl
        and     eax, 0x0F
        lea     rcx, [hexdigits]
        movzx   ecx, byte [rcx + rax]
        call    r5_putc
        test    ebx, ebx
        jnz     .h
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; r5_dec : EAX = value -> append decimal digits
; Classic divide-by-10 loop into a local byte buffer, then emit in reverse.
r5_dec:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        sub     rsp, 48
        lea     rsi, [rbp-32]           ; digit buffer
        xor     ebx, ebx                ; digit count
        mov     ecx, 10
.div:
        xor     edx, edx
        div     ecx
        add     dl, '0'
        mov     [rsi + rbx], dl
        inc     ebx
        test    eax, eax
        jnz     .div
.emit:
        dec     ebx
        movzx   ecx, byte [rsi + rbx]
        call    r5_putc
        test    ebx, ebx
        jnz     .emit
        add     rsp, 48
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; r5_pad : ECX = target column; pad with spaces until r5pos reaches it.
; NOTE: the target column is preserved in EBX across r5_putc, because loading
; the space character into CL would otherwise destroy ECX and turn this into an
; infinite loop (this exact bug hung --report during P5 bring-up).
r5_pad:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 40
        mov     ebx, ecx
.p:
        cmp     dword [r5pos], ebx
        jae     .d
        mov     ecx, ' '
        call    r5_putc
        jmp     .p
.d:
        add     rsp, 40
        pop     rbx
        pop     rbp
        ret

; r5_blank : emit an empty line
r5_blank:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 40
        mov     dword [r5pos], 0
        call    r5_emit
        leave
        ret

; r5_title : RCX = text, RDX = separator char (0 = '-')
r5_title:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
        movzx   ebx, dl
        test    ebx, ebx
        jnz     .have
        mov     ebx, '-'
.have:
        mov     dword [r5pos], 0
        lea     rcx, [s_hash_sp]
        call    r5_puts
        mov     rcx, rsi
        call    r5_puts
        ; separator line
        call    r5_emit
        mov     dword [r5pos], 0
.rule:
        cmp     dword [r5pos], 74
        jae     .rd
        mov     ecx, ebx
        call    r5_putc
        jmp     .rule
.rd:
        call    r5_emit
        add     rsp, 40
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; tc_r5_put_hline : emit a 74-char separator line (public helper for pages)
tc_r5_put_hline:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 40
        mov     dword [r5pos], 0
.h:
        cmp     dword [r5pos], 74
        jae     .d
        mov     cl, '-'
        call    r5_putc
        jmp     .h
.d:
        call    r5_emit
        leave
        ret

; tc_r5_put_status : EAX = ST_* -> append the canonical status text
tc_r5_put_status:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 40
        call    tc_cap_status_text
        call    r5_puts
        leave
        ret

; =============================================================================
; tc_report5_caps : three-layer capability matrix with recorded evidence
; =============================================================================
tc_report5_caps:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 56

        ; --- header
        mov     dword [r5pos], 0
        lea     rcx, [s_rep_title]
        call    r5_puts
        call    r5_emit

        mov     dword [r5pos], 0
        mov     rcx, [g_platform_line]
        call    r5_puts
        call    r5_emit
        mov     dword [r5pos], 0
        mov     rcx, [g_env_line]
        call    r5_puts
        call    r5_emit
        call    r5_blank

        ; --- identity
        mov     rcx, s_t_identity
        xor     edx, edx
        call    r5_title
        mov     dword [r5pos], 0
        lea     rcx, [s_k_vendor]
        call    r5_puts
        lea     rcx, [g_state + TC_VENDOR]
        call    r5_puts
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_k_brand]
        call    r5_puts
        lea     rcx, [g_state + TC_BRAND]
        call    r5_puts
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_k_maxleaves]
        call    r5_puts
        mov     eax, [g_state + TC_MAX_BASIC]
        call    r5_hex32
        lea     rcx, [s_slash]
        call    r5_puts
        mov     eax, [g_state + TC_MAX_EXT]
        call    r5_hex32
        call    r5_emit

        ; ---- P6-A: DETECTED environment identity --------------------------
        ; These are queried at startup, not compile-time constants. The
        ; virtualization line states the detection STATE explicitly so that
        ; "no signal" can never be read as "physical host".
        mov     dword [r5pos], 0
        lea     rcx, [s_k_osname]
        call    r5_puts
        lea     rcx, [g_environ + ENV_OS_BUF]
        call    r5_puts
        call    r5_emit

        mov     dword [r5pos], 0
        lea     rcx, [s_k_kernel]
        call    r5_puts
        lea     rcx, [g_environ + ENV_KERNEL_BUF]
        call    r5_puts
        call    r5_emit

        mov     dword [r5pos], 0
        lea     rcx, [s_k_virt]
        call    r5_puts
        lea     rcx, [g_environ + ENV_VIRT_BUF]
        call    r5_puts
        call    r5_emit

        call    r5_blank

        ; --- the three-layer matrix
        mov     rcx, s_t_matrix
        xor     edx, edx
        call    r5_title

        mov     dword [r5pos], 0
        lea     rcx, [s_m_hdr]
        call    r5_puts
        call    r5_emit
        call    tc_r5_put_hline

        xor     ebx, ebx                ; capability index
.cap_loop:
        cmp     ebx, CAP_COUNT
        jae     .caps_done

        mov     dword [r5pos], 0
        mov     eax, ebx
        call    tc_cap_name
        call    r5_puts
        mov     ecx, 16
        call    r5_pad

        ; L1
        mov     eax, ebx
        imul    eax, CAP_SIZE
        lea     rdx, [g_state + TC_CAPS]
        add     rdx, rax
        mov     edi, eax                ; not used further
        mov     eax, [rdx + CAP_L1]
        call    tc_r5_put_status
        mov     ecx, 32
        call    r5_pad

        ; L2
        mov     eax, ebx
        imul    eax, CAP_SIZE
        lea     rdx, [g_state + TC_CAPS]
        add     rdx, rax
        mov     eax, [rdx + CAP_L2]
        call    tc_r5_put_status
        mov     ecx, 48
        call    r5_pad

        ; L3
        mov     eax, ebx
        imul    eax, CAP_SIZE
        lea     rdx, [g_state + TC_CAPS]
        add     rdx, rax
        mov     eax, [rdx + CAP_L3]
        call    tc_r5_put_status

        ; ---- P5.2: L2 reason, appended after the three existing columns -----
        ; The L1/L2/L3 column layout above is byte-identical to P5. The reason
        ; is appended so the three situations that all render as
        ; NOT_AVAILABLE remain distinguishable without changing any status word.
        mov     ecx, 64
        call    r5_pad
        mov     eax, ebx
        imul    eax, CAP_SIZE
        lea     rdx, [g_state + TC_CAPS]
        add     rdx, rax
        mov     eax, [rdx + CAP_L2_REASON]
        call    tc_cap_l2_reason_desc
        call    r5_puts

        call    r5_emit
        inc     ebx
        jmp     .cap_loop
.caps_done:
        call    tc_r5_put_hline

        ; P5.2: explain what the L2 column can and cannot mean. This is the
        ; honesty requirement from the audit: CR0/CR4 are privileged registers
        ; and NO user-mode program can read them, so an L2 verdict for the
        ; EM/TS and EM/OSFXSR classes is an architectural statement, not a
        ; measurement. Only XCR0 (read by the guarded XGETBV) is measured.
        mov     dword [r5pos], 0
        lea     rcx, [s_l2_note1]
        call    r5_puts
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_l2_note2]
        call    r5_puts
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_l2_note3]
        call    r5_puts
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_l2_note4]
        call    r5_puts
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_l2_note5]
        call    r5_puts
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_l2_note6]
        call    r5_puts
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_l2_note7]
        call    r5_puts
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_l2_note8]
        call    r5_puts
        call    r5_emit
        call    r5_blank

        ; --- evidence table
        mov     rcx, s_t_evidence
        xor     edx, edx
        call    r5_title
        mov     dword [r5pos], 0
        lea     rcx, [s_e_hdr]
        call    r5_puts
        call    r5_emit
        call    tc_r5_put_hline

        xor     ebx, ebx
.ev_loop:
        cmp     ebx, CAP_COUNT
        jae     .ev_done
        mov     dword [r5pos], 0
        mov     eax, ebx
        call    tc_cap_name
        call    r5_puts
        mov     ecx, 10
        call    r5_pad

        mov     eax, ebx
        imul    eax, CAP_SIZE
        lea     rdx, [g_state + TC_CAPS]
        add     rdx, rax
        mov     rsi, rdx

        ; leaf
        mov     eax, [rsi + CAP_LEAF]
        call    r5_hex32
        lea     rcx, [s_colon]
        call    r5_puts
        mov     eax, [rsi + CAP_SUBLEAF]
        call    r5_dec
        mov     ecx, 26
        call    r5_pad

        ; register name
        mov     eax, [rsi + CAP_REG]
        lea     rcx, [s_r_eax]
        cmp     eax, CAPREG_EBX
        jne     .r_not_ebx
        lea     rcx, [s_r_ebx]
        jmp     .r_done
.r_not_ebx:
        cmp     eax, CAPREG_ECX
        jne     .r_not_ecx
        lea     rcx, [s_r_ecx]
        jmp     .r_done
.r_not_ecx:
        cmp     eax, CAPREG_EDX
        jne     .r_done
        lea     rcx, [s_r_edx]
.r_done:
        call    r5_puts
        mov     ecx, 32
        call    r5_pad

        ; bit index
        lea     rcx, [s_k_bit]
        call    r5_puts
        mov     eax, [rsi + CAP_BIT]
        call    r5_dec
        mov     ecx, 40
        call    r5_pad

        ; raw register value
        lea     rcx, [s_k_raw]
        call    r5_puts
        mov     eax, [rsi + CAP_RAW]
        call    r5_hex32
        mov     ecx, 58
        call    r5_pad

        ; ---- P5.2: the OS-state requirement the SPECIFICATION imposes --------
        ; This column proves CR_OS_REQ is consumed rather than merely declared:
        ; it is the table's declaration copied into the capability record by the
        ; derivation engine during this run.
        mov     eax, [rsi + CAP_OS_REQ]
        lea     rcx, [s_osreq_none]
        cmp     eax, OSREQ_MMX_STATE
        jne     .osq_not_mmx
        lea     rcx, [s_osreq_mmx]
        jmp     .osq_done
.osq_not_mmx:
        cmp     eax, OSREQ_XMM_STATE
        jne     .osq_not_xmm
        lea     rcx, [s_osreq_xmm]
        jmp     .osq_done
.osq_not_xmm:
        cmp     eax, OSREQ_XSAVE
        jne     .osq_done
        lea     rcx, [s_osreq_xsave]
.osq_done:
        call    r5_puts

        call    r5_emit
        inc     ebx
        jmp     .ev_loop
.ev_done:
        call    tc_r5_put_hline
        call    r5_blank

        ; --- AVX/XSAVE evidence, printed verbatim so it can be audited
        mov     rcx, s_t_xsave
        xor     edx, edx
        call    r5_title
        mov     dword [r5pos], 0
        lea     rcx, [s_k_xcr0]
        call    r5_puts
        mov     eax, [g_state + TC_XCR0]
        call    r5_hex32
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_k_xcr0exec]
        call    r5_puts
        mov     eax, [g_state + TC_XCR0_EXEC]
        call    r5_dec
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_k_osxsave]
        call    r5_puts
        mov     eax, [g_state + TC_OSXSAVE]
        call    tc_r5_put_status
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_k_avxhw]
        call    r5_puts
        mov     eax, [g_state + TC_AVX_HW]
        call    tc_r5_put_status
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_k_avxosen]
        call    r5_puts
        mov     eax, [g_state + TC_AVX_OS_EN]
        call    tc_r5_put_status
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_k_avxusable]
        call    r5_puts
        mov     eax, [g_state + TC_AVX_USABLE]
        call    tc_r5_put_status
        call    r5_emit

        call    tc_out_flush

        add     rsp, 56
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; =============================================================================
; tc_report5_cpuid : deep CPUID dump from the safe enumeration table
; =============================================================================
tc_report5_cpuid:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 56

        mov     dword [r5pos], 0
        lea     rcx, [s_cx_title]
        call    r5_puts
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_cx_note]
        call    r5_puts
        call    r5_emit
        call    r5_blank

        mov     dword [r5pos], 0
        lea     rcx, [s_cx_hdr]
        call    r5_puts
        call    r5_emit
        call    tc_r5_put_hline

        xor     ebx, ebx
.row_loop:
        cmp     ebx, [g_cx_row_count]
        jae     .rows_done
        mov     eax, ebx
        imul    rax, rax, CX_ROW_SIZE
        lea     rsi, [g_cpuid_rows]
        add     rsi, rax

        mov     dword [r5pos], 0
        lea     rcx, [s_sp]
        call    r5_puts
        mov     eax, [rsi + CX_R_LEAF]
        call    r5_hex32
        mov     ecx, 14
        call    r5_pad

        lea     rcx, [s_sl]
        call    r5_puts
        mov     eax, [rsi + CX_R_SUBLEAF]
        call    r5_dec
        mov     ecx, 20
        call    r5_pad

        mov     eax, [rsi + CX_R_EAX]
        call    r5_hex32
        mov     ecx, 32
        call    r5_pad
        mov     eax, [rsi + CX_R_EBX]
        call    r5_hex32
        mov     ecx, 44
        call    r5_pad
        mov     eax, [rsi + CX_R_ECX]
        call    r5_hex32
        mov     ecx, 56
        call    r5_pad
        mov     eax, [rsi + CX_R_EDX]
        call    r5_hex32

        ; flag note
        mov     eax, [rsi + CX_R_FLAGS]
        test    eax, CXF_ZEROED
        jz      .not_zero
        lea     rcx, [s_allzero]
        call    r5_puts
.not_zero:
        call    r5_emit
        inc     ebx
        jmp     .row_loop
.rows_done:
        call    tc_r5_put_hline

        mov     dword [r5pos], 0
        lea     rcx, [s_cx_count]
        call    r5_puts
        mov     eax, [g_cx_row_count]
        call    r5_dec
        lea     rcx, [s_cx_bounded]
        call    r5_puts
        call    r5_emit

        call    tc_out_flush
        add     rsp, 56
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; =============================================================================
; tc_report5_features : dependency rules and the derivation for each capability
; =============================================================================
tc_report5_features:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 56

        mov     dword [r5pos], 0
        lea     rcx, [s_feat_title]
        call    r5_puts
        call    r5_emit
        call    r5_blank

        mov     rcx, s_t_rules
        xor     edx, edx
        call    r5_title
        mov     dword [r5pos], 0
        lea     rcx, [s_feat_hdr]
        call    r5_puts
        call    r5_emit
        call    tc_r5_put_hline

        xor     ebx, ebx
.f_loop:
        cmp     ebx, CAP_COUNT
        jae     .f_done
        mov     eax, ebx
        imul    eax, CAP_SIZE
        lea     rdx, [g_state + TC_CAPS]
        add     rdx, rax
        mov     rsi, rdx

        mov     dword [r5pos], 0
        mov     eax, ebx
        call    tc_cap_name
        call    r5_puts
        mov     ecx, 9
        call    r5_pad

        ; source
        mov     eax, [rsi + CAP_LEAF]
        call    r5_hex32
        lea     rcx, [s_colon]
        call    r5_puts
        mov     eax, [rsi + CAP_SUBLEAF]
        call    r5_dec
        mov     ecx, 24
        call    r5_pad

        ; bit
        mov     ecx, [rsi + CAP_BIT]
        mov     eax, 1
        shl     eax, cl
        call    r5_hex32
        mov     ecx, 36
        call    r5_pad

        ; verdict
        mov     eax, [rsi + CAP_L3]
        call    tc_r5_put_status
        call    r5_emit
        inc     ebx
        jmp     .f_loop
.f_done:
        call    tc_r5_put_hline
        call    r5_blank

        ; --- the rules themselves, quoted verbatim
        mov     rcx, s_t_ruledesc
        xor     edx, edx
        call    r5_title
        ; P5.2: print all FOUR rules. P5 printed three and referenced the now
        ; retired RULE_AES_GPR, so the MMX rule was never shown.
        mov     eax, RULE_BIT_ONLY
        call    r5_rule_line
        mov     eax, RULE_MMX_OSSTATE
        call    r5_rule_line
        mov     eax, RULE_XMM_OSSTATE
        call    r5_rule_line
        mov     eax, RULE_AVX_STATE
        call    r5_rule_line

        call    r5_blank
        mov     dword [r5pos], 0
        lea     rcx, [s_feat_foot]
        call    r5_puts
        call    r5_emit
        mov     dword [r5pos], 0
        lea     rcx, [s_feat_foot2]
        call    r5_puts
        call    r5_emit

        call    tc_out_flush
        add     rsp, 56
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; r5_rule_line : EAX = RULE_* -> emit "  <description>" as one indented line
; -----------------------------------------------------------------------------
r5_rule_line:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 40
        call    tc_cap_rule_desc
        push    rcx
        mov     dword [r5pos], 0
        lea     rcx, [s_two_sp]
        call    r5_puts
        pop     rcx
        call    r5_puts
        call    r5_emit
        leave
        ret

section .data
hexdigits       db  "0123456789abcdef"
s_crlf          db  13, 10, 0
s_0x            db  "0x", 0
s_slash         db  " / ", 0
s_colon         db  ":", 0
s_sp            db  "  ", 0
s_two_sp        db  "  ", 0
s_hash_sp       db  "# ", 0

s_t_identity    db  "IDENTITY", 0
s_t_matrix      db  "THREE-LAYER CAPABILITY MATRIX", 0
s_t_evidence    db  "RAW EVIDENCE (source of every verdict above)", 0
s_t_xsave       db  "XSAVE / AVX STATE EVIDENCE", 0
s_t_rules       db  "DEPENDENCY RULES", 0
s_t_ruledesc    db  "RULE DEFINITIONS", 0

s_rep_title     db  "TinyCPU v0.1.0-dev - CPU Deep Diagnostic Report", 0

s_k_vendor      db  "  Vendor:        ", 0
s_k_brand       db  "  Brand:         ", 0
s_k_maxleaves   db  "  Max leaves:    ", 0
s_k_osname      db  "  OS (detected) : ", 0
s_k_kernel      db  "  Kernel/build:  ", 0
s_k_virt        db  "  Virtualisation: ", 0

s_k_bit         db  "bit ", 0
s_k_raw         db  "raw ", 0
s_k_xcr0        db  "  XCR0 (low 32): ", 0
s_k_xcr0exec    db  "  XGETBV run:    ", 0
s_k_osxsave     db  "  OSXSAVE:       ", 0
s_k_avxhw       db  "  AVX hardware:  ", 0
s_k_avxosen     db  "  AVX OS enabled: ", 0
s_k_avxusable   db  "  AVX usable:    ", 0

s_m_hdr         db  "CAP              L1 HARDWARE      L2 OS ENABLE     L3 USABILITY      L2 REASON", 0
s_l2_note1      db  "L2 REASON semantics:", 0
s_l2_note2      db  "  NO_OS_GATE      : no OS arbitration exists (GPR-only instruction sets).", 0
s_l2_note3      db  "  EM/TS,EM/OSFXSR : the OS gate is architecturally real, but CR0/CR4 are", 0
s_l2_note4      db  "                    PRIVILEGED; a user-mode process cannot read them, so", 0
s_l2_note5      db  "                    L2 states the architectural gate, NOT a measurement.", 0
s_l2_note6      db  "  TRANSIENT_OS_MANAGED: CR0.TS lazy-save class; normal OS state, recovered", 0
s_l2_note7      db  "                    by the OS through #NM + CLTS. Never 'unsupported'.", 0
s_l2_note8      db  "  MEASURED        : the gate WAS observed - XCR0 read by the guarded XGETBV.", 0
s_e_hdr         db  "CAP        SOURCE          REG   BIT       RAW VALUE  OS-REQ (spec)", 0
s_osreq_none    db  "NONE", 0
s_osreq_mmx     db  "MMX_STATE(EM/TS)", 0
s_osreq_xmm     db  "XMM_STATE(EM/OSFXSR)", 0
s_osreq_xsave   db  "XSAVE(OSXSAVE+XCR0)", 0
s_r_eax         db  "EAX", 0
s_r_ebx         db  "EBX", 0
s_r_ecx         db  "ECX", 0
s_r_edx         db  "EDX", 0

s_cx_title      db  "TinyCPU v0.1.0-dev - CPUID Deep Dump", 0
s_cx_note       db  "Only leaves within the declared maximum are queried.", 0
s_cx_hdr        db  "  LEAF          SL    EAX         EBX         ECX         EDX", 0
s_sl            db  "sl ", 0
s_allzero       db  "   (all zero: unimplemented)", 0
s_cx_count      db  "Rows enumerated: ", 0
s_cx_bounded    db  "  (bounded table)", 0

s_feat_title    db  "TinyCPU v0.1.0-dev - Instruction Set Dependency Analysis", 0
s_feat_hdr      db  "CAP      SOURCE       BIT MASK     USABILITY", 0
s_feat_foot     db  "Every verdict above is derived from the raw bit recorded in the", 0
s_feat_foot2    db  "RAW EVIDENCE section of the deep report. Nothing is inferred from names.", 0
