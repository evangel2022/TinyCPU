; =============================================================================
; TinyCPU - environ_hv.asm
; -----------------------------------------------------------------------------
; Shared hypervisor detection, common to Windows and Linux.
;
; SAFETY GATE (same discipline as the OSXSAVE/XGETBV gate)
;   R1. CPUID leaf 0x40000000 is read ONLY when CPUID.1:ECX[31]
;       (hypervisor-present) is 1. Reading the hypervisor leaves without that
;       bit is undefined: on real hardware it can return the highest basic leaf
;       or garbage, and nothing in it may be trusted.
;   R2. Leaf 1 itself is read only when the declared maximum basic leaf >= 1.
;   R3. The returned 0x40000000:EAX is sanity-checked: a plausible hypervisor
;       reports a maximum hypervisor leaf >= 0x40000000. If it reports less,
;       the result is treated as UNKNOWN rather than interpreted.
;   R4. If the hypervisor bit is clear we report NOT_DETECTED. We never claim
;       "physical host" - a hypervisor may simply clear the bit.
;
; This module executes only CPUID. It does not touch XCR0, XGETBV or anything
; the AVX gate depends on, and it is called AFTER feature detection so it cannot
; perturb the existing detection ordering.
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "capability.inc"
%include "environ.inc"

extern tc_cpuid
extern g_cpuid_regs

global tc_env_detect_hypervisor

section .bss
alignb 8
hv_regs:    resb 16

section .text

; -----------------------------------------------------------------------------
; tc_env_detect_hypervisor
;   Fill the virtualization fields of g_environ from CPUID.
;
;   void tc_env_detect_hypervisor(void)
;
;   On entry g_environ may be zero-filled; this routine sets:
;     ENV_VIRT_STATE  ENV_VIRT_CLASS  ENV_VIRT_SRC  ENV_HV_VENDOR
;     ENV_HV_MAXLEAF  and the ENV_VIRT_BUF text.
; -----------------------------------------------------------------------------
tc_env_detect_hypervisor:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 56

        ; Default to UNKNOWN: if any probe below is refused, that is the truth.
        mov     dword [g_environ + ENV_VIRT_STATE], ENVD_UNKNOWN
        mov     dword [g_environ + ENV_VIRT_CLASS], ENVV_UNKNOWN
        mov     dword [g_environ + ENV_VIRT_SRC],   ENVS_NONE
        mov     dword [g_environ + ENV_HV_VENDOR],  0
        mov     dword [g_environ + ENV_HV_MAXLEAF], 0

        ; ---- R2: leaf 1 only if it is within the declared maximum ----------
        mov     eax, [g_state + TC_MAX_BASIC]
        cmp     eax, 1
        jb      .unknown                 ; cannot even ask about the bit

        mov     ecx, 1
        xor     edx, edx
        lea     r8, [hv_regs]
        call    tc_cpuid

        ; ---- R1: hypervisor-present = CPUID.1:ECX[31] ----------------------
        mov     eax, [hv_regs + CR_ECX]
        shr     eax, 31
        and     eax, 1
        test    eax, eax
        jz      .not_detected            ; no signal; NOT a bare-metal claim

        ; ---- R1: bit is set, so the hypervisor leaves are now legal ---------
        mov     ecx, 0x40000000
        xor     edx, edx
        lea     r8, [hv_regs]
        call    tc_cpuid

        ; Record the reported maximum hypervisor leaf as evidence regardless.
        mov     eax, [hv_regs + CR_EAX]
        mov     [g_environ + ENV_HV_MAXLEAF], eax

        ; ---- R3: sanity-check the reported bound ---------------------------
        ; A real hypervisor reports EAX >= 0x40000000. Anything smaller means
        ; the leaves are not implemented the way the interface requires, so we
        ; refuse to interpret the vendor string.
        cmp     eax, 0x40000000
        jb      .hv_unidentified

        ; ---- vendor 4CC from EBX/ECX/EDX -----------------------------------
        ; Keep EBX as the primary 4-char id: that is what every hypervisor
        ; sets to its own tag (VMwareVMware, KVMKVMKVM, Microsoft Hv, ...).
        ; A zero or non-printable tag is treated as unidentifiable.
        mov     ebx, [hv_regs + CR_EBX]
        mov     ecx, [hv_regs + CR_ECX]
        mov     edx, [hv_regs + CR_EDX]

        mov     eax, ebx
        or      eax, ecx
        or      eax, edx
        jz      .hv_unidentified         ; all zero - not a valid signature

        ; verify EBX is four printable ASCII characters
        mov     eax, ebx
        mov     esi, 4
.printable:
        movzx   edi, al
        cmp     edi, 0x20
        jb      .hv_unidentified
        cmp     edi, 0x7E
        ja      .hv_unidentified
        shr     eax, 8
        dec     esi
        jnz     .printable

        mov     [g_environ + ENV_HV_VENDOR], ebx
        mov     dword [g_environ + ENV_VIRT_STATE], ENVD_DETECTED
        mov     dword [g_environ + ENV_VIRT_CLASS], ENVV_HYPERVISOR
        mov     dword [g_environ + ENV_VIRT_SRC],   ENVS_CPUID
        lea     rdi, [g_environ + ENV_VIRT_BUF]
        lea     rsi, [s_virt_detected]
        call    env_copy
        jmp     .done

.hv_unidentified:
        ; Bit is set but the signature is not usable. Still a hypervisor, but we
        ; will not invent a name for it.
        mov     dword [g_environ + ENV_VIRT_STATE], ENVD_UNKNOWN
        mov     dword [g_environ + ENV_VIRT_CLASS], ENVV_HV_UNIDENTIFIED
        mov     dword [g_environ + ENV_VIRT_SRC],   ENVS_CPUID
        lea     rdi, [g_environ + ENV_VIRT_BUF]
        lea     rsi, [s_virt_unidentified]
        call    env_copy
        jmp     .done

.not_detected:
        ; Bit clear. This is the honest wording: no signal was seen. It is NOT
        ; a statement that the machine is physical.
        mov     dword [g_environ + ENV_VIRT_STATE], ENVD_NOT_DETECTED
        mov     dword [g_environ + ENV_VIRT_CLASS], ENVV_NOT_DETECTED
        mov     dword [g_environ + ENV_VIRT_SRC],   ENVS_CPUID
        lea     rdi, [g_environ + ENV_VIRT_BUF]
        lea     rsi, [s_virt_none]
        call    env_copy
        jmp     .done

.unknown:
        mov     dword [g_environ + ENV_VIRT_STATE], ENVD_UNKNOWN
        mov     dword [g_environ + ENV_VIRT_CLASS], ENVV_UNKNOWN
        mov     dword [g_environ + ENV_VIRT_SRC],   ENVS_CPUID
        lea     rdi, [g_environ + ENV_VIRT_BUF]
        lea     rsi, [s_virt_unknown]
        call    env_copy

.done:
        add     rsp, 56
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; env_copy : RSI = source, RDI = destination. Copies until NUL into the
;   destination buffer. Caller guarantees room (all callers use fixed strings
;   that fit). Returns RDI advanced past the NUL.
; -----------------------------------------------------------------------------
env_copy:
        mov     al, [rsi]
        mov     [rdi], al
        inc     rsi
        inc     rdi
        test    al, al
        jnz     env_copy
        ret

section .data
s_virt_detected     db  "Hypervisor present (CPUID.1:ECX[31]=1)", 0
s_virt_unidentified db  "Hypervisor present, vendor signature unusable", 0
s_virt_none         db  "No hypervisor signal (CPUID.1:ECX[31]=0); not a bare-metal claim", 0
s_virt_unknown      db  "UNKNOWN - could not probe within safe CPUID bounds", 0
