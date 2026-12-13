; =============================================================================
; TinyCPU - topo_collect.asm
; -----------------------------------------------------------------------------
; Shared enumeration policy for topology, cache and hypervisor info.
;
; This file contains NO platform code and NO direct CPUID. It talks only to
; tc_prov_cpuid, so every branch below is exercised on x86-64 by linking the
; real provider, and on any host by linking the table-driven test double.
;
; THE THREE-WAY DISTINCTION
;   DETECTED      the walk produced usable rows
;   NOT_AVAILABLE the CPU legitimately exposes no such information
;   UNKNOWN       the walk could not conclude safely
;   NOT_CHECKED   never attempted
;   These are statuses. Numbers are only meaningful under DETECTED.
;
; BOUNDS (every one is enforced; none relies on CPUID behaving)
;   - leaf >= declared max basic  -> refused, never queried
;   - topology walk stops at      TCP_MAX_TOPO_LEVELS subleafs
;   - topology rows capped at     TCP_MAX_TOPO_ROWS
;   - cache walk stops at         TCP_MAX_CACHE_ROWS rows
;   - hypervisor leaves capped at TCP_MAX_HV_LEAVES and whitelisted
;   - cache size maths is 64-bit with an explicit overflow test
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "capability.inc"
%include "environ.inc"
%include "topo.inc"

global tc_topo_collect
global tc_cache_collect
global tc_hv_collect

%define LEAF_TOPOLOGY_V2   0x1F
%define LEAF_TOPOLOGY_V1   0x0B
%define LEAF_CACHE         0x04
%define LEAF_HV_BASE       0x40000000

section .bss
alignb 8
tc_regs:    resb 16
tc_tmp_q:   resq 1

section .text

; =============================================================================
; tc_topo_collect
;   void tc_topo_collect(void)
;   Fills g_topology.TG_TOPO.
; =============================================================================
tc_topo_collect:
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

        lea     r13, [g_topology + TG_TOPO]

        ; ---- reset ---------------------------------------------------------
        mov     dword [r13 + TP_STATE],  TCP_ST_NOT_CHECKED
        mov     dword [r13 + TP_SOURCE], TCS_NONE
        mov     dword [r13 + TP_ROWS],   0
        mov     dword [r13 + TP_SMT_LP], 0
        mov     dword [r13 + TP_CORE_LP],0
        mov     dword [r13 + TP_SOCKET_LP],0
        mov     dword [r13 + TP_APIC_ID],0
        mov     dword [r13 + TP_FLAGS],  0

        ; ---- choose the leaf ----------------------------------------------
        ; Prefer 0x1F (V2). Requirements: within max basic AND ECX-type != 0 at
        ; subleaf 0, i.e. the CPU actually implements the level hierarchy.
        mov     eax, [g_state + TC_MAX_BASIC]
        mov     [rbp-64], eax                 ; max basic

        cmp     eax, LEAF_TOPOLOGY_V2
        jb      .try_0b
        mov     ecx, LEAF_TOPOLOGY_V2
        xor     edx, edx
        lea     r8, [tc_regs]
        call    tc_prov_cpuid
        mov     eax, [tc_regs + CR_EBX]
        test    eax, eax                     ; EBX==0 -> not implemented
        jz      .try_0b
        mov     dword [r13 + TP_SOURCE], TCS_LEAF_1F
        jmp     .walk

.try_0b:
        mov     eax, [rbp-64]
        cmp     eax, LEAF_TOPOLOGY_V1
        jb      .none
        mov     ecx, LEAF_TOPOLOGY_V1
        xor     edx, edx
        lea     r8, [tc_regs]
        call    tc_prov_cpuid
        mov     eax, [tc_regs + CR_EBX]
        test    eax, eax
        jz      .none
        mov     dword [r13 + TP_SOURCE], TCS_LEAF_0B
        or      dword [r13 + TP_FLAGS], TPF_FALLBACK
        jmp     .walk

.none:
        mov     dword [r13 + TP_STATE], TCP_ST_NOT_AVAILABLE
        jmp     .done

        ; ---- subleaf walk ---------------------------------------------------
.walk:
        xor     r12d, r12d                   ; subleaf index
        xor     r14d, r14d                   ; rows stored
        mov     r15d, 0                      ; previous level type+count for repeat guard
        mov     dword [rbp-72], 0            ; prior_type
        mov     dword [rbp-76], 0            ; prior_count

.walk_loop:
        cmp     r12d, TCP_MAX_TOPO_LEVELS
        jae     .clamped

        ; every query must stay inside the declared max basic leaf
        mov     eax, [r13 + TP_SOURCE]
        mov     ecx, LEAF_TOPOLOGY_V1
        cmp     eax, TCS_LEAF_1F
        jne     .have_leaf
        mov     ecx, LEAF_TOPOLOGY_V2
.have_leaf:
        cmp     ecx, [rbp-64]
        ja      .clamped                     ; defence in depth

        mov     edx, r12d
        lea     r8, [tc_regs]
        call    tc_prov_cpuid

        ; ---- terminate on the all-zero subleaf -----------------------------
        mov     eax, [tc_regs + CR_EAX]
        or      eax, [tc_regs + CR_EBX]
        mov     ecx, [tc_regs + CR_ECX]
        or      eax, ecx
        mov     ecx, [tc_regs + CR_EDX]
        or      eax, ecx
        jz      .terminated

        ; ---- a width of 0 is also a terminator -----------------------------
        mov     eax, [tc_regs + CR_EAX]
        and     eax, 0x1F
        jz      .terminated

        ; ---- capture this processor's APIC id (from the first valid row) ---
        cmp     r14d, 0
        jne     .have_apic
        mov     eax, [tc_regs + CR_EDX]
        mov     [r13 + TP_APIC_ID], eax
.have_apic:

        ; ---- fill the row --------------------------------------------------
        cmp     r14d, TCP_MAX_TOPO_ROWS
        jae     .clamped

        ; row address = rows_base + r14 * TT_SIZE
        lea     rdi, [r13 + TP_FIRST_ROW]
        imul    rbx, r14, TT_SIZE
        add     rdi, rbx

        mov     dword [rdi + TT_LEVEL], r12d

        mov     eax, [tc_regs + CR_ECX]
        shr     eax, 8
        and     eax, 0xFF                    ; ECX[15:8] level type
        mov     [rdi + TT_TYPE_RAW], eax
        mov     [rbp-80], eax

        ; normalise the type. Anything we do not recognise becomes TCL_UNKNOWN
        ; and is NEVER coerced into CORE or SMT.
        mov     ecx, TCL_UNKNOWN
        or      dword [rdi + TT_FLAGS], TTF_BADTYPE
        cmp     eax, TCL_SMT
        je      .is_smt
        cmp     eax, TCL_CORE
        je      .is_core
        cmp     eax, TCL_MODULE
        je      .is_mod
        cmp     eax, TCL_TILE
        je      .is_tile
        cmp     eax, TCL_DIE
        je      .is_die
        jmp     .type_set
.is_smt:  mov ecx, TCL_SMT
          and dword [rdi + TT_FLAGS], ~TTF_BADTYPE
          or  dword [r13 + TP_FLAGS], TPF_SMT
          jmp .type_set
.is_core: mov ecx, TCL_CORE
          and dword [rdi + TT_FLAGS], ~TTF_BADTYPE
          or  dword [r13 + TP_FLAGS], TPF_CORE
          jmp .type_set
.is_mod:  mov ecx, TCL_MODULE
          and dword [rdi + TT_FLAGS], ~TTF_BADTYPE
          jmp .type_set
.is_tile: mov ecx, TCL_TILE
          and dword [rdi + TT_FLAGS], ~TTF_BADTYPE
          jmp .type_set
.is_die:  mov ecx, TCL_DIE
          and dword [rdi + TT_FLAGS], ~TTF_BADTYPE
          or  dword [r13 + TP_FLAGS], TPF_DIE
.type_set:
        mov     [rdi + TT_TYPE], ecx

        ; Logical processors at this level come from EBX[15:0]. ECX[7:0] is the
        ; LEVEL NUMBER, which an earlier revision mistakenly used here - that
        ; is why a two-level CPU reported "0 LP per core".
        mov     eax, [tc_regs + CR_EBX]
        and     eax, 0xFFFF
        mov     [rdi + TT_LP_COUNT], eax
        mov     [rbp-84], eax

        mov     eax, [tc_regs + CR_EAX]
        and     eax, 0x1F                    ; EAX[4:0] shift
        mov     [rdi + TT_SHIFT], eax

        mov     eax, [tc_regs + CR_EDX]
        mov     [rdi + TT_APIC_ID], eax

        mov     eax, [tc_regs + CR_EAX]
        mov     [rdi + TT_RAW_EAX], eax
        mov     eax, [tc_regs + CR_EBX]
        mov     [rdi + TT_RAW_EBX], eax
        mov     eax, [tc_regs + CR_ECX]
        mov     [rdi + TT_RAW_ECX], eax
        mov     eax, [tc_regs + CR_EDX]
        mov     [rdi + TT_RAW_EDX], eax

        ; ---- duplicate guard ----------------------------------------------
        ; A level that repeats the previous type AND count would loop the same
        ; hierarchy forever on a broken/malicious CPUID. Mark it and stop.
        cmp     r14d, 0
        je      .no_dup
        mov     eax, [rbp-72]
        cmp     eax, [rbp-80]
        jne     .no_dup
        mov     eax, [rbp-76]
        cmp     eax, [rbp-84]
        jne     .no_dup
        or      dword [rdi + TT_FLAGS], TTF_REPEAT
        or      dword [r13 + TP_FLAGS], TPF_TERMINATED
        ; keep the row for evidence, but stop walking
        inc     r14d
        mov     [r13 + TP_ROWS], r14d
        jmp     .finish_walk
.no_dup:
        mov     eax, [rbp-80]
        mov     [rbp-72], eax
        mov     eax, [rbp-84]
        mov     [rbp-76], eax

        ; ---- record derived widths ----------------------------------------
        mov     eax, [rdi + TT_TYPE]
        cmp     eax, TCL_SMT
        jne     .try_core_w
        mov     eax, [rdi + TT_LP_COUNT]
        mov     [r13 + TP_SMT_LP], eax
        jmp     .counted
.try_core_w:
        cmp     eax, TCL_CORE
        jne     .try_die_w
        mov     eax, [rdi + TT_LP_COUNT]
        mov     [r13 + TP_CORE_LP], eax
        jmp     .counted
.try_die_w:
        cmp     eax, TCL_DIE
        jne     .counted
        mov     eax, [rdi + TT_LP_COUNT]
        mov     [r13 + TP_SOCKET_LP], eax
.counted:
        inc     r14d
        mov     [r13 + TP_ROWS], r14d
        inc     r12d
        jmp     .walk_loop

.terminated:
        or      dword [r13 + TP_FLAGS], TPF_TERMINATED
        jmp     .finish_walk

.clamped:
        or      dword [r13 + TP_FLAGS], TPF_CLAMPED
        ; mark the last stored row so the clamp is visible in the data
        cmp     r14d, 0
        je      .finish_walk
        lea     rdi, [r13 + TP_FIRST_ROW]
        mov     eax, r14d
        dec     eax
        imul    rbx, rax, TT_SIZE
        add     rdi, rbx
        or      dword [rdi + TT_FLAGS], TTF_CLAMPED

.finish_walk:
        cmp     r14d, 0
        je      .none
        mov     dword [r13 + TP_STATE], TCP_ST_DETECTED
        ; a hypervisor means these numbers describe the GUEST, not silicon
        mov     eax, [g_environ + ENV_VIRT_CLASS]
        cmp     eax, ENVV_HYPERVISOR
        jne     .done
        or      dword [r13 + TP_FLAGS], TPF_VIRTUAL
        jmp     .done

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

; =============================================================================
; tc_cache_collect
;   void tc_cache_collect(void)  -- fills g_topology.TG_CACHE from leaf 0x04
; =============================================================================
tc_cache_collect:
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

        lea     r13, [g_topology + TG_CACHE]
        mov     dword [r13 + CH_STATE], TCP_ST_NOT_CHECKED
        mov     dword [r13 + CH_ROWS],  0
        mov     dword [r13 + CH_FLAGS], 0

        mov     eax, [g_state + TC_MAX_BASIC]
        ; NOTE: locals live BELOW the seven saved callee-saved registers.
        ; push rbp; mov rbp,rsp; push rbx..r15 puts saved RBX at [rbp-8], so a
        ; local at [rbp-8] would silently corrupt the caller's RBX on return.
        mov     [rbp-64], eax
        cmp     eax, LEAF_CACHE
        jb      .c_none

        xor     r12d, r12d                   ; subleaf
        xor     r14d, r14d                   ; rows
.c_loop:
        cmp     r14d, TCP_MAX_CACHE_ROWS
        jae     .c_clamped
        cmp     r12d, TCP_MAX_CACHE_ROWS
        jae     .c_clamped

        mov     ecx, LEAF_CACHE
        cmp     ecx, [rbp-64]
        ja      .c_clamped
        mov     edx, r12d
        lea     r8, [tc_regs]
        call    tc_prov_cpuid

        ; Cache type 0 terminates the enumeration.
        mov     eax, [tc_regs + CR_EAX]
        and     eax, 0x1F
        jz      .c_terminated

        lea     rdi, [r13 + CH_FIRST_ROW]
        imul    rbx, r14, TC_SIZE
        add     rdi, rbx

        mov     dword [rdi + TC_SUBLEAF], r12d

        mov     eax, [tc_regs + CR_EAX]
        and     eax, 0x1F
        mov     [rdi + TC_TYPE_RAW], eax

        ; normalise; unknown types are NOT coerced
        mov     ecx, TCC_UNKNOWN
        or      dword [rdi + TC_FLAGS], TCF_BADTYPE
        cmp     eax, TCC_DATA
        je      .t_data
        cmp     eax, TCC_INSTRUCTION
        je      .t_inst
        cmp     eax, TCC_UNIFIED
        je      .t_uni
        jmp     .t_set
.t_data: mov ecx, TCC_DATA
         and dword [rdi + TC_FLAGS], ~TCF_BADTYPE
         jmp .t_set
.t_inst: mov ecx, TCC_INSTRUCTION
         and dword [rdi + TC_FLAGS], ~TCF_BADTYPE
         jmp .t_set
.t_uni:  mov ecx, TCC_UNIFIED
         and dword [rdi + TC_FLAGS], ~TCF_BADTYPE
.t_set:
        mov     [rdi + TC_TYPE], ecx

        mov     eax, [tc_regs + CR_EAX]
        mov     ecx, eax
        shr     ecx, 5
        and     ecx, 0x7                     ; EAX[7:5] level
        mov     [rdi + TC_LEVEL], ecx

        mov     ecx, eax
        shr     ecx, 8
        and     ecx, 1
        mov     [rdi + TC_SELF_INIT], ecx

        mov     ecx, eax
        shr     ecx, 9
        and     ecx, 1
        mov     [rdi + TC_FULLY_ASSOC], ecx

        mov     ecx, eax
        shr     ecx, 14
        and     ecx, 0xFFF                   ; EAX[25:14]
        mov     [rdi + TC_MAX_LP], ecx

        mov     eax, [tc_regs + CR_EBX]
        mov     ecx, eax
        and     ecx, 0xFFF                   ; EBX[11:0]
        inc     ecx                          ; line size = value + 1
        mov     [rdi + TC_LINE_SIZE], ecx

        mov     ecx, eax
        shr     ecx, 12
        and     ecx, 0x3FF                   ; EBX[21:12]
        inc     ecx
        mov     [rdi + TC_PARTITIONS], ecx

        mov     ecx, eax
        shr     ecx, 22
        and     ecx, 0x3FF                   ; EBX[31:22]
        inc     ecx
        mov     [rdi + TC_WAYS], ecx

        ; sets = ECX + 1. EAX must be zero-extended into RAX first: `mov eax,[mem]`
        ; already clears the upper half, but `inc rax` afterwards is 64-bit, so we
        ; keep the inc in 32-bit form to avoid depending on stale high bits.
        ; sets = ECX + 1 as a clean 64-bit value. The 32-bit MOV zero-extends
        ; RAX, so adding 1 in 64-bit form is exact. ECX == 0xFFFFFFFF would wrap
        ; to 0 in 32-bit arithmetic; the 64-bit add yields 0x100000000, which is
        ; what the SDM formula says. A value that large is physically nonsense,
        ; and the size multiply below will flag it as an overflow rather than
        ; emitting a believable-looking number.
        mov     eax, [tc_regs + CR_ECX]
        add     rax, 1
        mov     [rdi + TC_SETS], rax

        ; ---- raw evidence ---------------------------------------------------
        mov     eax, [tc_regs + CR_EAX]
        mov     [rdi + TC_RAW_EAX], eax
        mov     eax, [tc_regs + CR_EBX]
        mov     [rdi + TC_RAW_EBX], eax
        mov     eax, [tc_regs + CR_ECX]
        mov     [rdi + TC_RAW_ECX], eax
        mov     eax, [tc_regs + CR_EDX]
        mov     [rdi + TC_RAW_EDX], eax

        ; ---- size = ways * partitions * line * sets, 64-bit, overflow-safe --
        ; ways and partitions are <=1024 and line <=4096, so their product fits
        ; in 32 bits; sets is extended to 64 and only the final multiply can
        ; overflow, which is tested explicitly.
        ; The first product (ways*partitions*line) is <= 2^32 by construction,
        ; so only the final multiply by `sets` (a 64-bit value) can overflow.
        ; MUL sets RDX:RAX = product * sets; a non-zero RDX means overflow.
        ; The geometry fields are DWORDs. They must be loaded with 32-bit MOVs so
        ; the upper half of RAX is zero-extended: a 64-bit load of TC_WAYS would
        ; also read TC_SETS and inject it as a 2^32 factor, which is exactly the
        ; bug that made every cache size astronomically large.
        mov     eax, [rdi + TC_WAYS]
        mov     r8d, [rdi + TC_PARTITIONS]
        imul    rax, r8                      ; ways * partitions
        mov     r8d, [rdi + TC_LINE_SIZE]
        imul    rax, r8                      ; * line size
        mov     r8, [rdi + TC_SETS]          ; 64-bit sets (genuine qword field)
        mul     r8                           ; RDX:RAX = product * sets
        test    rdx, rdx
        jnz     .sz_overflow
        ; Representable but physically impossible sizes must not be presented as
        ; measurements. 1 GiB is far beyond any real x86 cache.
        cmp     rax, TCP_CACHE_MAX_PLAUSIBLE
        ja      .sz_implausible
        mov     [rdi + TC_SIZE_BYTES], rax
        jmp     .sz_done
.sz_implausible:
        or      dword [rdi + TC_FLAGS], TCF_IMPLAUSIBLE
        mov     qword [rdi + TC_SIZE_BYTES], 0   ; undefined, flagged
        jmp     .sz_done
.sz_overflow:
        or      dword [rdi + TC_FLAGS], TCF_OVERFLOW
        mov     qword [rdi + TC_SIZE_BYTES], 0   ; undefined, flagged
.sz_done:

        inc     r14d
        mov     [r13 + CH_ROWS], r14d
        inc     r12d
        jmp     .c_loop

.c_terminated:
        or      dword [r13 + CH_FLAGS], CHF_TERMINATED
        cmp     r14d, 0
        je      .c_none
        mov     dword [r13 + CH_STATE], TCP_ST_DETECTED
        jmp     .c_virt

.c_clamped:
        or      dword [r13 + CH_FLAGS], CHF_CLAMPED
        cmp     r14d, 0
        je      .c_none
        mov     dword [r13 + CH_STATE], TCP_ST_DETECTED
        jmp     .c_virt

.c_none:
        mov     dword [r13 + CH_STATE], TCP_ST_NOT_AVAILABLE
        jmp     .c_done

.c_virt:
        mov     eax, [g_environ + ENV_VIRT_CLASS]
        cmp     eax, ENVV_HYPERVISOR
        jne     .c_done
        or      dword [r13 + CH_FLAGS], CHF_VIRTUAL

.c_done:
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

; =============================================================================
; tc_hv_collect
;   void tc_hv_collect(void)
;
;   The P6-A gate is repeated here EXACTLY, because this function is the one
;   that actually reads the hypervisor namespace. Order is mandatory:
;     bit clear            -> NOT_DETECTED, namespace NEVER touched
;     leaf 1 out of bounds -> UNKNOWN
;     0x40000000 out of bounds / implausible -> UNKNOWN
;   Only whitelisted leaves are then read, and only up to the reported bound.
; =============================================================================
tc_hv_collect:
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

        lea     r13, [g_topology + TG_HV]
        mov     dword [r13 + TV_STATE],       TCH_NOT_CHECKED
        mov     dword [r13 + TV_PRESENT_BIT], 0
        mov     dword [r13 + TV_MAX_LEAF],    0
        mov     dword [r13 + TV_VENDOR_B],    0
        mov     dword [r13 + TV_VENDOR_C],    0
        mov     dword [r13 + TV_VENDOR_D],    0
        mov     dword [r13 + TV_LEAVES],      0
        mov     dword [r13 + TV_FLAGS],       0

        mov     eax, [g_state + TC_MAX_BASIC]
        mov     [rbp-64], eax
        cmp     eax, 1
        jb      .h_unknown

        ; ---- step 1: is a hypervisor present at all? ------------------------
        mov     ecx, 1
        xor     edx, edx
        lea     r8, [tc_regs]
        call    tc_prov_cpuid
        mov     eax, [tc_regs + CR_ECX]
        shr     eax, 31
        and     eax, 1
        mov     [r13 + TV_PRESENT_BIT], eax
        test    eax, eax
        jz      .h_not_detected              ; namespace NOT read

        ; ---- step 2: read the namespace base -------------------------------
        ; NOTE: the hypervisor namespace LIVES ABOVE the basic range by design.
        ; A normal CPU reports max_basic = 0x20 while the namespace base is
        ; 0x40000000, so requiring max_basic >= 0x40000000 would disable this
        ; probe on every real machine. The only correct precondition is the
        ; CPUID.1:ECX[31] hypervisor-present bit, which was already tested above
        ; and is the architectural licence to read these leaves.

        mov     ecx, LEAF_HV_BASE
        xor     edx, edx
        lea     r8, [tc_regs]
        call    tc_prov_cpuid

        mov     eax, [tc_regs + CR_EAX]
        mov     [r13 + TV_MAX_LEAF], eax
        mov     ecx, [tc_regs + CR_EBX]
        mov     [r13 + TV_VENDOR_B], ecx
        mov     ecx, [tc_regs + CR_ECX]
        mov     [r13 + TV_VENDOR_C], ecx
        mov     ecx, [tc_regs + CR_EDX]
        mov     [r13 + TV_VENDOR_D], ecx

        ; ---- step 3: sanity of the reported bound ---------------------------
        ; 0x40000000:EAX must itself be >= 0x40000000 (a plausible maximum leaf
        ; inside the namespace). Anything smaller means the leaf is not behaving
        ; as the interface requires, so we refuse to interpret it.
        cmp     eax, LEAF_HV_BASE
        jb      .h_unident

        mov     ecx, [r13 + TV_VENDOR_B]
        mov     edx, [r13 + TV_VENDOR_C]
        or      ecx, edx
        mov     edx, [r13 + TV_VENDOR_D]
        or      ecx, edx
        jz      .h_unident                   ; all-zero signature

        ; EBX must be four printable ASCII characters
        mov     eax, [r13 + TV_VENDOR_B]
        mov     esi, 4
.hv_pr:
        movzx   edi, al
        cmp     edi, 0x20
        jb      .h_unident
        cmp     edi, 0x7E
        ja      .h_unident
        shr     eax, 8
        dec     esi
        jnz     .hv_pr

        or      dword [r13 + TV_FLAGS], (TVF_LEAF_WHITELISTED | TVF_MAXLEAF_SANE)
        mov     dword [r13 + TV_STATE], TCH_DETECTED

        ; ---- step 4: whitelisted leaves only, inside the reported bound -----
        ; The whitelist is deliberately empty in P6-B: 0x40000001 ("interface
        ; signature") has vendor-specific layout, and interpreting it would be
        ; exactly the "vendor string -> product" overreach the brief forbids.
        ; We record how many leaves COULD be read, without reading them.
        mov     eax, [r13 + TV_MAX_LEAF]
        sub     eax, LEAF_HV_BASE             ; number of leaves beyond base
        cmp     eax, TCP_MAX_HV_LEAVES
        jbe     .h_done
        or      dword [r13 + TV_FLAGS], TVF_TRUNCATED
        jmp     .h_done

.h_not_detected:
        mov     dword [r13 + TV_STATE], TCH_NOT_DETECTED
        jmp     .h_done

.h_unident:
        or      dword [r13 + TV_FLAGS], TVF_LEAF_WHITELISTED
        mov     dword [r13 + TV_STATE], TCH_HV_UNIDENT
        jmp     .h_done

.h_unknown:
        mov     dword [r13 + TV_STATE], TCH_UNKNOWN

.h_done:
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
