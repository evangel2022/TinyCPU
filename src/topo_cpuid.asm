; =============================================================================
; TinyCPU - topo_cpuid.asm
; -----------------------------------------------------------------------------
; REAL CPUID provider. This is the only file in the topology subsystem that
; executes the CPUID instruction.
;
; It is deliberately tiny: take (leaf, subleaf), return the four registers.
; All policy - bounds checking, subleaf walking, normalisation, size maths -
; lives in topo_collect.asm, which is shared and testable with a double.
;
; SAFETY
;   The caller (topo_collect) is responsible for never asking for a leaf above
;   the declared maximum. This function does NOT second-guess the leaf, but it
;   does zero the outputs first so a caller that reads them after a bad request
;   sees zeros rather than stale registers.
;
;   It never issues XGETBV and never touches CR/XCR state, so it cannot
;   influence the AVX safety gate.
; =============================================================================

bits 64
default rel

%include "shared.inc"
%define TCP_OWNS_PROVIDER
%include "topo.inc"

global tc_prov_cpuid

section .text

; -----------------------------------------------------------------------------
; tc_prov_cpuid
;   void tc_prov_cpuid(uint32 leaf, uint32 subleaf, uint32 out[4])
;     RCX = leaf, RDX = subleaf, R8 = pointer to out[4] (EAX,EBX,ECX,EDX)
;
;   Win64 and SysV both pass the first two integer args in RCX,RDX / RDI,RSI -
;   but this module is built per-platform, so the argument locations are chosen
;   by the calling convention macro rather than assumed.
; -----------------------------------------------------------------------------
tc_prov_cpuid:
        ; Uniform convention on BOTH platforms, matching the existing tc_cpuid:
        ; ECX = leaf, EDX = subleaf, R8 = out[4].  The Linux backends adapt at
        ; the call site exactly as they already do for tc_cpuid.
        mov     r9, r8                  ; out pointer
        mov     eax, ecx
        mov     ecx, edx
        xor     r10d, r10d
        mov     [r9],    r10d
        mov     [r9+4],  r10d
        mov     [r9+8],  r10d
        mov     [r9+12], r10d
        push    rbx
        cpuid
        mov     [r9],    eax
        mov     [r9+4],  ebx
        mov     [r9+8],  ecx
        mov     [r9+12], edx
        pop     rbx
        ret
