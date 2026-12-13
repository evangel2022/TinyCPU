; =============================================================================
; TinyCPU - cap_table.asm
; -----------------------------------------------------------------------------
; The instruction-set dependency rule table and CPUID leaf metadata.
;
; WHAT THIS FILE IS FOR
;   P5 must justify every capability verdict from a written rule, not from a
;   name or from experience. This file is that written rule set, in machine-
;   readable form: one record per capability giving the exact CPUID source,
;   the OS-state requirement and the derivation rule that produces the final
;   usability verdict.
;
;   `tests/p5_suite.ps1` (Windows) and `tests/p5_suite.sh` (Linux) check this
;   table against the actual binary's behaviour, so the table cannot drift away
;   from the code without a test failing.
;
;   (P5.2 corrected a stale reference here: earlier revisions pointed at
;   tests/p5_cap_table.ps1 and .sh, which have never existed in this project.)
;
; NORMATIVE SOURCES (for each bit below, see reports/P5/CPUID-DECODE-SPEC.md)
;   [SDM]  Intel 64 and IA-32 Architectures Software Developer's Manual,
;          Vol.2A "CPUID" and Vol.1 Ch.13 "XSAVE".
;   [AMD]  AMD64 Architecture Programmer's Manual Vol.3, Appendix E "CPUID".
;   Bits 23/25/26 of leaf-1 EDX and bits 0/9/19/20/23/25/27/28 of leaf-1 ECX,
;   and bits 3/5/8 of leaf-7:0 EBX, are identical on Intel and AMD.
;
; -----------------------------------------------------------------------------
; RULE DEFINITIONS
; -----------------------------------------------------------------------------
;   RULE_BIT_ONLY   L3 = L1. The instruction set touches only general-purpose
;                   registers, so there is no architectural state for an OS to
;                   enable or withhold. L2 = NOT_AVAILABLE (nothing to enable).
;
;   RULE_MMX_OSSTATE  L3 = L1. MMX is gated by CR0.EM (1 -> #UD) and CR0.TS
;                   (1 -> #NM) but NOT by CR4.OSFXSR: the OSFXSR exception
;                   clause in the SDM is qualified "(XMM register operations
;                   only)", and MMX uses MM/x87 state. Those control registers
;                   are privileged, so a ring-3 process cannot observe them.
;                   L2 = NOT_AVAILABLE with reason TRANSIENT_OS_MANAGED.
;
;   RULE_XMM_OSSTATE  L3 = L1. SSE/SSE2/SSE3/SSSE3/SSE4.1/SSE4.2 and AES-NI all
;                   use XMM registers and are gated by CR0.EM (1 -> #UD), by
;                   CR4.OSFXSR = 0 (#UD) and by CR0.TS (1 -> #NM). AES-NI is in
;                   this class because it operates on XMM operands, not because
;                   of its name; it is NOT a general-purpose-register
;                   instruction. Privileged registers are unobservable from
;                   ring 3, so L2 = NOT_AVAILABLE with reason
;                   UNOBSERVABLE_PRIV.
;
;   NOTE: CR0.MP is deliberately NOT a gate for any capability. Its documented
;   function is the interaction of WAIT/FWAIT with CR0.TS; Intel's SSE setup
;   sequence sets MP=1 as an OS *initialisation* step, not as an execution
;   permit. CR4.OSXMMEXCPT likewise selects only exception delivery (#XM vs
;   #UD) for unmasked SIMD faults and is not an execution gate.
;
;   RULE_AVX_STATE  L3 = L1 && OSXSAVE && ((XCR0 & 0x6) == 0x6).
;                   A VEX/EVEX-encoded instruction that touches YMM state faults
;                   (#UD) unless the OS enabled both the SSE and AVX state
;                   components in XCR0. L2 is a real, testable OS condition.
;
;   Dependencies (a capability that cannot be legal without another one) are
;   recorded separately in the DEP record via DEP_ON, and are checked by the
;   test suite: AVX2 and FMA both require AVX usability.
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "capability.inc"

global g_cap_rule_count
global g_cap_rules

; -----------------------------------------------------------------------------
; struct cap_rule -- 40 bytes, one per capability, index == CAP_*
;
;   +0  dword  name ptr (offset into cap_names, filled at link time via dq)
;   Because the shared code is position-independent-agnostic but linked flat,
;   names are stored as dq pointers resolved by the linker.
; -----------------------------------------------------------------------------
%define CR_NAME         0   ; dq  -> NUL-terminated name
%define CR_LEAF         8   ; dword  CPUID leaf
%define CR_SUBLEAF      12  ; dword  CPUID subleaf
%define CR_REG          16  ; dword  CAPREG_*
%define CR_BIT          20  ; dword  bit index
%define CR_RULE         24  ; dword  RULE_*
%define CR_OS_REQ       28  ; dword  OSREQ_*
%define CR_DEP_ON       32  ; dword  CAP_* this depends on, or 0xFFFFFFFF
%define CR_SIZE         40

; OS-state requirement classes are defined in capability.inc (OSREQ_*) and are
; shared with the derivation engine. They are NOT redefined here - doing so in
; P5 hid a real bug: this file's private OSREQ_XSAVE was 1, which under P5.2's
; expanded enum is OSREQ_MMX_STATE, so a redefinition would have silently
; relabelled every AVX row as an MMX-state row.

section .data

; -----------------------------------------------------------------------------
; Capability names - exactly the strings the report and TUI print.
; -----------------------------------------------------------------------------
cap_name_mmx:    db  "MMX", 0
cap_name_sse:    db  "SSE", 0
cap_name_sse2:   db  "SSE2", 0
cap_name_sse3:   db  "SSE3", 0
cap_name_ssse3:  db  "SSSE3", 0
cap_name_sse41:  db  "SSE4.1", 0
cap_name_sse42:  db  "SSE4.2", 0
cap_name_aesni:  db  "AES-NI", 0
cap_name_popcnt: db  "POPCNT", 0
cap_name_avx:    db  "AVX", 0
cap_name_avx2:   db  "AVX2", 0
cap_name_fma:    db  "FMA", 0
cap_name_bmi1:   db  "BMI1", 0
cap_name_bmi2:   db  "BMI2", 0

; -----------------------------------------------------------------------------
; The rule table. Index order MUST match CAP_* definitions.
;
;   CR_NAME    CR_LEAF     CR_SUBLEAF  CR_REG       CR_BIT  CR_RULE          CR_OS_REQ      CR_DEP_ON
; -----------------------------------------------------------------------------
align 8
g_cap_rules:
    ;  0 MMX      CPUID.00000001:EDX bit 23
    dq  cap_name_mmx
    dd  LEAF_1, 0, CAPREG_EDX, 23, RULE_MMX_OSSTATE, OSREQ_MMX_STATE, CAP_DEP_NONE
    dd  0                                   ; pad to 40

    ;  1 SSE      CPUID.00000001:EDX bit 25
    dq  cap_name_sse
    dd  LEAF_1, 0, CAPREG_EDX, 25, RULE_XMM_OSSTATE, OSREQ_XMM_STATE, CAP_DEP_NONE
    dd  0

    ;  2 SSE2     CPUID.00000001:EDX bit 26
    dq  cap_name_sse2
    dd  LEAF_1, 0, CAPREG_EDX, 26, RULE_XMM_OSSTATE, OSREQ_XMM_STATE, CAP_DEP_NONE
    dd  0

    ;  3 SSE3     CPUID.00000001:ECX bit 0
    dq  cap_name_sse3
    dd  LEAF_1, 0, CAPREG_ECX, 0, RULE_XMM_OSSTATE, OSREQ_XMM_STATE, CAP_DEP_NONE
    dd  0

    ;  4 SSSE3    CPUID.00000001:ECX bit 9
    dq  cap_name_ssse3
    dd  LEAF_1, 0, CAPREG_ECX, 9, RULE_XMM_OSSTATE, OSREQ_XMM_STATE, CAP_DEP_NONE
    dd  0

    ;  5 SSE4.1   CPUID.00000001:ECX bit 19
    dq  cap_name_sse41
    dd  LEAF_1, 0, CAPREG_ECX, 19, RULE_XMM_OSSTATE, OSREQ_XMM_STATE, CAP_DEP_NONE
    dd  0

    ;  6 SSE4.2   CPUID.00000001:ECX bit 20
    dq  cap_name_sse42
    dd  LEAF_1, 0, CAPREG_ECX, 20, RULE_XMM_OSSTATE, OSREQ_XMM_STATE, CAP_DEP_NONE
    dd  0

    ;  7 AES-NI   CPUID.00000001:ECX bit 25   (XMM registers; no OS bit)
    dq  cap_name_aesni
    dd  LEAF_1, 0, CAPREG_ECX, 25, RULE_XMM_OSSTATE, OSREQ_XMM_STATE, CAP_DEP_NONE
    dd  0

    ;  8 POPCNT   CPUID.00000001:ECX bit 23   (GPR only)
    dq  cap_name_popcnt
    dd  LEAF_1, 0, CAPREG_ECX, 23, RULE_BIT_ONLY, OSREQ_NONE, CAP_DEP_NONE
    dd  0

    ;  9 AVX      CPUID.00000001:ECX bit 28   (needs OSXSAVE + XCR0)
    dq  cap_name_avx
    dd  LEAF_1, 0, CAPREG_ECX, 28, RULE_AVX_STATE, OSREQ_XSAVE, CAP_DEP_NONE
    dd  0

    ; 10 AVX2     CPUID.00000007:0:EBX bit 5 (depends on AVX usability)
    dq  cap_name_avx2
    dd  LEAF_7, 0, CAPREG_EBX, 5, RULE_AVX_STATE, OSREQ_XSAVE, CAP_AVX
    dd  0

    ; 11 FMA      CPUID.00000001:ECX bit 12 (depends on AVX usability)
    dq  cap_name_fma
    dd  LEAF_1, 0, CAPREG_ECX, 12, RULE_AVX_STATE, OSREQ_XSAVE, CAP_AVX
    dd  0

    ; 12 BMI1     CPUID.00000007:0:EBX bit 3  (GPR only - NO XCR0 gate)
    dq  cap_name_bmi1
    dd  LEAF_7, 0, CAPREG_EBX, 3, RULE_BIT_ONLY, OSREQ_NONE, CAP_DEP_NONE
    dd  0

    ; 13 BMI2     CPUID.00000007:0:EBX bit 8  (GPR only - NO XCR0 gate)
    dq  cap_name_bmi2
    dd  LEAF_7, 0, CAPREG_EBX, 8, RULE_BIT_ONLY, OSREQ_NONE, CAP_DEP_NONE
    dd  0

g_cap_rule_count:   dd  CAP_COUNT

section .bss
alignb 8

; Filled by capability.asm at detection time so the presentation layer can
; print "depends on" without re-deriving it.
g_rule_size:        resd 1
