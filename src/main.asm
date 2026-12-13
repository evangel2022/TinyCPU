; =============================================================================
; TinyCPU - main.asm  (Windows entry point and platform glue)
; -----------------------------------------------------------------------------
; PE32+ entry point. Decides between CLI and TUI mode using the ACTUAL terminal
; capability reported by the platform backend, never a guess:
;
;   terr_available() == 1  AND  no CLI-forcing switch  ->  TUI
;   otherwise                                          ->  classic CLI
;
; CLI-forcing switches (keep existing callers working):
;       --cli / -c / --no-tui / --plain
; Any of them forces CLI even on a terminal, which is what scripts and
; automated calls need. Pipes, redirection and non-console handles never take
; the TUI path because terr_available() fails for them.
;
; Platform-neutral work lives elsewhere:
;   cpu_info.asm / features.asm / cpuid.asm  -> detection core (shared)
;   report.asm                               -> CLI report (shared)
;   tui.asm / tui_pages.asm                  -> TUI presentation (shared)
;   win_output.asm / win_term.asm            -> Windows backends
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
extern tc_env_detect_os_win
extern tc_env_detect_hypervisor
extern tc_topo_collect
extern tc_cache_collect
extern tc_hv_collect
extern tc_win_parse_args


extern g_arg_mode
extern tc_report5_caps
extern tc_report6_deep
extern tc_report5_cpuid
extern tc_report5_features
extern tbp_topo_report
extern tc_export_txt
extern tc_export_csv
extern tc_cx_enumerate
extern tc_report_all
extern tc_tui_run

extern tc_win_init
extern tc_out_flush
extern tc_out_exit

extern terr_available

global tc_entry
global g_state
global g_arg_export_path
global g_topology
global g_environ
global g_cpuid_regs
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

section .data
; P6-A: the OS identity and virtualization status are NO LONGER compile-time
; constants. They point into g_environ, which tc_env_detect_* fills at startup
; from real system queries. The previous constants ("Windows 11 x64" and
; "Physical host (no hypervisor-detectable guest)") are gone: the second was a
; false claim on any Windows guest VM.
tc_platform_name: dq  txt_platform_win
tc_env_name:      dq  txt_env_win
g_os_name:        dq  g_environ + ENV_OS_BUF
g_env_name:       dq  g_environ + ENV_VIRT_BUF
g_virt_name:      dq  g_environ + ENV_VIRT_BUF
g_plat_bare:      dq  txt_plat_bare
g_env_bare:       dq  txt_env_bare

txt_platform_win  db  "Platform: Windows x86-64", 0
txt_env_win       db  "Execution Environment: Native Windows", 0
txt_plat_bare      db  "Windows x86-64", 0
txt_env_bare       db  "Native Windows", 0

s_export_path_win db  "tinycpu-report.txt", 0

section .text

; =============================================================================
; ENTRY POINT
; =============================================================================
tc_entry:
        and     rsp, -16
        sub     rsp, 48

        ; Publish platform identity for the shared formatter/pages.
        lea     rax, [txt_platform_win]
        mov     [g_platform_line], rax
        lea     rax, [txt_env_win]
        mov     [g_env_line], rax

        ; Default export target
        lea     rsi, [s_export_path_win]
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

        ; ---- detection must run BEFORE either mode reads the data ---------
        ; The CLI and the TUI both consume g_state, so the pipeline runs once
        ; here. (P4.1 fix: the Windows entry previously entered the TUI with an
        ; all-zero g_state, so every page showed NOT_CHECKED/zeros.)
        call    tc_cpu_query_max_leaves
        call    tc_cpu_read_vendor
        call    tc_cpu_read_brand
        call    tc_cpu_decode_fms
        call    tc_features_detect
        call    tc_cap_build

        ; ---- P6-A environment identification ------------------------------
        ; Runs AFTER detection so it uses the already-queried max leaf for its
        ; CPUID safety gate, and so it cannot perturb the AVX/XGETBV path.
        call    tc_env_detect_os_win
        call    tc_env_detect_hypervisor
        ; ---- P6-B: topology / cache / hypervisor enumeration ----
        call    tc_topo_collect
        call    tc_cache_collect
        call    tc_hv_collect

        ; ---- command-line switches ----------------------------------------
        ; Win64 entry receives no argc/argv, so win_args.asm scans
        ; GetCommandLineW (KERNEL32) to keep the dependency scope unchanged.
        call    tc_win_parse_args


        cmp     dword [g_arg_mode], ARGMODE_REPORT
        je      .view_report

        cmp     dword [g_arg_mode], ARGMODE_CPUID
        je      .view_cpuid
        cmp     dword [g_arg_mode], ARGMODE_FEATURES
        je      .view_features
        cmp     dword [g_arg_mode], ARGMODE_TOPOLOGY
        je      .view_topology
        cmp     dword [g_arg_mode], ARGMODE_EXPORT_TXT
        je      .view_export_txt
        cmp     dword [g_arg_mode], ARGMODE_EXPORT_CSV
        je      .view_export_csv
        cmp     dword [g_arg_mode], ARGMODE_CLI
        je      .cli

        ; ---- mode decision ------------------------------------------------
        ; No forcing switch: real terminal capability decides.
        call    terr_available
        test    eax, eax
        jz      .cli

        ; ---- TUI mode ------------------------------------------------------
        mov     dword [g_tui_state + TUI_MODE], 1
        call    tc_tui_run
        ; tc_tui_run restores the terminal on every path it controls.
        ; If it could not initialise, fall through to CLI below.
        test    eax, eax
        jz      .exit_ok

.cli:
        mov     dword [g_tui_state + TUI_MODE], 0
        call    tc_win_init
        call    tc_report_all
        call    tc_out_flush
        jmp     .exit_ok

; ---- P5 diagnostic views ----------------------------------------------------
; Plain text only: these never enter the TUI and never emit ANSI, so piping and
; redirection stay byte-clean.
.view_report:
        call    tc_win_init
        call    tc_report6_deep
        jmp     .exit_ok

.view_cpuid:
        call    tc_win_init
        call    tc_cx_enumerate
        call    tc_report5_cpuid
        jmp     .exit_ok

.view_features:
        call    tc_win_init
        call    tc_report5_features
        jmp     .exit_ok

; ---- P6-B topology / cache / hypervisor view (additive, plain text) ---------
.view_topology:
        call    tc_win_init
        call    tbp_topo_report
        call    tc_out_flush
        jmp     .exit_ok

; ---- P6-C export views ------------------------------------------------------
; A pure filesystem side effect; the exit status is the export result code
; (0 = written, 1 = already exists, 2 = bad path, 3 = write failure).
.view_export_txt:
        call    tc_win_init
        lea     rcx, [g_arg_export_path]
        call    tc_export_txt
        jmp     .exit_export
.view_export_csv:
        call    tc_win_init
        lea     rcx, [g_arg_export_path]
        call    tc_export_csv
.exit_export:
        mov     ecx, eax
        call    tc_out_exit

.exit_ok:
        xor     ecx, ecx
        call    tc_out_exit
        int3
