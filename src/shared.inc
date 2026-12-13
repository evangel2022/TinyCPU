; =============================================================================
; TinyCPU - shared.inc
; -----------------------------------------------------------------------------
; Shared constants, memory layout and cross-module interface definitions.
; Included by every TinyCPU source file.
;
; Memory model: one global state block (g_state) holding every detection
; result, plus a small scratch struct for CPUID output. Both live in .bss so
; no CRT initialisation is needed.
; =============================================================================

; -----------------------------------------------------------------------------
; Output status values. These are the ONLY values a detector may store.
; Nothing defaults to SUPPORTED.
; -----------------------------------------------------------------------------
%define ST_SUPPORTED        1
%define ST_NOT_SUPPORTED    2
%define ST_NOT_AVAILABLE    3
%define ST_NOT_CHECKED      4

; -----------------------------------------------------------------------------
; struct tc_state offsets
; -----------------------------------------------------------------------------
; Identity
%define TC_MAX_BASIC        0       ; dword  max basic CPUID leaf
%define TC_MAX_EXT          4       ; dword  max extended CPUID leaf
%define TC_VENDOR           8       ; 13 bytes, NUL terminated
%define TC_BRAND            24      ; 49 bytes, NUL terminated
%define TC_BRAND_OK         76      ; dword  1 = brand string read successfully
%define TC_FMS_OK           80      ; dword  1 = leaf 1 decoded
%define TC_FAMILY           84      ; dword
%define TC_MODEL            88      ; dword
%define TC_STEPPING         92      ; dword

; AVX / OS state block
%define TC_AVX_HW           96      ; dword  CPUID.1:ECX[28]
%define TC_OSXSAVE          100     ; dword  CPUID.1:ECX[27]
%define TC_XCR0             104     ; qword  XGETBV(0) result (0 if not executed)
%define TC_XCR0_EXEC        112     ; dword  1 = XGETBV was executed
%define TC_AVX_OS_EN        116     ; dword  (XCR0 & 0x6) == 0x6
%define TC_AVX_USABLE       120     ; dword  HW && OSXSAVE && OS_EN

; Feature status slots (one dword each)
%define TC_F_MMX            124
%define TC_F_SSE            128
%define TC_F_SSE2           132
%define TC_F_SSE3           136
%define TC_F_SSSE3          140
%define TC_F_SSE41          144
%define TC_F_SSE42          148
%define TC_F_AESNI          152
%define TC_F_POPCNT         156
%define TC_F_AVX2           160
%define TC_F_FMA            164
%define TC_F_BMI1           168
%define TC_F_BMI2           172
%define TC_F_LEAF7_OK       176     ; dword 1 = leaf 7 was queried
%define TC_F_AVX2_HW        180     ; dword AVX2 hardware bit (before OS gate)

; -----------------------------------------------------------------------------
; P5 capability model.
; TC_CAPS begins the array of CAP_COUNT struct tc_cap records, defined in
; capability.inc. The offset is placed after the legacy feature slots so every
; pre-P5 field keeps its exact position and meaning.
;
; P5.2: the per-capability record grew 48 -> 56 when CAP_OS_REQ and CAP_L2_REASON
; were added. The size and count are declared HERE as the single authority and
; capability.inc derives CAP_SIZE / CAP_COUNT from them, because every module
; includes shared.inc FIRST (before capability.inc) and so cannot rely on
; capability.inc being visible at this point.
; -----------------------------------------------------------------------------
%define TC_CAP_COUNT        14      ; number of capabilities
%define TC_CAP_SIZE         56      ; bytes per struct tc_cap (52 used, padded to 8)

%define TC_CAPS             200
%define TC_CAPS_BYTES       (TC_CAP_COUNT * TC_CAP_SIZE)   ; 784

%define TC_STATE_SIZE       (200 + TC_CAPS_BYTES)

; -----------------------------------------------------------------------------
; struct tc_cpuid_regs  { dword eax, ebx, ecx, edx }  = 16 bytes
; -----------------------------------------------------------------------------
%define CR_EAX              0
%define CR_EBX              4
%define CR_ECX              8
%define CR_EDX              12

; -----------------------------------------------------------------------------
; External globals (defined in main.asm / linux_main.asm .bss section)
;
; Every module except the platform entry module needs these as externs. The
; entry module defines them itself, so it sets TC_OWNS_GLOBALS before
; including this file.
; -----------------------------------------------------------------------------
%ifndef TC_OWNS_GLOBALS
extern g_state
extern g_cpuid_regs
extern g_platform_line
extern g_env_line
%endif

; -----------------------------------------------------------------------------
; Output backend contract (implemented once per platform)
;
;   tc_out_puts  (const char *s)  -> emit a NUL-terminated ASCII string
;   tc_out_flush (void)           -> flush buffered output
;   tc_out_exit  (int code)       -> terminate the process, does not return
;
; Windows: win_output.asm   (KERNEL32)
; Linux  : linux_output.asm (sys_write / sys_exit)
; -----------------------------------------------------------------------------
