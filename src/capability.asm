; =============================================================================
; TinyCPU - capability.asm
; -----------------------------------------------------------------------------
; P5 three-layer capability engine.
;
; It consumes the RAW CPUID/XCR0 evidence gathered by features.asm and derives,
; for each capability, three independently-reported statuses:
;
;   L1 hardware support
;   L2 OS enablement
;   L3 application usability
;
; The derivation is table-driven from cap_table.asm, so the rule that produced
; a verdict is always the written rule - not an ad-hoc branch.
;
; IMPORTANT: this module does NOT query CPUID itself for feature bits. It reads
; the raw registers that features.asm already captured into g_cpuid_regs and
; g_state, which keeps a single unsafe-instruction surface (XGETBV) in exactly
; one place, guarded in one place.
;
; DEPENDENCY SEMANTICS
;   A capability whose rule is RULE_AVX_STATE is usable only when:
;       its own hardware bit is set
;     AND OSXSAVE is set (CPUID.1:ECX[27])
;     AND XGETBV was actually executed
;     AND (XCR0 & 0x6) == 0x6
;   If the capability declares CR_DEP_ON, that dependency's L3 must also be
;   SUPPORTED. AVX2 and FMA depend on AVX.
;   BMI1/BMI2 declare OSREQ_NONE and RULE_BIT_ONLY, so XCR0 can never gate
;   them - enforced structurally, and asserted by the test suite.
; =============================================================================

bits 64
default rel

%include "shared.inc"
%define TC_OWNS_CAPINTEGRITY
%include "capability.inc"

extern g_cpuid_regs

global g_cap_rule_errors
global g_cap_unset_count
global tc_cap_build
global tc_cap_status_text
global tc_cap_name
global tc_cap_rule_desc
global tc_cap_l2_reason_desc

; from cap_table.asm
extern g_cap_rules
extern g_cap_rule_count

; rule table record layout (keep in sync with cap_table.asm)
%define CR_NAME         0
%define CR_LEAF         8
%define CR_SUBLEAF      12
%define CR_REG          16
%define CR_BIT          20
%define CR_RULE         24
; Rule table record layout (keep in sync with cap_table.asm).
; CR_OS_REQ is read here for real in P5.2: in P5 it was declared and populated by
; the table but never loaded, so the declared OS-state class had no effect on
; any verdict. It is now copied into the capability record (CAP_OS_REQ) and
; drives the L2 reason selection.
%define CR_OS_REQ       28
%define CR_DEP_ON       32
%define CR_SIZE         40

; OSREQ_* / CAP_DEP_NONE / RULE_* / L2R_* all come from capability.inc, which
; this file includes at the top. They are deliberately NOT redefined here: P5's
; private OSREQ_XSAVE = 1 collides with P5.2's OSREQ_MMX_STATE = 1 and would have
; silently mislabelled every AVX row as an MMX-state row.

section .text

; -----------------------------------------------------------------------------
; raw_reg_for : EAX = CAPREG_* -> returns ERCX = raw dword for that register.
;               Returns 0 and sets carry-set semantics via EAX=0 when unread.
; In:  EAX = CAPREG_*
; Out: EAX = raw value (0 when the register was not captured)
; Clobbers: nothing else
; -----------------------------------------------------------------------------
raw_reg_for:
        cmp     eax, CAPREG_EAX
        je      .eax
        cmp     eax, CAPREG_EBX
        je      .ebx
        cmp     eax, CAPREG_ECX
        je      .ecx
        cmp     eax, CAPREG_EDX
        je      .edx
        xor     eax, eax
        ret
.eax:   mov     eax, [g_cpuid_regs + CR_EAX]
        ret
.ebx:   mov     eax, [g_cpuid_regs + CR_EBX]
        ret
.ecx:   mov     eax, [g_cpuid_regs + CR_ECX]
        ret
.edx:   mov     eax, [g_cpuid_regs + CR_EDX]
        ret

; -----------------------------------------------------------------------------
; tc_cap_build
;   Derive all three layers for every capability from recorded evidence.
;
;   The caller must already have run:
;       tc_cpu_query_max_leaves     (fills TC_MAX_BASIC / TC_MAX_EXT)
;       tc_features_detect          (fills the raw leaf-1 / leaf-7 evidence,
;                                    AVX/XCR0 block, and the legacy slots)
;
;   g_cpuid_regs must hold the LARGEST leaf-1 (or leaf-7) values the detection
;   pass read. features.asm leaves leaf 7:0 there when leaf 7 exists and leaf 1
;   otherwise, so the engine re-reads the source registers for each row from
;   g_cpuid_regs only when that row's leaf matches the captured one; otherwise
;   it falls back to the value recorded in the capability itself.
;
; Signature: void tc_cap_build(void)
; -----------------------------------------------------------------------------
tc_cap_build:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 104

        ; ---- snapshot of the leaf-1 and leaf-7 source registers ----------
        ; features.asm stores leaf 7:0 in g_cpuid_regs when leaf 7 exists,
        ; otherwise leaf 1. We need BOTH, so the legacy slots are authoritative
        ; for leaf 1 and g_cpuid_regs for leaf 7 when TC_F_LEAF7_OK is set.
        mov     dword [rbp-64], 0        ; leaf1 EDX snapshot
        mov     dword [rbp-68], 0       ; leaf1 ECX snapshot
        mov     dword [rbp-72], 0       ; leaf7 EBX snapshot
        mov     dword [rbp-76], 0       ; leaf7 available flag

        ; Re-query leaf 1 explicitly: it is safe because we only do so when the
        ; declared maximum basic leaf allows it.
        mov     eax, [g_state + TC_MAX_BASIC]
        cmp     eax, 1
        jb      .no_leaf1
        mov     ecx, 1
        xor     edx, edx
        lea     r8, [rbp-120]            ; scratch regs  (16 bytes)
        call    tc_cpuid_req
        mov     eax, [rbp-120 + 8]      ; ECX
        mov     [rbp-68], eax
        mov     eax, [rbp-120 + 12]     ; EDX
        mov     [rbp-64], eax

        ; Re-query leaf 7 subleaf 0 only when declared available.
        mov     eax, [g_state + TC_MAX_BASIC]
        cmp     eax, 7
        jb      .no_leaf7
        mov     ecx, 7
        xor     edx, edx
        lea     r8, [rbp-120]
        call    tc_cpuid_req
        mov     eax, [rbp-120 + 4]      ; EBX
        mov     [rbp-72], eax
        mov     dword [rbp-76], 1
        jmp     .have_leaves

.no_leaf1:
.no_leaf7:
.have_leaves:

        ; ---- iterate the rule table --------------------------------------
        xor     r12d, r12d              ; index
        lea     r13, [g_cap_rules]      ; current rule record
        lea     r14, [g_state + TC_CAPS] ; current capability record

.rule_loop:
        cmp     r12d, CAP_COUNT
        jae     .rules_done

        ; --- copy the static rule fields into the capability record -------
        mov     eax, [r13 + CR_LEAF]
        mov     [r14 + CAP_LEAF], eax
        mov     eax, [r13 + CR_SUBLEAF]
        mov     [r14 + CAP_SUBLEAF], eax
        mov     eax, [r13 + CR_REG]
        mov     [r14 + CAP_REG], eax
        mov     eax, [r13 + CR_BIT]
        mov     [r14 + CAP_BIT], eax
        mov     dword [r14 + CAP_ID], r12d
        mov     dword [r14 + CAP_RAW], 0
        mov     dword [r14 + CAP_XCR0], 0
        mov     dword [r14 + CAP_FLAGS], 0

        ; --- P5.2: CR_OS_REQ is now actually consumed ---------------------
        ; In P5 the table declared an OS-state requirement per row but the
        ; derivation never loaded it, so the declaration had no effect on any
        ; verdict. Copy it into the capability record so the requirement the
        ; specification imposes is preserved as evidence, separately from the
        ; L2 status (what we could observe) and from the reason (why).
        mov     eax, [r13 + CR_OS_REQ]
        mov     [r14 + CAP_OS_REQ], eax
        or      dword [r14 + CAP_FLAGS], CAPF_OS_REQ_RECORDED
        mov     dword [r14 + CAP_L2_REASON], L2R_UNSET

        ; --- pick the raw register value for this capability's leaf ------
        ; Leaf 1 rows use the leaf-1 snapshot; leaf 7 rows use the leaf-7 one.
        mov     eax, [r13 + CR_LEAF]
        cmp     eax, LEAF_1
        je      .use_leaf1
        cmp     eax, LEAF_7
        je      .use_leaf7
        jmp     .no_source

.use_leaf1:
        ; leaf 1 reachable?
        mov     eax, [g_state + TC_MAX_BASIC]
        cmp     eax, 1
        jb      .no_source
        or      dword [r14 + CAP_FLAGS], CAPF_LEAF_PRESENT
        mov     eax, [r13 + CR_REG]
        cmp     eax, CAPREG_ECX
        je      .l1_ecx
        cmp     eax, CAPREG_EDX
        je      .l1_edx
        jmp     .no_source
.l1_ecx:
        mov     eax, [rbp-68]
        jmp     .have_raw
.l1_edx:
        mov     eax, [rbp-64]
        jmp     .have_raw

.use_leaf7:
        cmp     dword [rbp-76], 0
        je      .no_source
        or      dword [r14 + CAP_FLAGS], (CAPF_LEAF_PRESENT | CAPF_LEAF7_SUBLEAF)
        mov     eax, [r13 + CR_REG]
        cmp     eax, CAPREG_EBX
        jne     .no_source
        mov     eax, [rbp-72]
        jmp     .have_raw

.no_source:
        ; The source leaf does not exist on this CPU. Record NOT_AVAILABLE for
        ; all three layers and explain via the flags (no CAPF_LEAF_PRESENT).
        ; P5.2: the reason is LEAF_ABSENT. This is a genuine "the CPU declares
        ; no such leaf" case, so it must not also be used as a catch-all default
        ; elsewhere - that is exactly what hid the P5 SSE/MMX defect.
        mov     dword [r14 + CAP_L1], ST_NOT_AVAILABLE
        mov     dword [r14 + CAP_L2], ST_NOT_AVAILABLE
        mov     dword [r14 + CAP_L3], ST_NOT_AVAILABLE
        mov     dword [r14 + CAP_L2_REASON], L2R_LEAF_ABSENT
        jmp     .next_rule

.have_raw:
        mov     [r14 + CAP_RAW], eax
        or      dword [r14 + CAP_FLAGS], CAPF_BIT_TESTED

        ; --- L1: hardware support = the raw bit --------------------------
        mov     ecx, [r13 + CR_BIT]
        mov     ebx, eax
        shr     ebx, cl
        and     ebx, 1
        mov     eax, ST_NOT_SUPPORTED
        test    ebx, ebx
        jz      .l1_set
        mov     eax, ST_SUPPORTED
.l1_set:
        mov     [r14 + CAP_L1], eax

        ; =================================================================
        ; L2 / L3 dispatch - P5.2 FOUR-RULE MODEL
        ;
        ; The AVX branch is checked FIRST and is byte-for-byte the P5 logic.
        ; The new MMX/XMM branches are additive and cannot be reached by an
        ; AVX row, so the XGETBV safety chain is structurally untouched.
        ;
        ; CR0.MP and CR4.OSXMMEXCPT are deliberately absent: neither is an
        ; instruction-execution gate (MP governs WAIT/FWAIT vs TS; OSXMMEXCPT
        ; selects #XM vs #UD for unmasked SIMD faults), so neither may
        ; influence L2 or L3.
        ; =================================================================
        ; -----------------------------------------------------------------
        ; P6-A: EXPLICIT dispatch. Every known rule is compared for equality.
        ;
        ; P5.2 ended this chain with a bare `jmp .rule_bit_only`, so ANY
        ; unrecognised rule id silently became "no OS gate" - the most
        ; permissive verdict in the model. A typo in a future rule id, or a new
        ; capability added without updating this dispatch, would have produced a
        ; confident WRONG verdict instead of a failure. That is now impossible:
        ; an unknown rule is rejected and left visibly un-derived.
        ; -----------------------------------------------------------------
        mov     eax, [r13 + CR_RULE]
        cmp     eax, RULE_AVX_STATE
        je      .rule_avx                 ; <- unchanged P5 path, must stay first
        cmp     eax, RULE_MMX_OSSTATE
        je      .rule_mmx
        cmp     eax, RULE_XMM_OSSTATE
        je      .rule_xmm
        cmp     eax, RULE_BIT_ONLY
        je      .rule_bit_only
        jmp     .rule_unknown             ; <- no fall-through any more

        ; -----------------------------------------------------------------
        ; Unknown rule id: refuse to derive. Record NOT_AVAILABLE on L2/L3,
        ; raise the diagnostic flag, and deliberately LEAVE L2_REASON at
        ; L2R_UNSET so the integrity sweep (and every test) fails loudly rather
        ; than this capability masquerading as a clean result.
        ; -----------------------------------------------------------------
.rule_unknown:
        mov     dword [r14 + CAP_L2], ST_NOT_AVAILABLE
        mov     dword [r14 + CAP_L3], ST_NOT_AVAILABLE
        or      dword [r14 + CAP_FLAGS], CAPF_RULE_UNKNOWN
        mov     dword [g_cap_rule_errors], 1
        jmp     .next_rule

        ; -----------------------------------------------------------------
        ; RULE_BIT_ONLY - genuinely no OS arbitration (POPCNT, BMI1, BMI2).
        ; L3 = L1, reason NO_OS_GATE.
        ; -----------------------------------------------------------------
.rule_bit_only:
        mov     dword [r14 + CAP_L2], ST_NOT_AVAILABLE
        or      dword [r14 + CAP_FLAGS], CAPF_NO_OS_GATE
        mov     dword [r14 + CAP_L2_REASON], L2R_NO_OS_GATE
        mov     eax, [r14 + CAP_L1]
        mov     [r14 + CAP_L3], eax
        jmp     .next_rule

        ; -----------------------------------------------------------------
        ; RULE_MMX_OSSTATE - MMX.
        ;
        ; Gated by CR0.EM (1 -> #UD) and CR0.TS (1 -> #NM). NOT gated by
        ; CR4.OSFXSR: the SDM qualifies the OSFXSR exception clause
        ; "(XMM register operations only)" and MMX touches MM/x87 state.
        ;
        ; Those are privileged control registers, so ring 3 cannot read them:
        ; L2 = NOT_AVAILABLE. The reason is TRANSIENT_OS_MANAGED because the
        ; EM/TS consequences are normal OS state - TS is set on task switch and
        ; cleared by the #NM handler via CLTS, after which the instruction
        ; re-executes. It is never a statement that MMX is unsupported.
        ;
        ; L3 is UNCHANGED from P5 (L3 = L1). P5.2 corrects the recorded reason
        ; and the rule identity, not the usability derivation.
        ; -----------------------------------------------------------------
.rule_mmx:
        mov     dword [r14 + CAP_L2], ST_NOT_AVAILABLE
        ; record the spec requirement: EM/TS class, no OSFXSR
        mov     dword [r14 + CAP_OS_REQ], OSREQ_MMX_STATE
        or      dword [r14 + CAP_FLAGS], CAPF_MMX_EMTS_GATE
        mov     dword [r14 + CAP_L2_REASON], L2R_TRANSIENT_OS_MANAGED
        mov     eax, [r14 + CAP_L1]
        mov     [r14 + CAP_L3], eax
        jmp     .next_rule

        ; -----------------------------------------------------------------
        ; RULE_XMM_OSSTATE - SSE, SSE2, SSE3, SSSE3, SSE4.1, SSE4.2, AES-NI.
        ;
        ; Gated by CR0.EM (1 -> #UD), by CR4.OSFXSR = 0 (#UD) and by CR0.TS
        ; (1 -> #NM). AES-NI is here because it operates on XMM registers -
        ; that, not the instruction-set name, is what both vendors gate on.
        ;
        ; Unobservable from ring 3, so L2 = NOT_AVAILABLE with reason
        ; UNOBSERVABLE_PRIV (a hard gate exists; we simply cannot read CR4).
        ; L3 is UNCHANGED from P5 (L3 = L1).
        ; -----------------------------------------------------------------
.rule_xmm:
        mov     dword [r14 + CAP_L2], ST_NOT_AVAILABLE
        mov     dword [r14 + CAP_OS_REQ], OSREQ_XMM_STATE
        or      dword [r14 + CAP_FLAGS], CAPF_XMM_OSFXSR_GATE
        mov     dword [r14 + CAP_L2_REASON], L2R_UNOBSERVABLE_PRIV
        mov     eax, [r14 + CAP_L1]
        mov     [r14 + CAP_L3], eax
        jmp     .next_rule

.rule_avx:
        ; The AVX-state rule needs the recorded OS/XCR0 evidence.
        ; OSXSAVE bit, raw, from CPUID.1:ECX[27]:
        mov     eax, [rbp-68]
        shr     eax, 27
        and     eax, 1

        ; L2 asks: has the OS enabled the required architectural state?
        cmp     dword [g_state + TC_XCR0_EXEC], 0
        je      .l2_unknown
        or      dword [r14 + CAP_FLAGS], (CAPF_OSXSAVE_GATE | CAPF_XCR0_GATE | CAPF_XGETBV_RUN)

        ; Capture the observed XCR0 low half for traceability.
        mov     rax, [g_state + TC_XCR0]
        mov     [r14 + CAP_XCR0], eax

        ; AVX_OS_ENABLED = (XCR0 & 0x6) == 0x6
        mov     eax, [r14 + CAP_XCR0]
        and     eax, XCR0_AVX_MASK
        cmp     eax, XCR0_AVX_MASK
        je      .l2_on
        mov     dword [r14 + CAP_L2], ST_NOT_SUPPORTED
        ; P5.2 reason only: XCR0 WAS read (XGETBV ran), it just does not have
        ; both bits set. The status and derivation above are unchanged.
        mov     dword [r14 + CAP_L2_REASON], L2R_MEASURED
        jmp     .avx_l3
.l2_on:
        mov     dword [r14 + CAP_L2], ST_SUPPORTED
        ; P5.2 reason only: this is the ONE case in the whole model where the OS
        ; gate was genuinely MEASURED - XCR0 was read by the guarded XGETBV.
        mov     dword [r14 + CAP_L2_REASON], L2R_MEASURED
        jmp     .avx_l3

.l2_unknown:
        ; XGETBV was not executed because OSXSAVE was clear. The OS state is
        ; therefore genuinely unknown to us - report NOT_AVAILABLE rather than
        ; inventing a value. XGETBV MUST NOT be executed here.
        or      dword [r14 + CAP_FLAGS], CAPF_OSXSAVE_GATE
        mov     dword [r14 + CAP_L2], ST_NOT_AVAILABLE
        ; P5.2 reason only: we did NOT measure anything here. Saying MEASURED
        ; would be fabricating a measurement, which is exactly what the audit
        ; prohibits, so the honest reason is that the gate was unobservable.
        mov     dword [r14 + CAP_L2_REASON], L2R_UNOBSERVABLE_PRIV

.avx_l3:
        ; L3 = L1 && OSXSAVE && XGETBV ran && L2 == SUPPORTED
        mov     eax, ST_NOT_SUPPORTED
        cmp     dword [r14 + CAP_L1], ST_SUPPORTED
        jne     .l3_set
        ; OSXSAVE must be set (raw bit)
        mov     ecx, [rbp-68]
        shr     ecx, 27
        and     ecx, 1
        test    ecx, ecx
        jz      .l3_set
        cmp     dword [g_state + TC_XCR0_EXEC], 0
        je      .l3_set
        cmp     dword [r14 + CAP_L2], ST_SUPPORTED
        jne     .l3_set
        mov     eax, ST_SUPPORTED
.l3_set:
        mov     [r14 + CAP_L3], eax
        or      dword [r14 + CAP_FLAGS], CAPF_AVX_STATE_GATE

.next_rule:
        add     r13, CR_SIZE
        add     r14, CAP_SIZE
        inc     r12d
        jmp     .rule_loop

.rules_done:
        ; ---- second pass: apply declared dependencies --------------------
        ; AVX2 and FMA declare CR_DEP_ON = CAP_AVX. They cannot be usable
        ; unless AVX itself is usable. Done as a separate pass so the rule
        ; order in the table never matters.
        xor     r12d, r12d
        lea     r13, [g_cap_rules]
        lea     r14, [g_state + TC_CAPS]
.dep_loop:
        cmp     r12d, CAP_COUNT
        jae     .done
        mov     eax, [r13 + CR_DEP_ON]
        cmp     eax, CAP_DEP_NONE
        je      .dep_next
        cmp     eax, CAP_COUNT
        jae     .dep_next
        ; dependency record address = TC_CAPS + dep*CAP_SIZE
        imul    rcx, rax, CAP_SIZE
        lea     rdx, [g_state + TC_CAPS]
        add     rdx, rcx
        cmp     dword [rdx + CAP_L3], ST_SUPPORTED
        je      .dep_next
        ; Dependency not usable => this capability cannot be usable.
        cmp     dword [r14 + CAP_L3], ST_SUPPORTED
        jne     .dep_next
        mov     dword [r14 + CAP_L3], ST_NOT_SUPPORTED
.dep_next:
        add     r13, CR_SIZE
        add     r14, CAP_SIZE
        inc     r12d
        jmp     .dep_loop

.done:
        ; ---- P6-A integrity sweep ------------------------------------------
        ; Count any capability whose L2_REASON was never assigned. A healthy
        ; build leaves this at zero; a missing rule branch leaves it non-zero and
        ; the tests fail. This is the guard that P5.2 lacked.
        xor     r12d, r12d
        xor     ebx, ebx
        lea     r13, [g_state + TC_CAPS]
.unset_loop:
        cmp     r12d, CAP_COUNT
        jae     .unset_done
        cmp     dword [r13 + CAP_L2_REASON], L2R_UNSET
        jne     .unset_next
        inc     ebx
.unset_next:
        add     r13, CAP_SIZE
        inc     r12d
        jmp     .unset_loop
.unset_done:
        mov     [g_cap_unset_count], ebx

        add     rsp, 104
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
; tc_cpuid_req : ECX = leaf, EDX = subleaf, R8 = out struct (tc_cpuid_regs)
;   Thin, always-safe wrapper. Callers are responsible for checking the leaf is
;   within the declared maximum; this exists only so capability.asm does not
;   depend on the platform wrapper.
; -----------------------------------------------------------------------------
tc_cpuid_req:
        jmp     tc_cpuid

extern tc_cpuid

; -----------------------------------------------------------------------------
; tc_cap_status_text : EAX = ST_* -> RCX = NUL-terminated ASCII text
;   The ONLY permitted status strings, matching the project status system.
; -----------------------------------------------------------------------------
tc_cap_status_text:
        cmp     eax, ST_SUPPORTED
        je      .sup
        cmp     eax, ST_NOT_SUPPORTED
        je      .nsp
        cmp     eax, ST_NOT_AVAILABLE
        je      .nav
        jmp     .nck
.sup:   lea     rcx, [s_status_supported]
        ret
.nsp:   lea     rcx, [s_status_not_supported]
        ret
.nav:   lea     rcx, [s_status_not_available]
        ret
.nck:   lea     rcx, [s_status_not_checked]
        ret

; -----------------------------------------------------------------------------
; tc_cap_name : EAX = CAP_* -> RCX = name pointer
; -----------------------------------------------------------------------------
tc_cap_name:
        cmp     eax, CAP_COUNT
        jae     .bad
        mov     eax, eax                ; zero-extend: callers set only EAX, so the
                                        ; upper half of RAX may hold stale bits
        imul    rcx, rax, CR_SIZE
        lea     rdx, [g_cap_rules]
        add     rdx, rcx
        mov     rcx, [rdx + CR_NAME]
        ret
.bad:
        lea     rcx, [s_status_not_available]
        ret

; -----------------------------------------------------------------------------
; tc_cap_rule_desc : EAX = RULE_* -> RCX = description text
; -----------------------------------------------------------------------------
tc_cap_rule_desc:
        cmp     eax, RULE_BIT_ONLY
        je      .bit_only
        cmp     eax, RULE_AVX_STATE
        je      .avx
        cmp     eax, RULE_MMX_OSSTATE
        je      .mmx
        cmp     eax, RULE_XMM_OSSTATE
        je      .xmm
        lea     rcx, [s_rule_unknown]
        ret
.bit_only:
        lea     rcx, [s_rule_bit_only]
        ret
.avx:
        lea     rcx, [s_rule_avx]
        ret
.mmx:
        lea     rcx, [s_rule_mmx]
        ret
.xmm:
        lea     rcx, [s_rule_xmm]
        ret

; -----------------------------------------------------------------------------
; tc_cap_l2_reason_desc : EAX = L2R_* -> RCX = short reason text
;   Printed beside the L2 column so the three structurally different situations
;   that all render as NOT_AVAILABLE stay distinguishable to the reader.
; -----------------------------------------------------------------------------
tc_cap_l2_reason_desc:
        cmp     eax, L2R_NO_OS_GATE
        je      .r_no_gate
        cmp     eax, L2R_UNOBSERVABLE_PRIV
        je      .r_unobs
        cmp     eax, L2R_LEAF_ABSENT
        je      .r_absent
        cmp     eax, L2R_TRANSIENT_OS_MANAGED
        je      .r_transient
        cmp     eax, L2R_MEASURED
        je      .r_measured
        cmp     eax, L2R_NOT_CHECKED
        je      .r_notchecked
        lea     rcx, [s_l2r_unset]
        ret
.r_no_gate:
        lea     rcx, [s_l2r_no_gate]
        ret
.r_unobs:
        lea     rcx, [s_l2r_unobs]
        ret
.r_absent:
        lea     rcx, [s_l2r_absent]
        ret
.r_transient:
        lea     rcx, [s_l2r_transient]
        ret
.r_measured:
        lea     rcx, [s_l2r_measured]
        ret
.r_notchecked:
        lea     rcx, [s_l2r_notchecked]
        ret

section .data
s_status_supported:      db  "SUPPORTED", 0
s_status_not_supported:  db  "NOT_SUPPORTED", 0
s_status_not_available:  db  "NOT_AVAILABLE", 0
s_status_not_checked:    db  "NOT_CHECKED", 0
s_rule_bit_only:         db  "R1 GPR-only: L3 = L1", 0
s_rule_avx:              db  "R2 AVX-state: L3 = L1 && OSXSAVE && (XCR0 & 0x6)==0x6", 0
s_rule_mmx:              db  "R3 MMX-state: L3 = L1 (CR0.EM/CR0.TS, no OSFXSR)", 0
s_rule_xmm:              db  "R4 XMM-state: L3 = L1 (CR0.EM + CR4.OSFXSR)", 0
s_rule_unknown:          db  "R? unknown rule", 0

s_l2r_unset:             db  "UNSET", 0
s_l2r_no_gate:           db  "NO_OS_GATE", 0
s_l2r_unobs:             db  "UNOBSERVABLE_PRIVILEGED", 0
s_l2r_absent:            db  "LEAF_ABSENT", 0
s_l2r_transient:         db  "TRANSIENT_OS_MANAGED", 0
s_l2r_measured:          db  "MEASURED", 0
s_l2r_notchecked:        db  "NOT_CHECKED", 0

section .bss
alignb 8
g_cap_rule_errors:  resd 1
g_cap_unset_count:  resd 1
