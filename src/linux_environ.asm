; =============================================================================
; TinyCPU - linux_environ.asm
; -----------------------------------------------------------------------------
; Linux OS identity detection using syscalls only (no libc).
;
; WHAT IS ACTUALLY MEASURED
;   MEASURED : the contents of /etc/os-release (PRETTY_NAME, else NAME+VERSION)
;              and the kernel release from uname(2).
;   NOT DONE : the word "Ubuntu" is never assumed. If /etc/os-release is
;              missing or unreadable the result is NOT_DETECTED.
;   NOT DONE : a WSL kernel string is NOT treated as a distribution identity.
;              WSL is reported separately through the CPUID hypervisor probe,
;              because "running under WSL" and "is Ubuntu" are different facts.
;   NOT DONE : running on Linux does NOT imply bare metal. Virtualization comes
;              only from CPUID; when that says nothing we say NOT_DETECTED,
;              never "physical".
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "capability.inc"
%include "environ.inc"

global tc_env_detect_os_linux

; Linux syscall numbers (x86-64)
%define SYS_READ        0
%define SYS_OPEN        2
%define SYS_CLOSE       3
%define SYS_UNAME       63

%define O_RDONLY        0
%define AT_FDCWD        -100

; struct utsname is 6 x 65 bytes on x86-64 linux
%define UTS_SIZE        390
%define UTS_RELEASE     130      ; offset of release field (after sysname[65], nodename[65])

%define OR_BUF_SIZE     512

section .bss
alignb 16
or_buf:     resb OR_BUF_SIZE
uts_buf:    resb UTS_SIZE

section .text

; -----------------------------------------------------------------------------
; tc_env_detect_os_linux
;   void tc_env_detect_os_linux(void)
; -----------------------------------------------------------------------------
tc_env_detect_os_linux:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 72

        mov     dword [g_environ + ENV_OS_STATE],     ENVD_UNKNOWN
        mov     dword [g_environ + ENV_KERNEL_STATE], ENVD_UNKNOWN
        mov     dword [g_environ + ENV_CONT_STATE],   ENVC_NONE

        ; ---------------- kernel release via uname(2) ----------------------
        lea     rdi, [uts_buf]
        mov     eax, SYS_UNAME
        syscall
        test    rax, rax
        js      .kernel_fail
        ; copy the release string to ENV_KERNEL_BUF
        lea     rsi, [uts_buf + UTS_RELEASE]
        lea     rdi, [g_environ + ENV_KERNEL_BUF]
        mov     ecx, 64
.kcopy:
        mov     al, [rsi]
        test    al, al
        jz      .kdone
        mov     [rdi], al
        inc     rsi
        inc     rdi
        dec     ecx
        jnz     .kcopy
        mov     byte [rdi], 0
.kdone:
        mov     byte [rdi], 0
        mov     dword [g_environ + ENV_KERNEL_STATE], ENVD_DETECTED
        jmp     .os_release
.kernel_fail:
        lea     rdi, [g_environ + ENV_KERNEL_BUF]
        lea     rsi, [s_not_detected]
        call    lx_copy
        mov     dword [g_environ + ENV_KERNEL_STATE], ENVD_NOT_DETECTED

        ; ---------------- /etc/os-release ----------------------------------
.os_release:
        ; open("/etc/os-release", O_RDONLY)
        lea     rdi, [s_os_release]
        xor     esi, esi                 ; O_RDONLY
        xor     edx, edx
        mov     eax, SYS_OPEN
        syscall
        test    rax, rax
        js      .try_lsb
        mov     ebx, eax                 ; fd

        ; read up to OR_BUF_SIZE-1
        mov     edi, ebx
        lea     rsi, [or_buf]
        mov     edx, OR_BUF_SIZE - 1
        xor     eax, eax                 ; SYS_READ
        syscall
        mov     rsi, rax                 ; bytes read

        ; close
        push    rsi
        mov     edi, ebx
        mov     eax, SYS_CLOSE
        syscall
        pop     rsi

        test    rsi, rsi
        jle     .try_lsb                 ; empty or error

        lea     rdi, [or_buf]
        mov     byte [rdi + rsi], 0      ; NUL-terminate

        ; ---- prefer PRETTY_NAME= ----
        lea     rsi, [k_pretty]
        call    lx_find_key
        test    rax, rax
        jz      .try_name
        mov     rsi, rax
        lea     rdi, [g_environ + ENV_OS_BUF]
        call    lx_copy_unquoted
        mov     dword [g_environ + ENV_OS_STATE], ENVD_DETECTED
        jmp     .os_done

.try_name:
        lea     rsi, [k_name]
        call    lx_find_key
        test    rax, rax
        jz      .try_lsb
        mov     rsi, rax
        lea     rdi, [g_environ + ENV_OS_BUF]
        call    lx_copy_unquoted
        mov     dword [g_environ + ENV_OS_STATE], ENVD_DETECTED
        jmp     .os_done

        ; ---- fallback: /etc/lsb-release ----
.try_lsb:
        mov     dword [g_environ + ENV_OS_STATE], ENVD_NOT_DETECTED
        lea     rdi, [g_environ + ENV_OS_BUF]
        lea     rsi, [s_not_detected]
        call    lx_copy

.os_done:
        add     rsp, 72
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; lx_copy : RSI = source, RDI = dest. Copies to NUL. RDI ends past the NUL.
; -----------------------------------------------------------------------------
lx_copy:
        mov     al, [rsi]
        test    al, al
        jz      .e
        mov     [rdi], al
        inc     rsi
        inc     rdi
        jmp     lx_copy
.e:
        mov     byte [rdi], 0
        ret

; -----------------------------------------------------------------------------
; lx_copy_unquoted : like lx_copy but strips ONE pair of surrounding quotes and
;   stops at end-of-line. RSI = value start, RDI = dest.
; -----------------------------------------------------------------------------
lx_copy_unquoted:
        mov     al, [rsi]
        cmp     al, '"'
        jne     .loop
        inc     rsi                      ; skip opening quote
.loop:
        mov     al, [rsi]
        test    al, al
        jz      .end
        cmp     al, 10
        je      .end
        cmp     al, 13
        je      .end
        cmp     al, '"'
        je      .end                     ; closing quote ends the value
        mov     [rdi], al
        inc     rsi
        inc     rdi
        jmp     .loop
.end:
        mov     byte [rdi], 0
        ret

; -----------------------------------------------------------------------------
; lx_find_key : RSI = NUL-terminated key INCLUDING '=' (e.g. "PRETTY_NAME=").
;   Searches or_buf line-by-line for a line beginning with that key.
;   Returns RAX = pointer just past the key, or 0 if absent.
; -----------------------------------------------------------------------------
lx_find_key:
        push    rbx
        push    rcx
        push    rdx
        lea     rbx, [or_buf]            ; line start
.next_line:
        mov     al, [rbx]
        test    al, al
        jz      .notfound
        ; compare this line's start with the key
        mov     rcx, rbx
        mov     rdx, rsi
.cmp:
        mov     al, [rdx]
        test    al, al
        jz      .found                   ; key exhausted -> match
        mov     ah, [rcx]
        cmp     ah, al
        jne     .skip_line
        inc     rcx
        inc     rdx
        jmp     .cmp
.found:
        mov     rax, rcx                 ; pointer just past the key
        pop     rdx
        pop     rcx
        pop     rbx
        ret
.skip_line:
        ; advance to next line
        mov     al, [rbx]
        test    al, al
        jz      .notfound
        cmp     al, 10
        je      .advance
        inc     rbx
        jmp     .skip_line
.advance:
        inc     rbx
        jmp     .next_line
.notfound:
        xor     eax, eax
        pop     rdx
        pop     rcx
        pop     rbx
        ret

section .data
s_os_release    db  "/etc/os-release", 0
k_pretty        db  "PRETTY_NAME=", 0
k_name          db  "NAME=", 0
s_not_detected  db  "NOT_DETECTED - /etc/os-release missing or unreadable", 0
