; =============================================================================
; TinyCPU - cpuid.asm
; -----------------------------------------------------------------------------
; Low-level CPUID / XGETBV wrappers.
;
; This file contains ONLY the raw instruction wrappers. No policy, no gating,
; no decoding. Gating (e.g. "do not execute XGETBV unless OSXSAVE is set") is
; the caller's responsibility and is implemented in features.asm.
;
; Target : NASM x86-64, Win64 COFF  (nasm -f win64)
; ABI    : Microsoft x64 calling convention for exported helpers.
;          All wrappers preserve RBX/RBP/RSI/RDI/R12-R15.
; =============================================================================

bits 64
default rel

global tc_cpuid
global tc_xgetbv

section .text

; -----------------------------------------------------------------------------
; tc_cpuid
;   Execute CPUID with a given leaf/subleaf.
;
; Signature:
;   void tc_cpuid(uint32_t leaf, uint32_t subleaf, struct tc_cpuid_regs *out)
;
; Parameters (Win64):
;   ECX = leaf
;   EDX = subleaf
;   R8  = pointer to struct tc_cpuid_regs { uint32 eax, ebx, ecx, edx; }
;
; Returns: nothing. Results are stored through R8.
;
; Notes:
;   CPUID destroys EAX/EBX/ECX/EDX. RBX is callee-saved in the Win64 ABI,
;   so it is saved and restored here.
; -----------------------------------------------------------------------------
tc_cpuid:
        push    rbx
        mov     eax, ecx                ; EAX = leaf
        mov     ecx, edx                ; ECX = subleaf
        cpuid
        mov     [r8 + 0],  eax
        mov     [r8 + 4],  ebx
        mov     [r8 + 8],  ecx
        mov     [r8 + 12], edx
        pop     rbx
        ret

; -----------------------------------------------------------------------------
; tc_xgetbv
;   Execute XGETBV(0) and return the 64-bit extended control register 0.
;
; Signature:
;   uint64_t tc_xgetbv(void)
;
; WARNING - SAFETY CONTRACT:
;   XGETBV raises #UD (invalid opcode, process death) when the CPU/OS does not
;   advertise OSXSAVE (CPUID.1:ECX[27]). The caller MUST verify OSXSAVE == 1
;   before calling this function. features.asm enforces that contract.
;
; Returns: RAX = XCR0 value.
; -----------------------------------------------------------------------------
tc_xgetbv:
        xor     ecx, ecx                ; sub-CR selector 0 = XCR0
        xgetbv
        ret
