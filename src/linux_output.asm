; =============================================================================
; TinyCPU - linux_output.asm
; -----------------------------------------------------------------------------
; Linux x86-64 output backend.
;
; Uses raw Linux syscalls only. No libc, no CRT, no dynamic linker.
;
; Syscall ABI (x86-64 System V):
;     syscall number -> RAX
;     arg1 -> RDI, arg2 -> RSI, arg3 -> RDX, arg4 -> R10, arg5 -> R8, arg6 -> R9
;     result -> RAX (negative errno in [-4095, -1] on failure)
;     clobbers RCX and R11; all other registers preserved by the kernel.
;
; Syscalls implemented:
;     sys_write = 1   (RAX=1, RDI=fd, RSI=buf, RDX=count)
;     sys_exit  = 60  (RAX=60, RDI=status)
;
; Robustness requirements handled here:
;   * sys_write may perform a PARTIAL write. We loop until the whole buffer is
;     written, advancing the pointer and subtracting the remaining count.
;   * sys_write may be interrupted (EINTR, -4). We retry in that case.
;   * A hard error (e.g. EPIPE = -32) stops the loop and returns an error
;     marker so the caller can choose a non-zero exit code.
;   * fsync is NOT called: stdout is a terminal/pipe; the kernel flushes on
;     exit. There is no libc stdio buffer to flush.
; =============================================================================

bits 64
default rel

global tc_out_puts
global tc_out_flush
global tc_out_exit

%define SYS_WRITE           1
%define SYS_EXIT            60
%define STDOUT_FD           1

%define EINTR               4               ; -EINTR
%define EPIPE               32              ; -EPIPE

section .bss
    write_err:      resd    1               ; 1 if a write failed unrecoverably

; P6-C export capture seam (defined in export6.asm)
extern g_export_sink
extern tc_export_sink_put

section .text

; -----------------------------------------------------------------------------
; tc_out_puts
;   Emit a NUL-terminated ASCII string to stdout (fd 1).
;
; Signature (System V AMD64):  void tc_out_puts(const char *s)   [RDI = s]
;
; REGISTER HAZARD (the reason this function is written the way it is):
;   The x86-64 `syscall` instruction DESTROYS RCX and R11 - the kernel uses
;   both to save the return RIP and RFLAGS. Any value kept in RCX or R11
;   across a syscall is silently lost. An early implementation of this
;   function kept the "bytes remaining" counter in R11; after the first
;   syscall it decayed to garbage, so the routine wrote 3-byte fragments
;   from wrong offsets and eventually hit an unmapped address (SIGSEGV).
;   The remaining count therefore lives in RBX, which the kernel preserves
;   and which this function saves/restores itself per the System V ABI.
;
; Other registers across the syscall:
;   RAX = syscall number in / result out
;   RDI = fd (argument 1)      - preserved by the kernel
;   RSI = buffer (argument 2)  - preserved by the kernel
;   RDX = count  (argument 3)  - preserved by the kernel
;   RCX, R11                   - DESTROYED, never relied upon
; -----------------------------------------------------------------------------
; -----------------------------------------------------------------------------
; REGISTER-CONVENTION ADAPTER  (important - read before changing)
;
; The shared formatter (report.asm) was extracted from the Windows P1 code and
; therefore passes its arguments in the Microsoft x64 registers:
;
;       tc_report_all / line_*  ->  call tc_out_puts with the string in RCX
;
; On Linux the natural convention is System V, where the first argument is in
; RDI. Rather than fork the shared formatter (which would mean maintaining two
; copies of the report logic and risking divergence), the Linux backend accepts
; the argument in RCX - exactly what the caller sets - and moves it into RSI
; itself. Everything downstream is pure Linux/System V.
;
; This is deliberately documented because the first Linux build crashed with
; SIGSEGV precisely here: the routine read RDI, which the Win64-style caller
; had never set, and dereferenced garbage.
;
; Contract:  void tc_out_puts(const char *s)   with  RCX = s
; Preserves: RBX, RBP, R12-R15 (System V callee-saved).
; Clobbers : RAX, RCX, RDX, RSI, RDI, R11 (all caller-saved / syscall-used).
; -----------------------------------------------------------------------------
tc_out_puts:
        ; P6-C export capture (same contract as the Windows backend).
        cmp     dword [g_export_sink], 0
        je      .no_sink_hook
        ; tail-call: tc_export_sink_put returns straight to our caller
        jmp     tc_export_sink_put
.no_sink_hook:
        push    rbx                     ; RBX is callee-saved: preserve it

        ; RCX = string pointer as supplied by the shared formatter.
        ; Measure the length so an explicit byte count can be passed.
        mov     rsi, rcx                ; RSI = buffer start
        xor     ebx, ebx                ; RBX = length accumulator
.len_loop:
        cmp     byte [rsi + rbx], 0
        je      .len_done
        inc     rbx
        jmp     .len_loop
.len_done:
        test    rbx, rbx
        jz      .done                   ; empty string: nothing to write

        mov     rdi, STDOUT_FD          ; RDI = fd 1
.write_loop:
        mov     rdx, rbx                ; RDX = bytes still to write
        mov     eax, SYS_WRITE
        syscall                         ; kernel clobbers RCX and R11 only

        test    rax, rax
        js      .write_error            ; RAX negative => -errno

        ; A zero return would spin forever; treat it as "done".
        jz      .done

        ; Advance the buffer and shrink the remaining count.
        add     rsi, rax
        sub     rbx, rax
        jnz     .write_loop             ; loop until fully written
.done:
        pop     rbx
        ret

.write_error:
        ; RAX = -errno. EINTR (-4) is transient: retry the same write.
        cmp     rax, -EINTR
        je      .write_loop

        ; Any other error (EPIPE, EBADF, ENOSPC, ...): record it and stop.
        ; We cannot report it on the same channel that just failed; the
        ; process exit code carries the failure instead.
        mov     dword [write_err], 1
        pop     rbx
        ret

; -----------------------------------------------------------------------------
; tc_out_flush
;   No-op: there is no userspace buffering and no stdio to flush.
;   Every putc/puts goes straight to sys_write.
; -----------------------------------------------------------------------------
tc_out_flush:
        ret

; -----------------------------------------------------------------------------
; tc_out_exit
;   Terminate the process via sys_exit.
;
; Signature (System V AMD64): void tc_out_exit(int code)   [RDI = code]
; Does not return.
;
; If an earlier write failed unrecoverably, the exit status is forced to 1 so
; the failure is observable by the shell, even if the caller passed 0.
; -----------------------------------------------------------------------------
tc_out_exit:
        cmp     dword [write_err], 0
        je      .exit
        mov     edi, 1                  ; output failure overrides the status
.exit:
        and     edi, 0xFF               ; sys_exit uses the low 8 bits
        mov     eax, SYS_EXIT
        syscall
        ud2                             ; never reached
