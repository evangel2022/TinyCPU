; =============================================================================
; TinyCPU - linux_main.asm  (Linux entry point and platform glue)
; -----------------------------------------------------------------------------
; ELF64 x86-64 entry point. Decides between CLI and TUI mode from the ACTUAL
; terminal capability reported by the backend, never from an environment-variable
; guess:
;
;   terr_available() == 1  AND  no CLI-forcing switch  ->  TUI
;   otherwise                                          ->  classic CLI
;
; CLI-forcing switches (argv scan; argv[1] only, to stay simple):
;   --cli, -c, --no-tui, --plain
;
; Pipes, redirection and non-tty handles never reach the TUI because the
; TCGETS ioctl fails on them.
;
; ENTRY
;   `_start` is the ELF entry. The kernel sets up
;       RSP -> [argc][argv[0..argc-1]|NULL][envp...|NULL][auxv...]
;   so argc is at [RSP] and argv[0] at [RSP+8]. Only argv[1] is inspected.
; =============================================================================

bits 64
default rel

%define TC_OWNS_GLOBALS 1
%define TC_OWNS_ARGPATH
%include "shared.inc"
%include "capability.inc"
%define TC_OWNS_ENVIRON
%include "environ.inc"
%define TC_OWNS_TOPOBUF
%include "topo.inc"
%include "tui.inc"

extern tc_cpu_query_max_leaves
extern tc_cpu_read_vendor
extern tc_cpu_read_brand
extern tc_cpu_decode_fms
extern tc_features_detect
extern tc_cap_build
extern tc_env_detect_os_linux
extern tc_env_detect_hypervisor
extern tc_topo_collect
extern tc_cache_collect
extern tc_hv_collect
extern tc_report5_caps
extern tc_report5_cpuid
extern tc_report5_features
extern tc_report6_deep
extern tbp_topo_report
extern tc_export_txt
extern tc_export_csv
extern tc_out_flush
extern tc_cx_enumerate
extern tc_report_all
extern tc_tui_run

extern tc_out_flush
extern tc_out_exit
extern terr_available

global _start
global g_state
global g_cpuid_regs
global g_arg_export_path
global g_topology
global g_environ
global g_platform_line
global g_env_line
global g_tui_state
global g_cpuid_rows
global g_cx_row_count
global g_os_name
global g_env_name
global g_plat_bare
global g_env_bare
global g_virt_name
global tc_platform_name
global tc_env_name

section .bss
alignb 16
g_state:        resb    TC_STATE_SIZE
alignb 16
g_cpuid_regs:   resb    16
alignb 8
g_platform_line: resq   1
g_env_line:      resq   1
alignb 16
g_tui_state:    resb    TUI_STATE_SIZE
alignb 16
g_cpuid_rows:   resb    TUI_CPUID_BUF_SIZE
g_cx_row_count: resd    1
alignb 16
g_environ:      resb    ENV_SIZE
alignb 16
g_topology:     resb    TG_SIZE
alignb 8
g_arg_export_path: resb ARG_PATH_MAX
alignb 8
argc_saved:     resq    1
argv_saved:     resq    1

section .data
; P6-A: OS distribution and virtualization are NO LONGER compile-time constants.
; They point into g_environ, filled by real queries at startup:
;   OS    -> /etc/os-release PRETTY_NAME (NOT_DETECTED if absent)
;   virt  -> CPUID hypervisor bit + leaf 0x40000000 only
; The previous constants ("Ubuntu 20.04.6 LTS / WSL2 kernel" and
; "Virtualized (WSL2 VM) - not bare metal") were wrong on any non-Ubuntu
; distribution and claimed a virtualization verdict without probing.
; NOTE: "Execution Environment" keeps its historical text so the classic CLI
; stays byte-compatible; the DETECTED detail is reported on the OS/virt rows.
tc_platform_name: dq  txt_platform_linux
tc_env_name:      dq  txt_env_linux
g_os_name:        dq  g_environ + ENV_OS_BUF
g_env_name:       dq  g_environ + ENV_VIRT_BUF
g_virt_name:      dq  g_environ + ENV_VIRT_BUF
g_plat_bare:      dq  txt_plat_bare
g_env_bare:       dq  txt_env_bare

txt_platform_linux db  "Platform: Linux x86-64", 0
txt_env_linux      db  "Execution Environment: Linux", 0
txt_plat_bare      db  "Linux x86-64", 0
txt_env_bare       db  "Linux", 0

s_export_path_linux db  "tinycpu-report.txt", 0

s_sw_cli   db  "--cli", 0
s_sw_c     db  "-c", 0
s_sw_ntui  db  "--no-tui", 0
s_sw_plain db  "--plain", 0
s_sw_rep   db  "--report", 0
s_sw_cx    db  "--cpuid", 0
s_sw_ft    db  "--features", 0
s_sw_topo  db  "--topology", 0
s_sw_etxt  db  "--export-txt", 0
s_sw_ecsv  db  "--export-csv", 0

section .text

; =============================================================================
; ENTRY POINT
; =============================================================================
_start:
        ; Capture argc/argv before we clobber RSP.
        mov     rax, [rsp]
        mov     [argc_saved], rax
        lea     rax, [rsp + 8]
        mov     [argv_saved], rax

        and     rsp, -16
        sub     rsp, 48

        ; Publish platform identity for the shared CLI formatter.
        lea     rax, [txt_platform_linux]
        mov     [g_platform_line], rax
        lea     rax, [txt_env_linux]
        mov     [g_env_line], rax

        ; ---- default export path -----------------------------------------
        lea     rsi, [s_export_path_linux]
        lea     rdi, [g_tui_state + TUI_EXPORT_PATH]
        mov     ecx, 127
.cp:
        mov     al, [rsi]
        mov     [rdi], al
        test    al, al
        jz      .cpd
        inc     rsi
        inc     rdi
        dec     ecx
        jnz     .cp
.cpd:
        mov     byte [rdi], 0

        ; ---- CLI-forcing switch? -----------------------------------------
        cmp     qword [argc_saved], 2
        jb      .no_switch
        mov     rsi, [argv_saved]
        mov     rdi, [rsi + 8]          ; argv[1]
        test    rdi, rdi
        jz      .no_switch

        lea     rcx, [s_sw_cli]
        call    str_eq
        test    eax, eax
        jnz     .cli_forced
        lea     rcx, [s_sw_c]
        call    str_eq
        test    eax, eax
        jnz     .cli_forced
        lea     rcx, [s_sw_ntui]
        call    str_eq
        test    eax, eax
        jnz     .cli_forced
        lea     rcx, [s_sw_plain]
        call    str_eq
        test    eax, eax
        jnz     .cli_forced

        ; P5 diagnostic views. These select a CLI sub-mode; they never enter
        ; the TUI and never emit ANSI, so pipes and redirects stay clean.
        lea     rcx, [s_sw_rep]
        call    str_eq
        test    eax, eax
        jnz     .view_report
        lea     rcx, [s_sw_cx]
        call    str_eq
        test    eax, eax
        jnz     .view_cpuid
        lea     rcx, [s_sw_ft]
        call    str_eq
        test    eax, eax
        jnz     .view_features
        lea     rcx, [s_sw_topo]
        call    str_eq
        test    eax, eax
        jnz     .view_topology
        lea     rcx, [s_sw_etxt]
        call    str_eq
        test    eax, eax
        jnz     .copy_export_path_txt
        lea     rcx, [s_sw_ecsv]
        call    str_eq
        test    eax, eax
        jnz     .copy_export_path_csv

.no_switch:
        ; ---- detection must run BEFORE either mode reads the data ---------
        ; The CLI and the TUI both consume g_state, so the pipeline runs once
        ; here; neither mode ever re-detects (except the explicit R key).
        call    tc_cpu_query_max_leaves
        call    tc_cpu_read_vendor
        call    tc_cpu_read_brand
        call    tc_cpu_decode_fms
        call    tc_features_detect
        call    tc_cap_build
        call    tc_env_detect_os_linux
        call    tc_env_detect_hypervisor
        ; ---- P6-B: topology / cache / hypervisor enumeration ----
        call    tc_topo_collect
        call    tc_cache_collect
        call    tc_hv_collect

        ; ---- terminal capability decides ---------------------------------
        call    terr_available
        test    eax, eax
        jz      .cli

        mov     dword [g_tui_state + TUI_MODE], 1
        call    tc_tui_run
        test    eax, eax
        jz      .exit_ok
        jmp     .cli

.cli_forced:
        ; A CLI switch was supplied: force CLI mode, but still detect first.
        call    tc_cpu_query_max_leaves
        call    tc_cpu_read_vendor
        call    tc_cpu_read_brand
        call    tc_cpu_decode_fms
        call    tc_features_detect
        call    tc_cap_build
        call    tc_env_detect_os_linux
        call    tc_env_detect_hypervisor
        ; ---- P6-B: topology / cache / hypervisor enumeration ----
        call    tc_topo_collect
        call    tc_cache_collect
        call    tc_hv_collect
        jmp     .cli

; ---- P5 diagnostic views ----------------------------------------------------
; Each runs the identical detection pipeline, then prints one view and exits 0.
; The CPUID deep dump additionally needs the safe enumeration table.
.view_report:
        call    run_detection
        call    tc_report6_deep
        xor     edi, edi
        call    tc_out_exit
        ud2

.view_cpuid:
        call    run_detection
        call    tc_cx_enumerate
        call    tc_report5_cpuid
        xor     edi, edi
        call    tc_out_exit
        ud2

.view_features:
        call    run_detection
        call    tc_report5_features
        xor     edi, edi
        call    tc_out_exit
        ud2

; ---- P6-B topology / cache / hypervisor view (additive, plain text) --------
.view_topology:
        call    run_detection
        call    tbp_topo_report
        call    tc_out_flush
        xor     edi, edi
        call    tc_out_exit
        ud2

.copy_export_path_txt:
        call    copy_argv2_to_export_path
        jmp     .view_export_txt
.copy_export_path_csv:
        call    copy_argv2_to_export_path
        jmp     .view_export_csv

; ---- P6-C export views -----------------------------------------------------
.view_export_txt:
        call    run_detection
        lea     rcx, [g_arg_export_path]
        call    tc_export_txt
        jmp     .exit_export
.view_export_csv:
        call    run_detection
        lea     rcx, [g_arg_export_path]
        call    tc_export_csv
.exit_export:
        mov     edi, eax
        call    tc_out_flush
        call    tc_out_exit

.exit_ok:
        xor     edi, edi
        call    tc_out_exit
        ud2

.cli:
        mov     dword [g_tui_state + TUI_MODE], 0
        call    tc_report_all
        call    tc_out_flush
        xor     edi, edi
        call    tc_out_exit
        ud2

; -----------------------------------------------------------------------------
; run_detection : the one shared detection pipeline.
; -----------------------------------------------------------------------------
; -----------------------------------------------------------------------------
; copy_argv2_to_export_path
;   Copies argv[2] into g_arg_export_path (NUL-terminated, ARG_PATH_MAX-1).
;   A missing argv[2] leaves the path EMPTY, which the exporter reports as a
;   bad path rather than trying to write somewhere unintended.
; -----------------------------------------------------------------------------
copy_argv2_to_export_path:
        push    rdi
        push    rsi
        push    rcx
        lea     rdi, [g_arg_export_path]
        mov     byte [rdi], 0
        cmp     qword [argc_saved], 3
        jb      .done
        mov     rax, [argv_saved]
        mov     rsi, [rax + 16]         ; argv[2]
        test    rsi, rsi
        jz      .done
        xor     ecx, ecx
.cp:
        mov     al, [rsi]
        test    al, al
        jz      .end
        cmp     ecx, ARG_PATH_MAX - 1
        jae     .end
        mov     [rdi + rcx], al
        inc     rcx
        inc     rsi
        jmp     .cp
.end:
        mov     byte [rdi + rcx], 0
.done:
        pop     rcx
        pop     rsi
        pop     rdi
        ret

run_detection:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 40
        call    tc_cpu_query_max_leaves
        call    tc_cpu_read_vendor
        call    tc_cpu_read_brand
        call    tc_cpu_decode_fms
        call    tc_features_detect
        call    tc_cap_build
        ; P6-A environment identification (after detection: uses max leaf for its
        ; CPUID safety gate and cannot perturb the AVX/XGETBV path)
        call    tc_env_detect_os_linux
        call    tc_env_detect_hypervisor
        ; ---- P6-B: topology / cache / hypervisor enumeration ----
        call    tc_topo_collect
        call    tc_cache_collect
        call    tc_hv_collect
        leave
        ret

; -----------------------------------------------------------------------------
; str_eq : RDI = candidate, RCX = literal -> EAX = 1 if equal
; -----------------------------------------------------------------------------
str_eq:
        push    rsi
        mov     rsi, rdi
.l:
        movzx   eax, byte [rsi]
        movzx   edx, byte [rcx]
        cmp     eax, edx
        jne     .neq
        test    eax, eax
        jz      .eq
        inc     rsi
        inc     rcx
        jmp     .l
.eq:
        mov     eax, 1
        pop     rsi
        ret
.neq:
        xor     eax, eax
        pop     rsi
        ret
