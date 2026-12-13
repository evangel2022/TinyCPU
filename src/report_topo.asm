; =============================================================================
; TinyCPU - report_topo.asm
; -----------------------------------------------------------------------------
; Presentation for the P6-B topology / cache / hypervisor data model.
;
; Reads g_topology and prints it. Performs NO CPUID and takes NO decisions:
; every number here was already collected, bounded and status-tagged by
; topo_collect.asm. That separation is what allows the collector to be driven
; by the table-driven test double.
;
; HONESTY RULES ENFORCED HERE
;   - a status other than DETECTED prints a word, never fabricated numbers;
;   - under a hypervisor the figures are labelled as the GUEST's;
;   - a cache whose size could not be computed prints "undefined", not 0.
;
; All line assembly uses the existing report5 helpers (r5_putc / r5_puts /
; r5_hex32 / r5_dec / r5_pad / r5_emit) rather than a second private formatter.
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "capability.inc"
%include "environ.inc"
%include "topo.inc"

extern g_topology
extern g_environ

extern r5_putc
extern r5_puts
extern r5_hex32
extern r5_dec
extern r5_pad
extern r5_emit
extern r5_blank

global tbp_topo_report

section .bss
alignb 8
tbp_q:   resq 1

section .text

; =============================================================================
; tbp_topo_report : void(void)
; =============================================================================
tbp_topo_report:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 88

        ; NOTE: TG_TOPO/TG_CACHE/TG_HV are offsets into g_topology. Every
        ; section below must add its own base, otherwise it reads the topology
        ; block instead of its own (this exact omission made the cache section
        ; print topology bytes as cache geometry).
        lea     r13, [g_topology + TG_TOPO]

        ; ---------------------------------------------------------------
        ; TOPOLOGY
        ; ---------------------------------------------------------------
        call    r5_blank
        lea     rcx, [s_h_topo]
        call    r5_puts
        call    r5_emit
        lea     rcx, [s_sep]
        call    r5_puts
        call    r5_emit

        mov     eax, [r13 + TP_STATE]
        cmp     eax, TCP_ST_DETECTED
        je      .topo_detail

        lea     rcx, [s_topo_state]
        call    r5_puts
        mov     eax, [r13 + TP_STATE]
        call    tbp_state_word
        call    r5_emit
        jmp     .cache_sec

.topo_detail:
        lea     rcx, [s_topo_source]
        call    r5_puts
        mov     eax, [r13 + TP_SOURCE]
        cmp     eax, TCS_LEAF_1F
        jne     .src0b
        lea     rcx, [s_src1f]
        jmp     .srcput
.src0b:
        lea     rcx, [s_src0b]
.srcput:
        call    r5_puts
        call    r5_emit

        mov     eax, [r13 + TP_FLAGS]
        test    eax, TPF_VIRTUAL
        jz      .no_vw
        lea     rcx, [s_virt_warn]
        call    r5_puts
        call    r5_emit
.no_vw:
        call    r5_blank
        lea     rcx, [s_topo_hdr]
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

        ; level
        mov     eax, [rdi + TT_LEVEL]
        call    r5_dec
        mov     ecx, 5                  ; pad to col 5
        call    r5_pad

        ; type name
        mov     eax, [rdi + TT_TYPE]
        call    tbp_type_name
        mov     ecx, 20
        call    r5_pad

        ; logical processors
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TT_LP_COUNT]
        call    r5_dec
        mov     ecx, 32
        call    r5_pad

        ; shift
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TT_SHIFT]
        call    r5_dec
        mov     ecx, 42
        call    r5_pad

        ; x2APIC id
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TT_APIC_ID]
        call    r5_hex32
        call    r5_emit

        inc     r12d
        jmp     .t_row
.t_done:
        call    r5_blank
        lea     rcx, [s_derived_smt]
        call    r5_puts
        mov     eax, [r13 + TP_SMT_LP]
        call    r5_dec
        lea     rcx, [s_per_core]
        call    r5_puts
        call    r5_emit

        lea     rcx, [s_derived_pkg]
        call    r5_puts
        mov     eax, [r13 + TP_CORE_LP]
        call    r5_dec
        lea     rcx, [s_per_pkg]
        call    r5_puts
        call    r5_emit

        ; ---------------------------------------------------------------
        ; CACHE
        ; ---------------------------------------------------------------
.cache_sec:
        lea     r13, [g_topology + TG_CACHE]
        call    r5_blank
        lea     rcx, [s_h_cache]
        call    r5_puts
        call    r5_emit
        lea     rcx, [s_sep]
        call    r5_puts
        call    r5_emit

        mov     eax, [r13 + CH_STATE]
        cmp     eax, TCP_ST_DETECTED
        je      .cache_detail

        lea     rcx, [s_cache_state]
        call    r5_puts
        mov     eax, [r13 + CH_STATE]
        call    tbp_state_word
        call    r5_emit
        jmp     .hv_sec

.cache_detail:
        lea     rcx, [s_cache_hdr]
        call    r5_puts
        call    r5_emit

        xor     r12d, r12d
.c_row:
        cmp     r12d, [r13 + CH_ROWS]
        jae     .c_done

        lea     rdi, [r13 + CH_FIRST_ROW]
        imul    rbx, r12, TC_SIZE
        add     rdi, rbx
        mov     [rbp-64], rdi

        mov     eax, [rdi + TC_LEVEL]
        call    r5_dec
        mov     ecx, 5
        call    r5_pad

        mov     rdi, [rbp-64]
        mov     eax, [rdi + TC_TYPE]
        call    tbp_ctype_name
        mov     ecx, 20
        call    r5_pad

        ; size
        mov     rdi, [rbp-64]
        mov     rax, [rdi + TC_SIZE_BYTES]
        test    rax, rax
        jz      .c_undef
        call    tbp_dec64
        mov     ecx, 'B'
        call    r5_putc
        jmp     .c_szdone
.c_undef:
        lea     rcx, [s_undef]
        call    r5_puts
.c_szdone:
        mov     ecx, 38
        call    r5_pad

        ; ways x line
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TC_WAYS]
        call    r5_dec
        mov     ecx, 'x'
        call    r5_putc
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TC_LINE_SIZE]
        call    r5_dec
        mov     ecx, 50
        call    r5_pad

        ; shared by
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TC_MAX_LP]
        call    r5_dec
        call    r5_emit

        inc     r12d
        jmp     .c_row
.c_done:

        ; ---------------------------------------------------------------
        ; HYPERVISOR
        ; ---------------------------------------------------------------
.hv_sec:
        lea     r13, [g_topology + TG_HV]
        call    r5_blank
        lea     rcx, [s_h_hv]
        call    r5_puts
        call    r5_emit
        lea     rcx, [s_sep]
        call    r5_puts
        call    r5_emit

        lea     rcx, [s_hv_state]
        call    r5_puts
        mov     eax, [r13 + TV_STATE]
        call    tbp_hv_word
        call    r5_emit

        lea     rcx, [s_hv_present]
        call    r5_puts
        mov     eax, [r13 + TV_PRESENT_BIT]
        call    r5_dec
        call    r5_emit

        lea     rcx, [s_hv_maxleaf]
        call    r5_puts
        mov     eax, [r13 + TV_MAX_LEAF]
        call    r5_hex32
        call    r5_emit

        lea     rcx, [s_hv_vendor]
        call    r5_puts
        mov     r14d, [r13 + TV_VENDOR_B]
        call    tbp_4cc
        mov     r14d, [r13 + TV_VENDOR_C]
        call    tbp_4cc
        mov     r14d, [r13 + TV_VENDOR_D]
        call    tbp_4cc
        call    r5_emit

        call    r5_blank
        lea     rcx, [s_hv_note1]
        call    r5_puts
        call    r5_emit
        lea     rcx, [s_hv_note2]
        call    r5_puts
        call    r5_emit
        lea     rcx, [s_hv_note3]
        call    r5_puts
        call    r5_emit

.done:
        add     rsp, 88
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; tbp_dec64 : RAX = value -> decimal via r5_putc
; -----------------------------------------------------------------------------
tbp_dec64:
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

; -----------------------------------------------------------------------------
; tbp_4cc : R14D = 4 chars packed little-endian. Prints the printable ones.
; -----------------------------------------------------------------------------
tbp_4cc:
        ; R14D holds four characters little-endian. ESI counts them; ECX carries
        ; the character to r5_putc. (An earlier revision used ECX for both,
        ; which printed exactly one character per call.)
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

; -----------------------------------------------------------------------------
; vocabulary
; -----------------------------------------------------------------------------
tbp_state_word:
        cmp     eax, TCP_ST_NOT_AVAILABLE
        je      .na
        lea     rcx, [s_w_unknown]
        call    r5_puts
        ret
.na:    lea     rcx, [s_w_na]
        call    r5_puts
        ret

tbp_hv_word:
        cmp     eax, TCH_DETECTED
        je      .d
        cmp     eax, TCH_NOT_DETECTED
        je      .nd
        cmp     eax, TCH_HV_UNIDENT
        je      .hu
        lea     rcx, [s_w_unknown]
        call    r5_puts
        ret
.d:     lea     rcx, [s_w_detected]
        call    r5_puts
        ret
.nd:    lea     rcx, [s_w_notdetected]
        call    r5_puts
        ret
.hu:    lea     rcx, [s_w_hvunident]
        call    r5_puts
        ret

tbp_type_name:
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
        lea     rcx, [s_t_unknown]
        call    r5_puts
        ret
.smt:   lea     rcx, [s_t_smt]
        call    r5_puts
        ret
.core:  lea     rcx, [s_t_core]
        call    r5_puts
        ret
.mod:   lea     rcx, [s_t_module]
        call    r5_puts
        ret
.tile:  lea     rcx, [s_t_tile]
        call    r5_puts
        ret
.die:   lea     rcx, [s_t_die]
        call    r5_puts
        ret

tbp_ctype_name:
        cmp     eax, TCC_DATA
        je      .d
        cmp     eax, TCC_INSTRUCTION
        je      .i
        cmp     eax, TCC_UNIFIED
        je      .u
        lea     rcx, [s_c_unknown]
        call    r5_puts
        ret
.d:     lea     rcx, [s_c_data]
        call    r5_puts
        ret
.i:     lea     rcx, [s_c_inst]
        call    r5_puts
        ret
.u:     lea     rcx, [s_c_unified]
        call    r5_puts
        ret

section .data
s_h_topo      db  "# CPU TOPOLOGY  (P6-B)", 0
s_h_cache     db  "# CACHE HIERARCHY  (P6-B)", 0
s_h_hv        db  "# HYPERVISOR INFO  (P6-B)", 0
s_sep         db  "--------------------------------------------------------------------------", 0
s_topo_state  db  "  Topology: ", 0
s_cache_state db  "  Cache   : ", 0
s_hv_state    db  "  State         : ", 0
s_hv_present  db  "  Present bit   : CPUID.1:ECX[31] = ", 0
s_hv_maxleaf  db  "  Max HV leaf   : ", 0
s_hv_vendor   db  "  Vendor (4CC)  : ", 0
s_topo_source db  "  Source leaf   : ", 0
s_src1f       db  "CPUID leaf 0x1F (V2 extended topology)", 0
s_src0b       db  "CPUID leaf 0x0B (V1 fallback; 0x1F unavailable)", 0
s_virt_warn   db  "  !! Hypervisor present: these figures describe the GUEST as this process sees it, not the silicon.", 0
s_topo_hdr    db  "LVL  TYPE                LP-COUNT  SHIFT  X2APIC-ID", 0
s_derived_smt db  "  Derived: ", 0
s_per_core    db  " logical processors per core", 0
s_derived_pkg db  "           ", 0
s_per_pkg     db  " logical processors per package", 0
s_cache_hdr   db  "LVL  TYPE                SIZE    WAYSxLINE  SHARED-BY", 0
s_undef       db  "undefined", 0
s_w_na        db  "NOT_AVAILABLE", 0
s_w_unknown   db  "UNKNOWN", 0
s_w_detected  db  "DETECTED", 0
s_w_notdetected db  "NOT_DETECTED (no hypervisor-present signal; NOT a bare-metal claim)", 0
s_w_hvunident db  "HV_UNIDENTIFIED (present, vendor signature unusable)", 0
s_t_smt       db  "SMT", 0
s_t_core      db  "CORE", 0
s_t_module    db  "MODULE", 0
s_t_tile      db  "TILE", 0
s_t_die       db  "DIE", 0
s_t_unknown   db  "UNKNOWN-TYPE", 0
s_c_data      db  "DATA", 0
s_c_inst      db  "INSTRUCTION", 0
s_c_unified   db  "UNIFIED", 0
s_c_unknown   db  "UNKNOWN-CACHETYPE", 0
s_hv_note1    db  "  NOTE: the vendor string above is RAW IDENTIFICATION EVIDENCE only. It is not", 0
s_hv_note2    db  "        interpreted as WSL / a container / Hyper-V / a specific VM product.", 0
s_hv_note3    db  "        No hypervisor leaf beyond 0x40000000 was read (whitelist empty in P6-B).", 0
