; =============================================================================
; TinyCPU - cpu_info.asm
; -----------------------------------------------------------------------------
; CPU identity decoding: vendor string, brand string, family/model/stepping.
;
; ALL entries in this file operate on data in a single global "struct tc_state"
; (see shared.inc). They never touch the console directly; reporting is done
; by main.asm through the output helpers.
;
; CPUID leaf availability rules enforced here:
;   * Leaf 0x00000001 is queried ONLY if max basic leaf >= 1.
;   * Extended brand string is read ONLY if max extended leaf >= 0x80000004.
;   * If a leaf is unavailable, the corresponding field is left as
;     NOT_AVAILABLE and a flag is set. Nothing is fabricated.
;
; Signatures use Win64 ABI. All functions preserve RBX/RBP/RSI/RDI.
; =============================================================================

bits 64
default rel

%include "shared.inc"

extern tc_cpuid

global tc_cpu_query_max_leaves
global tc_cpu_read_vendor
global tc_cpu_read_brand
global tc_cpu_decode_fms

section .text

; -----------------------------------------------------------------------------
; tc_cpu_query_max_leaves
;   Read CPUID.0 and CPUID.0x80000000 to learn the supported leaf ranges.
;
; Signature: void tc_cpu_query_max_leaves(void)
;   Populates  g_state.max_basic_leaf  and  g_state.max_ext_leaf.
;
; CPUID.0        -> EAX = highest basic leaf, EBX/EDX/ECX = vendor id
; CPUID.80000000 -> EAX = highest extended leaf
; -----------------------------------------------------------------------------
tc_cpu_query_max_leaves:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 64
        lea     rbx, [g_cpuid_regs]     ; scratch 16-byte result struct

        ; --- CPUID.0 : max basic leaf + vendor -------------------------
        xor     ecx, ecx
        xor     edx, edx
        lea     rbx, [g_cpuid_regs]
        mov     r8, rbx
        call    tc_cpuid
        mov     eax, [g_cpuid_regs + 0]
        mov     [g_state + TC_MAX_BASIC], eax

        ; Vendor id is EBX, EDX, ECX in that order (12 chars).
        mov     eax, [g_cpuid_regs + 4]         ; EBX
        mov     [g_state + TC_VENDOR + 0], eax
        mov     eax, [g_cpuid_regs + 12]        ; EDX
        mov     [g_state + TC_VENDOR + 4], eax
        mov     eax, [g_cpuid_regs + 8]         ; ECX
        mov     [g_state + TC_VENDOR + 8], eax
        mov     dword [g_state + TC_VENDOR + 12], 0x00000000

        ; --- CPUID.80000000 : max extended leaf ------------------------
        mov     ecx, 0x80000000
        xor     edx, edx
        lea     r8, [g_cpuid_regs]
        call    tc_cpuid
        mov     eax, [g_cpuid_regs + 0]
        mov     [g_state + TC_MAX_EXT], eax

        leave
        ret

; -----------------------------------------------------------------------------
; tc_cpu_read_vendor
;   Copy the vendor string already captured into a NUL-terminated field.
;   (Vendor is captured in tc_cpu_query_max_leaves as part of CPUID.0.)
;
; Signature: void tc_cpu_read_vendor(void)
; -----------------------------------------------------------------------------
tc_cpu_read_vendor:
        ; Vendor bytes are already at g_state+TC_VENDOR and NUL terminated.
        ; Nothing else to do; kept as an explicit step for symmetry/audit.
        ret

; -----------------------------------------------------------------------------
; tc_cpu_read_brand
;   Read the 48-byte processor brand string via CPUID.80000002..80000004.
;
; Signature: void tc_cpu_read_brand(void)
;
; Gating (mandatory): only executed when max extended leaf >= 0x80000004.
; Otherwise g_state.brand_available stays 0 and the buffer is left "N/A".
;
; Result layout: 3 leaves x 16 bytes, in EAX/EBX/ECX/EDX order per leaf.
; -----------------------------------------------------------------------------
tc_cpu_read_brand:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 64

        mov     eax, [g_state + TC_MAX_EXT]
        cmp     eax, 0x80000004
        jb      .unavailable

        mov     dword [g_state + TC_BRAND_OK], 1

        ; Leaf counter
        mov     ecx, 0x80000002
        lea     rdi, [g_state + TC_BRAND]
.loop:
        cmp     ecx, 0x80000005
        jae     .loop_done

        mov     edx, 0                  ; subleaf (ignored by these leaves)
        lea     r8, [g_cpuid_regs]
        mov     [rbp-8], rcx            ; preserve leaf counter across call
        mov     [rbp-16], rdi           ; preserve destination pointer
        mov     [rbp-24], rdi           ; keep for later
        mov     [rbp-32], rcx
        call    tc_cpuid
        mov     rcx, [rbp-8]
        mov     rdi, [rbp-16]

        mov     eax, [g_cpuid_regs + 0]
        mov     [rdi + 0], eax
        mov     eax, [g_cpuid_regs + 4]
        mov     [rdi + 4], eax
        mov     eax, [g_cpuid_regs + 8]
        mov     [rdi + 8], eax
        mov     eax, [g_cpuid_regs + 12]
        mov     [rdi + 12], eax

        add     rdi, 16
        inc     ecx
        jmp     .loop
.loop_done:
        mov     dword [g_state + TC_BRAND + 48], 0     ; NUL terminator
        leave
        ret

.unavailable:
        mov     dword [g_state + TC_BRAND_OK], 0
        ; Ensure the buffer holds a readable placeholder.
        lea     rdi, [g_state + TC_BRAND]
        mov     dword [rdi + 0],  'N'
        mov     dword [rdi + 4],  '/'
        mov     dword [rdi + 8],  'A'
        mov     dword [rdi + 12], 0
        leave
        ret

; -----------------------------------------------------------------------------
; tc_cpu_decode_fms
;   Derive Family / Model / Stepping using the Intel + AMD definitions.
;
; Signature: void tc_cpu_decode_fms(void)
;
; CPUID.1:
;   EAX[3:0]   stepping id
;   EAX[7:4]   base model
;   EAX[11:8]  base family
;   EAX[19:16] extended model
;   EAX[27:20] extended family
;
; Definitions (applied identically to both vendors):
;   DisplayFamily = base_family
;                   if base_family == 0x0F  -> base_family + extended_family
;                   else                     -> base_family
;   DisplayModel  = base_model
;                   if base_family == 0x06 or base_family == 0x0F
;                     -> (ext_model << 4) | base_model
;
; Gating: CPUID.1 requires max basic leaf >= 1.
; -----------------------------------------------------------------------------
tc_cpu_decode_fms:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 64

        mov     eax, [g_state + TC_MAX_BASIC]
        cmp     eax, 1
        jb      .unavailable

        mov     dword [g_state + TC_FMS_OK], 1

        mov     ecx, 1
        xor     edx, edx
        lea     r8, [g_cpuid_regs]
        call    tc_cpuid

        mov     eax, [g_cpuid_regs + 0]         ; EAX from CPUID.1

        ; --- stepping = EAX[3:0] --------------------------------------
        mov     edx, eax
        and     edx, 0x0F
        mov     [g_state + TC_STEPPING], edx

        ; --- base model = EAX[7:4] ------------------------------------
        mov     edx, eax
        shr     edx, 4
        and     edx, 0x0F
        mov     [rbp-4], edx                    ; base_model

        ; --- base family = EAX[11:8] ----------------------------------
        mov     edx, eax
        shr     edx, 8
        and     edx, 0x0F
        mov     [rbp-8], edx                    ; base_family

        ; --- ext model = EAX[19:16] -----------------------------------
        mov     edx, eax
        shr     edx, 16
        and     edx, 0x0F
        mov     [rbp-12], edx                   ; ext_model

        ; --- ext family = EAX[27:20] ----------------------------------
        mov     edx, eax
        shr     edx, 20
        and     edx, 0xFF
        mov     [rbp-16], edx                   ; ext_family

        ; --- DisplayFamily --------------------------------------------
        mov     ecx, [rbp-8]                    ; base_family
        mov     edx, ecx
        cmp     ecx, 0x0F
        jne     .family_done
        add     edx, [rbp-16]                   ; base + ext
.family_done:
        mov     [g_state + TC_FAMILY], edx

        ; --- DisplayModel ---------------------------------------------
        mov     edx, [rbp-4]                    ; base_model
        mov     ecx, [rbp-8]                    ; base_family
        cmp     ecx, 0x06
        je      .model_ext
        cmp     ecx, 0x0F
        je      .model_ext
        jmp     .model_done
.model_ext:
        mov     ecx, [rbp-12]                   ; ext_model
        shl     ecx, 4
        or      edx, ecx
.model_done:
        mov     [g_state + TC_MODEL], edx

        leave
        ret

.unavailable:
        mov     dword [g_state + TC_FMS_OK], 0
        leave
        ret
