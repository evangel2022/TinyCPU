; =============================================================================
; TinyCPU - environ.inc
; -----------------------------------------------------------------------------
; Shared contract for the P6-A environment identification layer.
;
; WHY THIS EXISTS
;   P5.2 printed the OS version and the virtualization status as COMPILE-TIME
;   STRING CONSTANTS:
;       main.asm:97        "Windows 11 x64"
;       main.asm:98        "Physical host (no hypervisor-detectable guest)"
;       linux_main.asm:94  "Ubuntu 20.04.6 LTS / WSL2 kernel"
;       linux_main.asm:95  "Virtualized (WSL2 VM) - not bare metal"
;   On a Windows guest VM the second line is a FALSE claim, and on any non-Ubuntu
;   Linux distribution the third is false too. For a tool whose stated value is
;   "give the evidence for every judgement", that is the single most damaging
;   kind of defect.
;
;   P6-A replaces those constants with actual detection and, critically, with an
;   explicit three-state result vocabulary so that "we found no hypervisor
;   signal" can never be printed as "this is a physical host".
;
; -----------------------------------------------------------------------------
; THE THREE STATES (mandated distinction)
; -----------------------------------------------------------------------------
;   ENVD_DETECTED      A positive, specific observation was made.
;   ENVD_NOT_DETECTED  The probe ran successfully and found no signal.
;                      *** This DOES NOT MEAN "bare metal". ***  A hypervisor
;                      that clears CPUID.1:ECX[31] is architecturally
;                      indistinguishable from physical hardware at this level.
;   ENVD_UNKNOWN       The probe could not run, or returned something we refuse
;                      to interpret (bad leaf bounds, garbage vendor string).
;
;   Virtualization, containers, WSL and bare metal are SEPARATE classes and are
;   never collapsed into one boolean.
; =============================================================================

%define ENVD_DETECTED        1
%define ENVD_NOT_DETECTED    2
%define ENVD_UNKNOWN         3

; Virtualization class, kept distinct from the detection state above.
; ENVV_NOT_DETECTED deliberately reads "no hypervisor-present signal", not
; "physical host".
%define ENVV_HYPERVISOR      1   ; CPUID hypervisor bit set, vendor identified
%define ENVV_HV_UNIDENTIFIED 2   ; hypervisor bit set, vendor string unusable
%define ENVV_NOT_DETECTED    3   ; bit clear: no signal (NOT "bare metal")
%define ENVV_UNKNOWN         4   ; could not probe within safe bounds

; Container hint (Linux only). Slower/coarser than CPUID, so it is advisory.
%define ENVC_NONE            0
%define ENVC_HINT_PRESENT    1   ; a container marker was found
%define ENVC_UNKNOWN         2

; -----------------------------------------------------------------------------
; struct tc_environ -- filled once at startup by the platform layer.
;
; All text buffers are NUL-terminated and live in this struct, so every consumer
; (CLI, --report, TUI) reads the SAME detected value. No consumer may substitute
; a constant.
; -----------------------------------------------------------------------------
%define ENV_OS_STATE      0    ; dword  ENVD_*
%define ENV_OS_LEN        4    ; dword  length of the OS identity text
%define ENV_KERNEL_STATE  8    ; dword  ENVD_*
%define ENV_KERNEL_LEN    12   ; dword
%define ENV_VIRT_STATE    16   ; dword  ENVD_*
%define ENV_VIRT_CLASS    20   ; dword  ENVV_*
%define ENV_VIRT_SRC      24   ; dword  ENVS_* how the class was obtained
%define ENV_CONT_STATE    28   ; dword  ENVC_*
%define ENV_HV_VENDOR     32   ; dword  packed 4CC from 0x40000000, 0 = none
%define ENV_HV_MAXLEAF    36   ; dword  0x40000000:EAX as reported (for evidence)
%define ENV_OS_BUF        40   ; 96 bytes  OS identity text
%define ENV_KERNEL_BUF    136  ; 64 bytes  kernel / build text
%define ENV_VIRT_BUF      200  ; 96 bytes  human-readable virtualization line
%define ENV_SIZE          296

; How the virtualization class was established (shown as evidence).
%define ENVS_CPUID        1    ; from CPUID hypervisor bit + 0x40000000
%define ENVS_NONE         2    ; not probed

%ifndef TC_OWNS_ENVIRON
extern g_environ
%endif
