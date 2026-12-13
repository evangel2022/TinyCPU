; =============================================================================
; TinyCPU - features.asm
; -----------------------------------------------------------------------------
; Instruction-set capability detection.
;
; HARD SAFETY RULES ENFORCED HERE
; -------------------------------
;   R1. CPUID leaf 1 is queried only when max basic leaf >= 1.
;   R2. CPUID leaf 7 is queried only when max basic leaf >= 7.
;   R3. XGETBV is executed ONLY when CPUID.1:ECX[27] (OSXSAVE) == 1.
;       Calling XGETBV otherwise raises #UD and kills the process.
;   R4. Hardware capability is recorded separately from OS usability.
;   R5. No unsupported SIMD instruction is executed for detection.
;       The only non-CPUID instructions used are XGETBV (guarded by R3).
;
; Feature bit sources (all leaf/subleaf/register/bit explicit):
;   MMX      CPUID.00000001:EDX bit 23
;   SSE      CPUID.00000001:EDX bit 25
;   SSE2     CPUID.00000001:EDX bit 26
;   SSE3     CPUID.00000001:ECX bit  0
;   SSSE3    CPUID.00000001:ECX bit  9
;   SSE4.1   CPUID.00000001:ECX bit 19
;   SSE4.2   CPUID.00000001:ECX bit 20
;   POPCNT   CPUID.00000001:ECX bit 23
;   AES-NI   CPUID.00000001:ECX bit 25
;   OSXSAVE  CPUID.00000001:ECX bit 27
;   AVX      CPUID.00000001:ECX bit 28   (hardware)
;   FMA      CPUID.00000001:ECX bit 12   (hardware; usable needs AVX state)
;   AVX2     CPUID.00000007:0:EBX bit  5 (hardware; usable needs AVX state)
;   BMI1     CPUID.00000007:0:EBX bit  3 (GPR only, no OS gate)
;   BMI2     CPUID.00000007:0:EBX bit  8 (GPR only, no OS gate)
;
; DO NOT use the identity  AVX_hw = (ECX[28] & ~ECX[27]) == 1. It is wrong:
; a CPU can advertise AVX without an OS having enabled XSAVE state.
; =============================================================================

bits 64
default rel

%include "shared.inc"

extern tc_cpuid
extern tc_xgetbv

global tc_features_detect

section .text

; -----------------------------------------------------------------------------
; tc_features_detect
;   Run the full capability pass. Results land in g_state.
;
; Signature: void tc_features_detect(void)
; -----------------------------------------------------------------------------
tc_features_detect:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 64

        ; ---- Default every result to NOT_CHECKED ----------------------
        ; This guarantees nothing is silently reported as supported.
        lea     rdi, [g_state + TC_F_MMX]
        mov     ecx, 13                 ; 13 feature slots
        mov     eax, ST_NOT_CHECKED
.clr:
        mov     [rdi], eax
        add     rdi, 4
        loop    .clr

        mov     dword [g_state + TC_AVX_HW],     ST_NOT_CHECKED
        mov     dword [g_state + TC_OSXSAVE],    ST_NOT_CHECKED
        mov     dword [g_state + TC_AVX_OS_EN],  ST_NOT_CHECKED
        mov     dword [g_state + TC_AVX_USABLE], ST_NOT_CHECKED
        mov     qword [g_state + TC_XCR0], 0
        mov     dword [g_state + TC_XCR0_EXEC], 0
        mov     dword [g_state + TC_F_LEAF7_OK], 0
        mov     dword [g_state + TC_F_AVX2_HW], ST_NOT_CHECKED

        ; ---- R1: leaf 1 gate ------------------------------------------
        mov     eax, [g_state + TC_MAX_BASIC]
        cmp     eax, 1
        jb      .no_leaf1

        ; Query CPUID.00000001, subleaf 0
        mov     ecx, 1
        xor     edx, edx
        lea     r8, [g_cpuid_regs]
        call    tc_cpuid

        mov     esi, [g_cpuid_regs + CR_EDX]    ; leaf1 EDX
        mov     edi, [g_cpuid_regs + CR_ECX]    ; leaf1 ECX

        ; ---- EDX-based features --------------------------------------
        ; MMX = EDX[23]
        mov     eax, esi
        shr     eax, 23
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .mmx_done
        mov     ebx, ST_SUPPORTED
.mmx_done:
        mov     [g_state + TC_F_MMX], ebx

        ; SSE = EDX[25]
        mov     eax, esi
        shr     eax, 25
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .sse_done
        mov     ebx, ST_SUPPORTED
.sse_done:
        mov     [g_state + TC_F_SSE], ebx

        ; SSE2 = EDX[26]
        mov     eax, esi
        shr     eax, 26
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .sse2_done
        mov     ebx, ST_SUPPORTED
.sse2_done:
        mov     [g_state + TC_F_SSE2], ebx

        ; ---- ECX-based features --------------------------------------
        ; SSE3 = ECX[0]
        mov     eax, edi
        shr     eax, 0
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .sse3_done
        mov     ebx, ST_SUPPORTED
.sse3_done:
        mov     [g_state + TC_F_SSE3], ebx

        ; SSSE3 = ECX[9]
        mov     eax, edi
        shr     eax, 9
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .ssse3_done
        mov     ebx, ST_SUPPORTED
.ssse3_done:
        mov     [g_state + TC_F_SSSE3], ebx

        ; SSE4.1 = ECX[19]
        mov     eax, edi
        shr     eax, 19
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .sse41_done
        mov     ebx, ST_SUPPORTED
.sse41_done:
        mov     [g_state + TC_F_SSE41], ebx

        ; SSE4.2 = ECX[20]
        mov     eax, edi
        shr     eax, 20
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .sse42_done
        mov     ebx, ST_SUPPORTED
.sse42_done:
        mov     [g_state + TC_F_SSE42], ebx

        ; POPCNT = ECX[23]
        mov     eax, edi
        shr     eax, 23
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .popcnt_done
        mov     ebx, ST_SUPPORTED
.popcnt_done:
        mov     [g_state + TC_F_POPCNT], ebx

        ; AES-NI = ECX[25]
        mov     eax, edi
        shr     eax, 25
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .aes_done
        mov     ebx, ST_SUPPORTED
.aes_done:
        mov     [g_state + TC_F_AESNI], ebx

        ; ---- AVX hardware / OSXSAVE : reported separately ------------
        ; AVX_HARDWARE = ECX[28]   (pure hardware, no OS involvement)
        mov     eax, edi
        shr     eax, 28
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .avxhw_done
        mov     ebx, ST_SUPPORTED
.avxhw_done:
        mov     [g_state + TC_AVX_HW], ebx

        ; OSXSAVE = ECX[27]
        mov     eax, edi
        shr     eax, 27
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .osxsave_done
        mov     ebx, ST_SUPPORTED
.osxsave_done:
        mov     [g_state + TC_OSXSAVE], ebx

        ; FMA hardware = ECX[12]
        mov     eax, edi
        shr     eax, 12
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .fma_hw_done
        mov     ebx, ST_SUPPORTED
.fma_hw_done:
        mov     word [rbp-64], bx                ; stash FMA hw (low word = 1/2)

        ; ---- R3: XGETBV only when OSXSAVE == 1 -----------------------
        ; TC_TEST_FORCE_NO_OSXSAVE is a build-time fault injection used ONLY
        ; by the test harness to prove the XGETBV safety gate. In that mode
        ; the OSXSAVE result recorded for the caller is forced to
        ; NOT_SUPPORTED, so the XGETBV path must be skipped. If the guard
        ; were broken the process would die here with #UD (illegal
        ; instruction) instead of printing a report, which the test detects.
        ; A normal release build never defines this symbol, and the
        ; binary produced by scripts\build.ps1 does not contain it.
%ifdef TC_TEST_FORCE_NO_OSXSAVE
        mov     dword [g_state + TC_OSXSAVE], ST_NOT_SUPPORTED
%endif

        cmp     dword [g_state + TC_OSXSAVE], ST_SUPPORTED
        jne     .skip_xgetbv

        call    tc_xgetbv
        mov     [g_state + TC_XCR0], rax
        mov     dword [g_state + TC_XCR0_EXEC], 1

        ; AVX_OS_ENABLED = (XCR0 & 0x6) == 0x6
        ;   XCR0[1] = SSE state enabled
        ;   XCR0[2] = AVX  state enabled
        mov     rdx, rax
        and     rdx, 0x6
        cmp     rdx, 0x6
        mov     ebx, ST_NOT_SUPPORTED
        jne     .xcr0_done
        mov     ebx, ST_SUPPORTED
.xcr0_done:
        mov     [g_state + TC_AVX_OS_EN], ebx

        ; AVX_USABLE = AVX_HW && OSXSAVE && AVX_OS_EN
        mov     ebx, ST_NOT_SUPPORTED
        cmp     dword [g_state + TC_AVX_HW],   ST_SUPPORTED
        jne     .usable_done
        cmp     dword [g_state + TC_OSXSAVE],  ST_SUPPORTED
        jne     .usable_done
        cmp     dword [g_state + TC_AVX_OS_EN], ST_SUPPORTED
        jne     .usable_done
        mov     ebx, ST_SUPPORTED
.usable_done:
        mov     [g_state + TC_AVX_USABLE], ebx
        jmp     .after_xgetbv

.skip_xgetbv:
        ; OSXSAVE not set: XGETBV MUST NOT run. AVX state is unknown-but-off.
        mov     dword [g_state + TC_AVX_OS_EN],  ST_NOT_AVAILABLE
        mov     dword [g_state + TC_AVX_USABLE], ST_NOT_SUPPORTED

.after_xgetbv:

        ; ---- R2: leaf 7 gate -----------------------------------------
        mov     eax, [g_state + TC_MAX_BASIC]
        cmp     eax, 7
        jb      .no_leaf7

        mov     ecx, 7
        xor     edx, edx                ; subleaf 0
        lea     r8, [g_cpuid_regs]
        call    tc_cpuid

        mov     esi, [g_cpuid_regs + CR_EBX]    ; leaf7 EBX
        mov     dword [g_state + TC_F_LEAF7_OK], 1

        ; BMI1 = EBX[3]  (GPR instruction: no XCR0 gate)
        mov     eax, esi
        shr     eax, 3
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .bmi1_done
        mov     ebx, ST_SUPPORTED
.bmi1_done:
        mov     [g_state + TC_F_BMI1], ebx

        ; BMI2 = EBX[8]  (GPR instruction: no XCR0 gate)
        mov     eax, esi
        shr     eax, 8
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .bmi2_done
        mov     ebx, ST_SUPPORTED
.bmi2_done:
        mov     [g_state + TC_F_BMI2], ebx

        ; AVX2 = EBX[5]. Report hardware bit and OS-gated usability separately.
        mov     eax, esi
        shr     eax, 5
        mov     ebx, ST_NOT_SUPPORTED
        test    eax, 1
        jz      .avx2_nohw
        mov     dword [g_state + TC_F_AVX2_HW], ST_SUPPORTED
        mov     ebx, ST_SUPPORTED
        cmp     dword [g_state + TC_AVX_USABLE], ST_SUPPORTED
        je      .avx2_done
        ; Hardware supports AVX2 but the OS did not enable AVX (YMM) state.
        ; Report NOT_SUPPORTED for *usable* AVX2: the process cannot legally
        ; execute VEX-encoded instructions in this state. Hardware stays
        ; SUPPORTED and is displayed on its own line.
        mov     ebx, ST_NOT_SUPPORTED
        jmp     .avx2_done
.avx2_nohw:
        mov     dword [g_state + TC_F_AVX2_HW], ST_NOT_SUPPORTED
.avx2_done:
        mov     [g_state + TC_F_AVX2], ebx

        ; FMA usable = hardware AND AVX_USABLE
        mov     ebx, ST_NOT_SUPPORTED
        cmp     word [rbp-64], ST_SUPPORTED
        jne     .fma_done
        cmp     dword [g_state + TC_AVX_USABLE], ST_SUPPORTED
        jne     .fma_done
        mov     ebx, ST_SUPPORTED
.fma_done:
        mov     [g_state + TC_F_FMA], ebx
        jmp     .done

.no_leaf7:
        ; Leaf 7 unavailable: everything sourced from it is NOT_AVAILABLE.
        mov     dword [g_state + TC_F_AVX2], ST_NOT_AVAILABLE
        mov     dword [g_state + TC_F_AVX2_HW], ST_NOT_AVAILABLE
        mov     dword [g_state + TC_F_BMI1], ST_NOT_AVAILABLE
        mov     dword [g_state + TC_F_BMI2], ST_NOT_AVAILABLE
        ; FMA still has a leaf-1 hardware bit; apply the AVX-state gate.
        mov     ebx, ST_NOT_SUPPORTED
        cmp     word [rbp-64], ST_SUPPORTED
        jne     .fma_only_done
        cmp     dword [g_state + TC_AVX_USABLE], ST_SUPPORTED
        jne     .fma_only_done
        mov     ebx, ST_SUPPORTED
.fma_only_done:
        mov     [g_state + TC_F_FMA], ebx
        jmp     .done

.no_leaf1:
        ; No leaf 1 at all: every leaf-1-derived feature is NOT_AVAILABLE.
        lea     rdi, [g_state + TC_F_MMX]
        mov     ecx, 9                  ; MMX..POPCNT
        mov     eax, ST_NOT_AVAILABLE
.clr1:
        mov     [rdi], eax
        add     rdi, 4
        loop    .clr1
        mov     dword [g_state + TC_F_AESNI],   ST_NOT_AVAILABLE
        mov     dword [g_state + TC_AVX_HW],    ST_NOT_AVAILABLE
        mov     dword [g_state + TC_OSXSAVE],   ST_NOT_AVAILABLE
        mov     dword [g_state + TC_AVX_OS_EN], ST_NOT_AVAILABLE
        mov     dword [g_state + TC_AVX_USABLE], ST_NOT_SUPPORTED
        mov     dword [g_state + TC_XCR0_EXEC], 0
        ; Leaf 7 cannot exist without leaf 1 in practice; report unknown.
        mov     dword [g_state + TC_F_AVX2], ST_NOT_AVAILABLE
        mov     dword [g_state + TC_F_AVX2_HW], ST_NOT_AVAILABLE
        mov     dword [g_state + TC_F_FMA],  ST_NOT_AVAILABLE
        mov     dword [g_state + TC_F_BMI1], ST_NOT_AVAILABLE
        mov     dword [g_state + TC_F_BMI2], ST_NOT_AVAILABLE

.done:
        add     rsp, 64
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret
