; =============================================================================
; TinyCPU - report6.asm
; -----------------------------------------------------------------------------
; P6-C deep diagnostic report. Composes the sections that --report was missing:
;
;   * integrity status (g_cap_unset_count, g_cap_rule_errors) - REQUIRED
;   * CPU topology with its source leaf and guest caveat
;   * cache hierarchy with sizes and geometry
;   * hypervisor identification with the vendor-not-a-product disclaimer
;   * a data-provenance legend separating MEASURED / DERIVED / UNKNOWN /
;     UNOBSERVABLE / NOT_VERIFIED
;   * a detection-limits section listing unavailable and unknown fields
;
; It reads g_state, g_environ and g_topology and prints them. It performs no
; CPUID and takes no decisions, so it can be driven by the same table-driven
; double the P6-B collector tests use.
;
; Every line is built through the existing r5_* helpers from report5.asm, so
; there is exactly one formatter in the product.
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

extern r5_putc
extern r5_puts
extern r5_hex32
extern r5_dec
extern r5_pad
extern r5_emit
extern r5_blank
extern r5_title

extern tc_report5_caps

global tc_report6_deep

section .bss
alignb 8
r6q: resq 1

section .text

; helpers
r6_kv:  ; RCX = label (already padded), RAX = value -> "  label: value"
        push    rax
        call    r5_puts
        pop     rax
        call    r5_dec
        ret

r6_kvhex:
        push    rax
        call    r5_puts
        pop     rax
        call    r5_hex32
        ret

r6_bool: ; EAX = 0/1 -> prints OK / FAIL
        test    eax, eax
        jz      .zero
        lea     rcx, [v_ok]
        jmp     r5_puts
.zero:  lea     rcx, [v_bad]
        jmp     r5_puts

; =============================================================================
; tc_report6_deep : void(void)
; =============================================================================
tc_report6_deep:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 128

        ; ---------------------------------------------------------------
        ; 1. CAPABILITY MODEL + EVIDENCE (existing P5/P5.2 sections)
        ; ---------------------------------------------------------------
        call    tc_report5_caps

        ; ---------------------------------------------------------------
        ; 2. RULE INTEGRITY  (REQUIRED by P6-C)
        ; ---------------------------------------------------------------
        lea     rcx, [s_h_integrity]
        mov     edx, '-'
        call    r5_title
        call    r5_blank

        lea     rcx, [l_unset]
        call    r5_puts
        mov     eax, [g_cap_unset_count]
        call    r5_dec
        lea     rcx, [l_unset_tail]
        call    r5_puts
        call    r5_emit

        lea     rcx, [l_ruleerr]
        call    r5_puts
        mov     eax, [g_cap_rule_errors]
        call    r5_dec
        lea     rcx, [l_ruleerr_tail]
        call    r5_puts
        call    r5_emit

        ; verdict line: both must be zero
        mov     eax, [g_cap_unset_count]
        or      eax, [g_cap_rule_errors]
        lea     rcx, [l_integrity]
        call    r5_puts
        call    r6_bool
        call    r5_emit
        call    r5_blank

        ; ---------------------------------------------------------------
        ; 3. TOPOLOGY
        ; ---------------------------------------------------------------
        lea     rcx, [s_h_topo]
        mov     edx, '-'
        call    r5_title
        call    r5_blank

        lea     r13, [g_topology + TG_TOPO]
        mov     eax, [r13 + TP_STATE]
        cmp     eax, TCP_ST_DETECTED
        je      .topo_detail

        lea     rcx, [l_topo_state]
        call    r5_puts
        lea     rcx, [v_na]
        call    r5_puts
        call    r5_emit
        jmp     .cache

.topo_detail:
        lea     rcx, [l_topo_source]
        call    r5_puts
        mov     eax, [r13 + TP_SOURCE]
        cmp     eax, TCS_LEAF_1F
        jne     .src0b
        lea     rcx, [v_src1f]
        jmp     .srcput
.src0b:
        lea     rcx, [v_src0b]
.srcput:
        call    r5_puts
        call    r5_emit

        mov     eax, [r13 + TP_FLAGS]
        test    eax, TPF_VIRTUAL
        jz      .no_vw
        lea     rcx, [l_guest]
        call    r5_puts
        call    r5_emit
.no_vw:
        call    r5_blank
        lea     rcx, [h_topo_cols]
        call    r5_puts
        call    r5_emit

        xor     r12d, r12d
.t_row:
        cmp     r12d, [r13 + TP_ROWS]
        jae     .t_done
        lea     rdi, [r13 + TP_FIRST_ROW]
        imul    rbx, r12, TT_SIZE
        add     rdi, rbx
        mov     [rbp-64], rdi

        mov     eax, [rdi + TT_LEVEL]
        call    r5_dec
        mov     ecx, 5
        call    r5_pad
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TT_TYPE]
        call    r6_type_name
        mov     ecx, 20
        call    r5_pad
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TT_LP_COUNT]
        call    r5_dec
        mov     ecx, 30
        call    r5_pad
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TT_SHIFT]
        call    r5_dec
        mov     ecx, 38
        call    r5_pad
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TT_APIC_ID]
        call    r5_hex32
        call    r5_emit
        inc     r12d
        jmp     .t_row
.t_done:
        call    r5_blank
        lea     rcx, [l_lp_core]
        call    r5_puts
        mov     eax, [r13 + TP_SMT_LP]
        call    r5_dec
        call    r5_emit
        lea     rcx, [l_lp_pkg]
        call    r5_puts
        mov     eax, [r13 + TP_CORE_LP]
        call    r5_dec
        call    r5_emit
        call    r5_blank

        ; ---------------------------------------------------------------
        ; 4. CACHE
        ; ---------------------------------------------------------------
.cache:
        lea     rcx, [s_h_cache]
        mov     edx, '-'
        call    r5_title
        call    r5_blank

        lea     r14, [g_topology + TG_CACHE]
        mov     eax, [r14 + CH_STATE]
        cmp     eax, TCP_ST_DETECTED
        je      .c_detail
        lea     rcx, [l_cache_state]
        call    r5_puts
        lea     rcx, [v_na]
        call    r5_puts
        call    r5_emit
        jmp     .hv
.c_detail:
        lea     rcx, [h_cache_cols]
        call    r5_puts
        call    r5_emit

        xor     r12d, r12d
.c_row:
        cmp     r12d, [r14 + CH_ROWS]
        jae     .c_done
        lea     rdi, [r14 + CH_FIRST_ROW]
        imul    rbx, r12, TC_SIZE
        add     rdi, rbx
        mov     [rbp-64], rdi

        mov     eax, [rdi + TC_LEVEL]
        call    r5_dec
        mov     ecx, 5
        call    r5_pad
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TC_TYPE]
        call    r6_ctype_name
        mov     ecx, 20
        call    r5_pad
        mov     rdi, [rbp-64]
        mov     rax, [rdi + TC_SIZE_BYTES]
        test    rax, rax
        jz      .c_undef
        call    r6_dec64
        mov     ecx, 'B'
        call    r5_putc
        jmp     .c_szdone
.c_undef:
        lea     rcx, [v_undef]
        call    r5_puts
.c_szdone:
        mov     ecx, 40
        call    r5_pad
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TC_WAYS]
        call    r5_dec
        mov     ecx, 'x'
        call    r5_putc
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TC_LINE_SIZE]
        call    r5_dec
        mov     ecx, 54
        call    r5_pad
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TC_MAX_LP]
        call    r5_dec
        call    r5_emit
        inc     r12d
        jmp     .c_row
.c_done:
        call    r5_blank

        ; ---------------------------------------------------------------
        ; 5. HYPERVISOR
        ; ---------------------------------------------------------------
.hv:
        lea     rcx, [s_h_hv]
        mov     edx, '-'
        call    r5_title
        call    r5_blank

        lea     r15, [g_topology + TG_HV]
        lea     rcx, [l_hv_state]
        call    r5_puts
        mov     eax, [r15 + TV_STATE]
        call    r6_hv_state
        call    r5_emit

        lea     rcx, [l_hv_present]
        call    r5_puts
        mov     eax, [r15 + TV_PRESENT_BIT]
        call    r5_dec
        call    r5_emit

        lea     rcx, [l_hv_maxleaf]
        call    r5_puts
        mov     eax, [r15 + TV_MAX_LEAF]
        call    r5_hex32
        call    r5_emit

        lea     rcx, [l_hv_vendor]
        call    r5_puts
        mov     r14d, [r15 + TV_VENDOR_B]
        call    r6_4cc
        mov     r14d, [r15 + TV_VENDOR_C]
        call    r6_4cc
        mov     r14d, [r15 + TV_VENDOR_D]
        call    r6_4cc
        call    r5_emit
        call    r5_blank

        ; ---------------------------------------------------------------
        ; 6. DATA PROVENANCE LEGEND
        ; ---------------------------------------------------------------
        lea     rcx, [s_h_prov]
        mov     edx, '-'
        call    r5_title
        call    r5_blank
        lea     rcx, [p_measured]
        call    r5_puts
        call    r5_emit
        lea     rcx, [p_derived]
        call    r5_puts
        call    r5_emit
        lea     rcx, [p_unknown]
        call    r5_puts
        call    r5_emit
        lea     rcx, [p_unobs]
        call    r5_puts
        call    r5_emit
        lea     rcx, [p_notver]
        call    r5_puts
        call    r5_emit
        call    r5_blank

        ; ---------------------------------------------------------------
        ; 7. DETECTION LIMITS
        ; ---------------------------------------------------------------
        lea     rcx, [s_h_limits]
        mov     edx, '-'
        call    r5_title
        call    r5_blank
        lea     rcx, [x_lim1]
        call    r5_puts
        call    r5_emit
        lea     rcx, [x_lim2]
        call    r5_puts
        call    r5_emit
        lea     rcx, [x_lim3]
        call    r5_puts
        call    r5_emit
        lea     rcx, [x_lim4]
        call    r5_puts
        call    r5_emit
        lea     rcx, [x_lim5]
        call    r5_puts
        call    r5_emit
        lea     rcx, [x_lim6]
        call    r5_puts
        call    r5_emit
        call    r5_blank

.done:
        add     rsp, 128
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
; helpers
; ===========================================================================
r6_dec64:
        push    rbx
        push    rsi
        sub     rsp, 32
        lea     rsi, [rsp]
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
        movzx   ecx, byte [rsi + rbx]
        call    r5_putc
        test    ebx, ebx
        jnz     .o
        add     rsp, 32
        pop     rsi
        pop     rbx
        ret

r6_4cc:
        push    rbx
        push    rsi
        mov     ebx, r14d
        mov     esi, 4
.b:     mov     ecx, ebx
        and     ecx, 0xFF
        test    cl, cl
        jz      .skip
        cmp     cl, 0x20
        jb      .skip
        cmp     cl, 0x7E
        ja      .dot
        call    r5_putc
        jmp     .next
.dot:   mov     ecx, '.'
        call    r5_putc
.next:  shr     ebx, 8
        dec     esi
        jnz     .b
.skip:  pop     rsi
        pop     rbx
        ret

r6_type_name:
        cmp     eax, TCL_SMT
        je      .smt
        cmp     eax, TCL_CORE
        je      .core
        cmp     eax, TCL_MODULE
        je      .mod
        cmp     eax, TCL_TILE
        je      .tile
        cmp     eax, TCL_DIE
        je      .die
        lea     rcx, [v_unk_type]
        jmp     r5_puts
.smt:   lea     rcx, [v_smt]
        jmp     r5_puts
.core:  lea     rcx, [v_core]
        jmp     r5_puts
.mod:   lea     rcx, [v_module]
        jmp     r5_puts
.tile:  lea     rcx, [v_tile]
        jmp     r5_puts
.die:   lea     rcx, [v_die]
        jmp     r5_puts

r6_ctype_name:
        cmp     eax, TCC_DATA
        je      .data
        cmp     eax, TCC_INSTRUCTION
        je      .inst
        cmp     eax, TCC_UNIFIED
        je      .uni
        lea     rcx, [v_unk_cache]
        jmp     r5_puts
.data:  lea     rcx, [v_data]
        jmp     r5_puts
.inst:  lea     rcx, [v_inst]
        jmp     r5_puts
.uni:   lea     rcx, [v_unified]
        jmp     r5_puts

r6_hv_state:
        cmp     eax, TCH_DETECTED
        je      .d
        cmp     eax, TCH_NOT_DETECTED
        je      .nd
        cmp     eax, TCH_HV_UNIDENT
        je      .hu
        lea     rcx, [v_unknown]
        jmp     r5_puts
.d:     lea     rcx, [v_detected]
        jmp     r5_puts
.nd:    lea     rcx, [v_notdet]
        jmp     r5_puts
.hu:    lea     rcx, [v_hvunident]
        jmp     r5_puts

section .data
s_h_integrity db  "RULE INTEGRITY", 0
s_h_topo      db  "CPU TOPOLOGY", 0
s_h_cache     db  "CACHE HIERARCHY", 0
s_h_hv        db  "HYPERVISOR", 0
s_h_prov      db  "DATA PROVENANCE", 0
s_h_limits    db  "DETECTION LIMITS", 0

l_unset        db  "  Capabilities with unassigned L2_REASON : ", 0
l_unset_tail   db  "   (g_cap_unset_count; 0 = every capability got a rule)", 0
l_ruleerr      db  "  Unrecognised rule dispatch errors     : ", 0
l_ruleerr_tail db  "   (g_cap_rule_errors; 0 = every rule id was understood)", 0
l_integrity    db  "  Integrity verdict                     : ", 0
l_topo_state   db  "  Topology: ", 0
l_topo_source  db  "  Source leaf   : ", 0
l_guest        db  "  !! Hypervisor present: these topology figures describe the GUEST, not the silicon.", 0
h_topo_cols    db  "LVL  TYPE                LP-COUNT  SHIFT  X2APIC-ID", 0
l_lp_core      db  "  Logical processors per core    : ", 0
l_lp_pkg       db  "  Logical processors per package : ", 0
l_cache_state  db  "  Cache: ", 0
h_cache_cols   db  "LVL  TYPE                SIZE      WAYSxLINE  SHARED-BY", 0
l_hv_state     db  "  State         : ", 0
l_hv_present   db  "  Present bit   : CPUID.1:ECX[31] = ", 0
l_hv_maxleaf   db  "  Max HV leaf   : ", 0
l_hv_vendor    db  "  Vendor (4CC)  : ", 0

p_measured db  "  MEASURED    - read from CPUID, CPU registers or an OS interface at run time.", 0
p_derived  db  "  DERIVED     - computed from MEASURED values by a documented rule (cache size, LP/core).", 0
p_unknown  db  "  UNKNOWN     - the probe could not reach a conclusion within safe bounds.", 0
p_unobs    db  "  UNOBSERVABLE- architecturally real but not readable from user mode (CR0/CR4 gate bits).", 0
p_notver   db  "  NOT_VERIFIED- supported by the code path but not observed on real hardware in this build.", 0

x_lim1 db  "  * CR0.EM / CR0.TS / CR4.OSFXSR / CR0.MP are PRIVILEGED. A user-mode process cannot", 0
x_lim2 db  "    read them, so the L2 OS-enablement layer states the architectural gate rather than a", 0
x_lim3 db  "    measurement. Only the AVX layer is genuinely measured, through a guarded XGETBV.", 0
x_lim4 db  "  * Topology and cache figures are what THIS execution environment exposes. Under a", 0
x_lim5 db  "    hypervisor they describe the guest, not the physical package.", 0
x_lim6 db  "  * Vendor strings are raw CPUID evidence and are NOT interpreted as a VM product.", 0

v_ok         db  "consistent", 0
v_bad        db  "INCONSISTENT (see counts above)", 0
v_na         db  "NOT_AVAILABLE", 0
v_undef      db  "undefined", 0
v_detected   db  "DETECTED", 0
v_notdet     db  "NOT_DETECTED (no hypervisor-present signal; NOT a bare-metal claim)", 0
v_hvunident  db  "HV_UNIDENTIFIED (present, vendor signature unusable)", 0
v_unknown    db  "UNKNOWN", 0
v_src1f      db  "CPUID leaf 0x1F (V2 extended topology)", 0
v_src0b      db  "CPUID leaf 0x0B (V1 fallback; 0x1F unavailable)", 0
v_smt        db  "SMT", 0
v_core       db  "CORE", 0
v_module     db  "MODULE", 0
v_tile       db  "TILE", 0
v_die        db  "DIE", 0
v_unk_type   db  "UNKNOWN-TYPE", 0
v_data       db  "DATA", 0
v_inst       db  "INSTRUCTION", 0
v_unified    db  "UNIFIED", 0
v_unk_cache  db  "UNKNOWN-CACHETYPE", 0
