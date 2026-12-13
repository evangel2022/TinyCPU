; =============================================================================
; TinyCPU - win_environ.asm
; -----------------------------------------------------------------------------
; Windows OS identity detection. Replaces the P5.2 compile-time constant
; "Windows 11 x64" with an actual query.
;
; WHY RtlGetVersion AND NOT GetVersionExW
;   GetVersionExW (kernel32) is subject to manifest-based version lying: an
;   UNMANIFESTED x64 binary is told 6.2 regardless of the real OS. This program
;   is deliberately CRT-free with no embedded manifest, so GetVersionExW really
;   does return 6.2 here - measured, not assumed.
;   RtlGetVersion (ntdll) is the only reliable API and it needs NO manifest.
;
; DEPENDENCY SCOPE
;   ntdll.dll is NOT added to the import table. It is reached dynamically with
;   GetModuleHandleW + GetProcAddress, both in KERNEL32, so KERNEL32 remains the
;   ONLY imported DLL - the invariant P1-P5.2 established and every test asserts.
;
; MEASURED vs INFERRED
;   MEASURED : major / minor / build from RtlGetVersion.
;   INFERRED : the marketing name ("Windows 10" vs "Windows 11"). Both report
;              major.minor = 10.0 and differ ONLY by build >= 22000. The output
;              text says "(build N)" so the number is always visible next to the
;              inferred name.
;   NOT DONE : no architecture inference. The binary is x86-64 by construction;
;              reporting process architecture as OS architecture would be wrong.
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "capability.inc"
%include "environ.inc"

extern GetModuleHandleW
extern GetProcAddress

global tc_env_detect_os_win

; RTL_OSVERSIONINFOEXW = 284 bytes:
;   dwOSVersionInfoSize 4, dwMajor 4, dwMinor 4, dwBuild 4, dwPlatformId 4,
;   szCSDVersion[128] WCHAR 256, wServicePackMajor 2, wServicePackMinor 2,
;   wSuiteMask 2, wProductType 1, wReserved 1  -> 284
; MEASURED: RtlGetVersion returns STATUS_INFO_LENGTH_MISMATCH (1) unless this
; field is exactly 284. Do not substitute 276 or a rounded-up capacity.
%define RV_SIZE         284
%define RV_ALLOC        320
%define RV_MAJOR        4
%define RV_MINOR        8
%define RV_BUILD        12

section .bss
alignb 16
rv:         resb RV_ALLOC
ntdll_h:    resq 1
rtl_addr:   resq 1

section .text

; -----------------------------------------------------------------------------
; tc_env_detect_os_win : void(void)
;
;   Uses the legacy RTL layout WITHOUT the extended tail: size 284 is required
;   by RtlGetVersion but we only read major/minor/build.
; -----------------------------------------------------------------------------
tc_env_detect_os_win:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 72

        ; Default: UNKNOWN until a probe actually succeeds.
        mov     dword [g_environ + ENV_OS_STATE],     ENVD_UNKNOWN
        mov     dword [g_environ + ENV_KERNEL_STATE], ENVD_UNKNOWN

        ; ---- resolve RtlGetVersion dynamically ----------------------------
        lea     rcx, [s_ntdll]
        call    GetModuleHandleW
        test    rax, rax
        jz      .fail
        mov     [ntdll_h], rax

        mov     rcx, rax
        lea     rdx, [s_rtlgetversion]
        call    GetProcAddress
        test    rax, rax
        jz      .fail
        mov     [rtl_addr], rax

        ; ---- zero and call -------------------------------------------------
        lea     rdi, [rv]
        xor     eax, eax
        mov     ecx, RV_ALLOC
        rep stosb

        mov     dword [rv], RV_SIZE
        lea     rcx, [rv]
        call    qword [rtl_addr]
        test    eax, eax                 ; NTSTATUS: 0 = success
        jnz     .fail

        ; Keep the three values on the STACK. RDI is the copy destination for the
        ; text below, so holding the build in EDI (as an earlier revision did)
        ; silently turned the printed build into a pointer value.
        mov     eax, [rv + RV_MAJOR]
        mov     [rbp-40], eax
        mov     eax, [rv + RV_MINOR]
        mov     [rbp-44], eax
        mov     eax, [rv + RV_BUILD]
        mov     [rbp-48], eax

        ; Sanity: reject obviously impossible values rather than printing them.
        cmp     dword [rbp-40], 5
        jb      .implausible
        cmp     dword [rbp-48], 1000
        jb      .implausible

        ; ---- OS identity text ---------------------------------------------
        lea     rdi, [g_environ + ENV_OS_BUF]
        cmp     dword [rbp-40], 10
        jne     .older
        cmp     dword [rbp-48], 22000
        jb      .win10
        lea     rsi, [s_win11]
        jmp     .name
.win10:
        lea     rsi, [s_win10]
        jmp     .name
.older:
        lea     rsi, [s_win_other]
.name:
        call    env_copy_local
        lea     rsi, [s_build_pre]
        call    env_copy_local
        mov     eax, [rbp-48]
        call    env_putdec
        mov     byte [rdi], ')'
        inc     rdi
        mov     byte [rdi], 0
        mov     dword [g_environ + ENV_OS_STATE], ENVD_DETECTED

        ; ---- kernel/build text: the raw MEASURED numbers -------------------
        lea     rdi, [g_environ + ENV_KERNEL_BUF]
        lea     rsi, [s_nt_pre]
        call    env_copy_local
        mov     eax, [rbp-40]
        call    env_putdec
        mov     byte [rdi], '.'
        inc     rdi
        mov     eax, [rbp-44]
        call    env_putdec
        mov     byte [rdi], '.'
        inc     rdi
        mov     eax, [rbp-48]
        call    env_putdec
        mov     byte [rdi], 0
        mov     dword [g_environ + ENV_KERNEL_STATE], ENVD_DETECTED
        jmp     .done

.implausible:
        mov     dword [g_environ + ENV_OS_STATE], ENVD_UNKNOWN
        lea     rdi, [g_environ + ENV_OS_BUF]
        lea     rsi, [s_implausible]
        call    env_copy_local
        jmp     .done

.fail:
        mov     dword [g_environ + ENV_OS_STATE], ENVD_NOT_DETECTED
        lea     rdi, [g_environ + ENV_OS_BUF]
        lea     rsi, [s_not_detected]
        call    env_copy_local

.done:
        add     rsp, 72
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; --- helpers ---------------------------------------------------------------
env_copy_local:
        mov     al, [rsi]
        test    al, al
        jz      .e
        mov     [rdi], al
        inc     rsi
        inc     rdi
        jmp     env_copy_local
.e:
        ret

; env_putdec : EAX = value -> decimal digits at RDI, RDI advanced
env_putdec:
        push    rbx
        push    rsi
        lea     rsi, [rbp-64]
        xor     ebx, ebx
        mov     ecx, 10
.d:
        xor     edx, edx
        div     ecx
        add     dl, '0'
        mov     [rsi + rbx], dl
        inc     ebx
        test    eax, eax
        jnz     .d
.o:
        dec     ebx
        mov     dl, [rsi + rbx]
        mov     [rdi], dl
        inc     rdi
        test    ebx, ebx
        jnz     .o
        pop     rsi
        pop     rbx
        ret

section .data
; UTF-16LE encoded as raw BYTES. NOTE: `dw 'n',0,'t',0` would emit FOUR separate
; WORDs (not the intended WCHAR sequence) - that mistake made GetModuleHandleW
; fail during bring-up. The db form below is the correct encoding.
s_ntdll          db 'n',0,'t',0,'d',0,'l',0,'l',0,'.',0,'d',0,'l',0,'l',0, 0,0
s_rtlgetversion  db  "RtlGetVersion", 0

s_win11          db  "Windows 11", 0
s_win10          db  "Windows 10", 0
s_win_other      db  "Windows", 0
s_build_pre      db  " (build ", 0
s_nt_pre         db  "NT ", 0
s_not_detected   db  "NOT_DETECTED - RtlGetVersion unavailable", 0
s_implausible    db  "UNKNOWN - version values implausible", 0
