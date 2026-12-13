; =============================================================================
; TinyCPU - export6.asm
; -----------------------------------------------------------------------------
; P6-C TXT / CSV export.
;
; HOW TXT IS PRODUCED WITHOUT A SECOND REPORT IMPLEMENTATION
;   Every report line ultimately goes through tc_out_puts(). export6 installs a
;   capture sink by setting g_export_sink; tc_out_puts checks that pointer and,
;   when non-zero, appends to the export buffer instead of the terminal. The
;   TXT export therefore contains EXACTLY what --report prints, by construction.
;
; HOW CSV AVOIDS THE SURFACE-STRUCTURE PROBLEM
;   The CSV writer walks the same g_state / g_topology records directly and
;   emits one fixed-width schema. Section headers ("# SECTION,name") let a
;   reader find each table; every table has a fixed column list stated in its
;   own header line.
;
; STATUS IS NEVER A VALUE
;   Each capability row carries three explicit status columns plus the L2
;   reason. Cache rows carry a size_status column: a size that could not be
;   computed leaves the numeric cell EMPTY and sets size_status=undefined, so a
;   blank cell is never mistaken for zero.
;
; EXCLUSIVE CREATE
;   Writing goes through terr_export, which is CREATE_NEW on Windows and
;   O_EXCL on Linux. An existing file is never truncated or replaced.
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "capability.inc"
%include "environ.inc"
%include "topo.inc"

extern g_state
extern g_environ
extern g_topology
extern g_cap_rule_errors
extern g_cap_unset_count
extern tc_cap_name
extern tc_report6_deep
extern terr_export

global g_export_sink
global g_export_pos
global tc_export_sink_put

global tc_export_txt
global tc_export_csv
global tc_export_build_csv
global tc_export_build_txt

%define EXP_OK        0
%define EXP_EXISTS    1
%define EXP_BADPATH   2
%define EXP_WRITEFAIL 3

%define EXTBUF_SIZE   49152

section .bss
alignb 16
extbuf:     resb EXTBUF_SIZE
global g_export_sink
global g_export_pos
global tc_export_sink_put
g_export_sink:  resd 1
g_export_pos:   resd 1
extlen:     resd 1
extpos:     resd 1

section .text

; ---------------------------------------------------------------------------
; buffer writers
; ---------------------------------------------------------------------------
xb_putc:
        mov     ecx, [extpos]
        cmp     ecx, EXTBUF_SIZE - 4
        jae     .full
        lea     rdx, [extbuf]
        mov     [rdx + rcx], al
        inc     ecx
        mov     [extpos], ecx
.full:  ret

xb_puts:  ; RCX = NUL-terminated string
        push    rsi
        mov     rsi, rcx
.l:     mov     al, [rsi]
        test    al, al
        jz      .e
        call    xb_putc
        inc     rsi
        jmp     .l
.e:     pop     rsi
        ret

xb_dec:
        push    rbx
        push    rsi
        lea     rsi, [rbp-160]
        xor     ebx, ebx
        mov     ecx, 10
.d:     xor     edx, edx
        div     ecx
        add     dl, '0'
        mov     [rsi + rbx], dl
        inc     ebx
        test    eax, eax
        jnz     .d
.o:     dec     ebx
        movzx   eax, byte [rsi + rbx]
        call    xb_putc
        test    ebx, ebx
        jnz     .o
        pop     rsi
        pop     rbx
        ret

xb_dec64:
        push    rbx
        push    rsi
        lea     rsi, [rbp-160]
        xor     ebx, ebx
        mov     rcx, 10
.d:     xor     edx, edx
        div     rcx
        add     dl, '0'
        mov     [rsi + rbx], dl
        inc     ebx
        test    rax, rax
        jnz     .d
.o:     dec     ebx
        movzx   eax, byte [rsi + rbx]
        call    xb_putc
        test    ebx, ebx
        jnz     .o
        pop     rsi
        pop     rbx
        ret

xb_nl:
        mov     al, 10
        jmp     xb_putc

xb_comma:
        mov     al, ','
        jmp     xb_putc

; CSV field: quote when the text contains a comma, a quote or a newline.
xb_csv:   ; RCX = string
        push    rsi
        push    rbx
        mov     rsi, rcx
        mov     rbx, rsi
.sc:    mov     al, [rbx]
        test    al, al
        jz      .plain
        cmp     al, ','
        je      .qd
        cmp     al, '"'
        je      .qd
        cmp     al, 10
        je      .qd
        inc     rbx
        jmp     .sc
.qd:    mov     al, '"'
        call    xb_putc
.q:     mov     al, [rsi]
        test    al, al
        jz      .qe
        cmp     al, '"'
        jne     .qp
        mov     al, '"'
        call    xb_putc
        mov     al, '"'
.qp:    call    xb_putc
        inc     rsi
        jmp     .q
.qe:    mov     al, '"'
        call    xb_putc
        pop     rbx
        pop     rsi
        ret
.plain:
        mov     al, [rsi]
        test    al, al
        jz      .pd
        call    xb_putc
        inc     rsi
        jmp     .plain
.pd:    pop     rbx
        pop     rsi
        ret

; ---------------------------------------------------------------------------
; naming helpers
; ---------------------------------------------------------------------------
st_name:
        cmp     eax, ST_SUPPORTED
        je      .s
        cmp     eax, ST_NOT_SUPPORTED
        je      .ns
        cmp     eax, ST_NOT_AVAILABLE
        je      .na
        lea     rcx, [v_nc]
        ret
.s:     lea     rcx, [v_sup]
        ret
.ns:    lea     rcx, [v_nsup]
        ret
.na:    lea     rcx, [v_navail]
        ret

l2r_name:
        cmp     eax, L2R_NO_OS_GATE
        je      .a
        cmp     eax, L2R_UNOBSERVABLE_PRIV
        je      .b
        cmp     eax, L2R_LEAF_ABSENT
        je      .c
        cmp     eax, L2R_TRANSIENT_OS_MANAGED
        je      .d
        cmp     eax, L2R_MEASURED
        je      .e
        cmp     eax, L2R_NOT_CHECKED
        je      .f
        lea     rcx, [v_unset]
        ret
.a:     lea     rcx, [v_nogate]
        ret
.b:     lea     rcx, [v_unobs]
        ret
.c:     lea     rcx, [v_absent]
        ret
.d:     lea     rcx, [v_trans]
        ret
.e:     lea     rcx, [v_meas]
        ret
.f:     lea     rcx, [v_notchk]
        ret

osreq_name:
        cmp     eax, OSREQ_NONE
        je      .a
        cmp     eax, OSREQ_MMX_STATE
        je      .b
        cmp     eax, OSREQ_XMM_STATE
        je      .c
        cmp     eax, OSREQ_XSAVE
        je      .d
        lea     rcx, [v_unknown]
        ret
.a:     lea     rcx, [v_req_none]
        ret
.b:     lea     rcx, [v_req_mmx]
        ret
.c:     lea     rcx, [v_req_xmm]
        ret
.d:     lea     rcx, [v_req_xsave]
        ret

tstat_name:
        cmp     eax, TCP_ST_DETECTED
        je      .d
        cmp     eax, TCP_ST_NOT_AVAILABLE
        je      .n
        cmp     eax, TCP_ST_NOT_CHECKED
        je      .c
        lea     rcx, [v_unknown]
        ret
.d:     lea     rcx, [v_detected]
        ret
.n:     lea     rcx, [v_na]
        ret
.c:     lea     rcx, [v_nc]
        ret

hvstat_name:
        cmp     eax, TCH_DETECTED
        je      .d
        cmp     eax, TCH_NOT_DETECTED
        je      .n
        cmp     eax, TCH_HV_UNIDENT
        je      .u
        lea     rcx, [v_unknown]
        ret
.d:     lea     rcx, [v_detected]
        ret
.n:     lea     rcx, [v_notdet]
        ret
.u:     lea     rcx, [v_hvuni]
        ret

ttype_name:
        cmp     eax, TCL_SMT
        je      .a
        cmp     eax, TCL_CORE
        je      .b
        cmp     eax, TCL_DIE
        je      .c
        cmp     eax, TCL_MODULE
        je      .d
        cmp     eax, TCL_TILE
        je      .e
        lea     rcx, [v_sh_unknown]
        ret
.a:     lea     rcx, [v_smt]
        ret
.b:     lea     rcx, [v_core]
        ret
.c:     lea     rcx, [v_die]
        ret
.d:     lea     rcx, [v_module]
        ret
.e:     lea     rcx, [v_tile]
        ret

ctype_name:
        cmp     eax, TCC_DATA
        je      .a
        cmp     eax, TCC_INSTRUCTION
        je      .b
        cmp     eax, TCC_UNIFIED
        je      .c
        lea     rcx, [v_csh_unknown]
        ret
.a:     lea     rcx, [v_data]
        ret
.b:     lea     rcx, [v_inst]
        ret
.c:     lea     rcx, [v_unified]
        ret

xb_4cc:   ; R14D = four characters little-endian
        ; xb_putc takes the character in AL, so each byte is moved into EAX
        ; before the call. Leaving it in ECX wrote the wrong byte (the comma
        ; left over from xb_comma), which produced a malformed CSV row.
        push    rbx
        push    rsi
        mov     ebx, r14d
        mov     esi, 4
.b:     mov     eax, ebx
        and     eax, 0xFF
        test    al, al
        jz      .skip
        cmp     al, 0x20
        jb      .skip
        cmp     al, 0x7E
        ja      .dot
        call    xb_putc
        jmp     .next
.dot:   mov     al, '.'
        call    xb_putc
.next:  shr     ebx, 8
        dec     esi
        jnz     .b
.skip:  pop     rsi
        pop     rbx
        ret

; ===========================================================================
; tc_export_sink_put
;   RCX = NUL-terminated string. Appends to the capture buffer and returns with
;   EAX = 1 (handled) so the caller knows to skip the terminal write.
;   Only active while g_export_sink != 0.
; ===========================================================================
tc_export_sink_put:
        push    rsi
        push    rbx
        mov     rsi, rcx
        mov     ebx, [g_export_pos]
.l:     mov     al, [rsi]
        test    al, al
        jz      .done
        cmp     ebx, EXTBUF_SIZE - 4
        jae     .done
        lea     rdx, [extbuf]
        mov     [rdx + rbx], al
        inc     ebx
        inc     rsi
        jmp     .l
.done:  mov     [g_export_pos], ebx
        mov     eax, 1
        pop     rbx
        pop     rsi
        ret

; ===========================================================================
; tc_export_build_txt
;   Captures the real report text. The r5 output path (tc_out_puts) checks
;   g_export_sink; when set it appends here instead of writing to the terminal.
; ===========================================================================
tc_export_build_txt:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 96

        mov     dword [extpos], 0
        mov     dword [extlen], 0

        ; install the capture sink, then run the real report
        mov     dword [g_export_sink], 1
        mov     dword [g_export_pos], 0
        call    tc_report6_deep
        mov     eax, [g_export_pos]
        mov     [extlen], eax
        mov     dword [g_export_sink], 0

        leave
        ret

; ===========================================================================
; tc_export_build_csv
; ===========================================================================
tc_export_build_csv:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 232

        mov     dword [extpos], 0

        ; ---------------- environment --------------------------------------
        lea     rcx, [c_env_hdr]
        call    xb_puts
        call    xb_nl
        lea     rcx, [c_env_cols]
        call    xb_puts
        call    xb_nl

        lea     rcx, [v_os]
        call    xb_csv
        call    xb_comma
        lea     rcx, [g_environ + ENV_OS_BUF]
        call    xb_csv
        call    xb_comma
        lea     rcx, [g_environ + ENV_KERNEL_BUF]
        call    xb_csv
        call    xb_comma
        lea     rcx, [g_environ + ENV_VIRT_BUF]
        call    xb_csv
        call    xb_nl
        call    xb_nl

        ; ---------------- capabilities -------------------------------------
        lea     rcx, [c_cap_hdr]
        call    xb_puts
        call    xb_nl
        lea     rcx, [c_cap_cols]
        call    xb_puts
        call    xb_nl

        xor     r12d, r12d
.c_row:
        cmp     r12d, CAP_COUNT
        jae     .c_done
        lea     rbx, [g_state + TC_CAPS]
        mov     eax, r12d
        imul    rax, CAP_SIZE
        add     rbx, rax
        mov     [rbp-64], rbx

        mov     eax, r12d
        call    tc_cap_name             ; EAX = index -> RCX = name
        ; (tc_cap_name already returned the name pointer in RCX)
        call    xb_csv
        call    xb_comma

        mov     rbx, [rbp-64]
        mov     eax, [rbx + CAP_LEAF]
        call    xb_dec
        mov     al, ':'
        call    xb_putc
        mov     rbx, [rbp-64]
        mov     eax, [rbx + CAP_SUBLEAF]
        call    xb_dec
        call    xb_comma

        mov     rbx, [rbp-64]
        mov     eax, [rbx + CAP_RAW]
        call    xb_dec
        call    xb_comma

        mov     rbx, [rbp-64]
        mov     eax, [rbx + CAP_L1]
        call    st_name
        call    xb_csv
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + CAP_L2]
        call    st_name
        call    xb_csv
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + CAP_L3]
        call    st_name
        call    xb_csv
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + CAP_L2_REASON]
        call    l2r_name
        call    xb_csv
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + CAP_OS_REQ]
        call    osreq_name
        call    xb_csv
        call    xb_nl

        inc     r12d
        jmp     .c_row
.c_done:
        call    xb_nl

        ; ---------------- topology -----------------------------------------
        lea     rcx, [c_topo_hdr]
        call    xb_puts
        call    xb_nl
        lea     rcx, [c_topo_cols]
        call    xb_puts
        call    xb_nl

        lea     r13, [g_topology + TG_TOPO]
        cmp     dword [r13 + TP_STATE], TCP_ST_DETECTED
        jne     .t_na
        xor     r12d, r12d
.t_row:
        cmp     r12d, [r13 + TP_ROWS]
        jae     .t_done
        lea     rbx, [r13 + TP_FIRST_ROW]
        mov     eax, r12d
        imul    rax, TT_SIZE
        add     rbx, rax
        mov     [rbp-64], rbx

        lea     rcx, [v_detected]
        call    xb_csv
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + TT_LEVEL]
        call    xb_dec
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + TT_TYPE]
        call    ttype_name
        call    xb_csv
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + TT_LP_COUNT]
        call    xb_dec
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + TT_SHIFT]
        call    xb_dec
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + TT_APIC_ID]
        call    xb_dec
        call    xb_comma
        mov     eax, [r13 + TP_FLAGS]
        and     eax, TPF_VIRTUAL
        jz      .t_sc
        lea     rcx, [v_guest]
        jmp     .t_sc2
.t_sc:  lea     rcx, [v_silicon]
.t_sc2: call    xb_csv
        call    xb_nl
        inc     r12d
        jmp     .t_row
.t_na:
        mov     eax, [r13 + TP_STATE]
        call    tstat_name
        call    xb_csv
        call    xb_nl
.t_done:
        call    xb_nl

        ; ---------------- cache ---------------------------------------------
        lea     rcx, [c_cache_hdr]
        call    xb_puts
        call    xb_nl
        lea     rcx, [c_cache_cols]
        call    xb_puts
        call    xb_nl

        lea     r14, [g_topology + TG_CACHE]
        cmp     dword [r14 + CH_STATE], TCP_ST_DETECTED
        jne     .k_na
        xor     r12d, r12d
.k_row:
        cmp     r12d, [r14 + CH_ROWS]
        jae     .k_done
        lea     rbx, [r14 + CH_FIRST_ROW]
        mov     eax, r12d
        imul    rax, TC_SIZE
        add     rbx, rax
        mov     [rbp-64], rbx

        lea     rcx, [v_detected]
        call    xb_csv
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + TC_LEVEL]
        call    xb_dec
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + TC_TYPE]
        call    ctype_name
        call    xb_csv
        call    xb_comma

        ; size cell: EMPTY when undefined, never a fabricated 0
        mov     rbx, [rbp-64]
        mov     rax, [rbx + TC_SIZE_BYTES]
        test    rax, rax
        jz      .k_nosize
        call    xb_dec64
.k_nosize:
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + TC_WAYS]
        call    xb_dec
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + TC_LINE_SIZE]
        call    xb_dec
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     eax, [rbx + TC_MAX_LP]
        call    xb_dec
        call    xb_comma
        mov     rbx, [rbp-64]
        mov     rax, [rbx + TC_SIZE_BYTES]
        test    rax, rax
        jz      .k_ust
        lea     rcx, [v_meas]
        jmp     .k_st
.k_ust: lea     rcx, [v_undef]
.k_st:  call    xb_csv
        call    xb_nl
        inc     r12d
        jmp     .k_row
.k_na:
        mov     eax, [r14 + CH_STATE]
        call    tstat_name
        call    xb_csv
        call    xb_nl
.k_done:
        call    xb_nl

        ; ---------------- hypervisor ----------------------------------------
        lea     rcx, [c_hv_hdr]
        call    xb_puts
        call    xb_nl
        lea     rcx, [c_hv_cols]
        call    xb_puts
        call    xb_nl

        lea     r15, [g_topology + TG_HV]
        mov     eax, [r15 + TV_STATE]
        call    hvstat_name
        call    xb_csv
        call    xb_comma
        mov     eax, [r15 + TV_PRESENT_BIT]
        call    xb_dec
        call    xb_comma
        mov     eax, [r15 + TV_MAX_LEAF]
        call    xb_dec
        call    xb_comma
        mov     r14d, [r15 + TV_VENDOR_B]
        call    xb_4cc
        mov     r14d, [r15 + TV_VENDOR_C]
        call    xb_4cc
        mov     r14d, [r15 + TV_VENDOR_D]
        call    xb_4cc
        call    xb_nl
        call    xb_nl

        ; ---------------- integrity -----------------------------------------
        lea     rcx, [c_int_hdr]
        call    xb_puts
        call    xb_nl
        lea     rcx, [c_int_cols]
        call    xb_puts
        call    xb_nl
        lea     rcx, [v_integrity]
        call    xb_csv
        call    xb_comma
        mov     eax, [g_cap_unset_count]
        call    xb_dec
        call    xb_comma
        mov     eax, [g_cap_rule_errors]
        call    xb_dec
        call    xb_nl
        call    xb_nl

        ; ---------------- limitations ---------------------------------------
        lea     rcx, [c_lim_hdr]
        call    xb_puts
        call    xb_nl
        lea     rcx, [c_lim_cols]
        call    xb_puts
        call    xb_nl
        lea     rcx, [l_priv]
        call    xb_csv
        call    xb_comma
        lea     rcx, [l_priv_d]
        call    xb_csv
        call    xb_nl
        lea     rcx, [l_guest_lim]
        call    xb_csv
        call    xb_comma
        lea     rcx, [l_guest_lim_d]
        call    xb_csv
        call    xb_nl
        lea     rcx, [l_vendor_lim]
        call    xb_csv
        call    xb_comma
        lea     rcx, [l_vendor_lim_d]
        call    xb_csv
        call    xb_nl

        mov     eax, [extpos]
        mov     [extlen], eax
        add     rsp, 232
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; ===========================================================================
; writers
; ===========================================================================
; ---------------------------------------------------------------------------
; Writers.
;
; These deliberately keep the path in RBX (callee-saved) and use NO stack
; locals at all, so there is no chance of a frame local aliasing a Win64
; outgoing argument slot. The build helpers are called first, then the path is
; reloaded from RBX immediately before the write.
; ---------------------------------------------------------------------------
tc_export_txt:
        push    rbx
        mov     rbx, rcx
        call    tc_export_build_txt
        lea     rcx, [extbuf]
        mov     edx, [extlen]
        mov     r8, rbx
        call    terr_export
        call    map_exp
        pop     rbx
        ret

tc_export_csv:
        push    rbx
        mov     rbx, rcx
        call    tc_export_build_csv
        lea     rcx, [extbuf]
        mov     edx, [extlen]
        mov     r8, rbx
        call    terr_export
        call    map_exp
        pop     rbx
        ret
; map TERM_EXPORT_* (EAX) -> EXP_* (EAX)
map_exp:
        cmp     eax, 1
        je      .ex
        ; TERM_EXPORT_OK is 0
        test    eax, eax
        jz      .ok
        cmp     eax, 2
        je      .bp
        mov     eax, EXP_WRITEFAIL
        ret
.ok:    xor     eax, eax
        ret
.ex:    mov     eax, EXP_EXISTS
        ret
.bp:    mov     eax, EXP_BADPATH
        ret

section .data
c_env_hdr    db  "# SECTION,environment", 0
c_env_cols   db  "key,os,kernel,virtualization", 0
c_cap_hdr    db  "# SECTION,capabilities", 0
c_cap_cols   db  "capability,source,raw,L1_status,L2_status,L3_status,L2_reason,os_requirement", 0
c_topo_hdr   db  "# SECTION,topology", 0
c_topo_cols  db  "status,level,type,logical_processors,shift,x2apic_id,scope", 0
c_cache_hdr  db  "# SECTION,cache", 0
c_cache_cols db  "status,level,type,size_bytes,ways,line_size,shared_by,size_status", 0
c_hv_hdr     db  "# SECTION,hypervisor", 0
c_hv_cols    db  "state,present_bit,max_leaf,vendor_4cc", 0
c_int_hdr    db  "# SECTION,integrity", 0
c_int_cols   db  "metric,cap_unset_count,cap_rule_errors", 0
c_lim_hdr    db  "# SECTION,limitations", 0
c_lim_cols   db  "limitation,explanation", 0

v_os         db  "os", 0
v_integrity  db  "rule_integrity", 0

v_sup        db  "SUPPORTED", 0
v_nsup       db  "NOT_SUPPORTED", 0
v_navail     db  "NOT_AVAILABLE", 0
v_nc         db  "NOT_CHECKED", 0
v_nogate     db  "NO_OS_GATE", 0
v_unobs      db  "UNOBSERVABLE_PRIVILEGED", 0
v_absent     db  "LEAF_ABSENT", 0
v_trans      db  "TRANSIENT_OS_MANAGED", 0
v_meas       db  "MEASURED", 0
v_notchk     db  "NOT_CHECKED", 0
v_unset      db  "UNSET", 0
v_detected   db  "DETECTED", 0
v_na         db  "NOT_AVAILABLE", 0
v_unknown    db  "UNKNOWN", 0
v_notdet     db  "NOT_DETECTED", 0
v_hvuni      db  "HV_UNIDENTIFIED", 0
v_smt        db  "SMT", 0
v_core       db  "CORE", 0
v_die        db  "DIE", 0
v_module     db  "MODULE", 0
v_tile       db  "TILE", 0
v_sh_unknown db  "UNKNOWN_TYPE", 0
v_data       db  "DATA", 0
v_inst       db  "INSTRUCTION", 0
v_unified    db  "UNIFIED", 0
v_csh_unknown db "UNKNOWN_CACHETYPE", 0
v_guest      db  "guest", 0
v_silicon    db  "silicon", 0
v_undef      db  "undefined", 0
v_req_none   db  "NONE", 0
v_req_mmx    db  "MMX_STATE", 0
v_req_xmm    db  "XMM_STATE", 0
v_req_xsave  db  "XSAVE", 0

l_priv        db  "privileged_registers", 0
l_priv_d      db  "CR0/CR4 gate bits are not readable from user mode; L2 states the architectural gate, not a measurement", 0
l_guest_lim   db  "guest_topology", 0
l_guest_lim_d db  "under a hypervisor the topology and cache figures describe the guest, not the physical package", 0
l_vendor_lim  db  "hypervisor_vendor", 0
l_vendor_lim_d db "the vendor 4CC is raw evidence and is not interpreted as a VM product", 0
