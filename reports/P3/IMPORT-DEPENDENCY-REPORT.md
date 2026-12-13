# TinyCPU — P3 Import / Dependency Report (Linux)

**Task:** TINYCPU-P3-LINUX-MVP-001
**Artifact:** `dist/linux-x86_64/tinycpu`
**SHA256:** `6639EDFFC191DC8CFAE1E15A8B563B8D26B8EEA5E5D5AD716057A25734A11690`

Marker key: **[FACT]** executed and verified · **[NOT_VERIFIED]** out of scope.

Raw evidence: [`IMPORT-DEPENDENCY-REPORT.txt`](IMPORT-DEPENDENCY-REPORT.txt)

---

## 1. Verdict

**[FACT] PASS — the executable has no libc, no C Runtime, no dynamic linker
and no shared library dependency of any kind.**

This is established from the **bytes of the final ELF file** and from a live
`strace` of the running process — not from the fact that the source contains no
C calls.

## 2. Evidence, one check at a time

### 2.1 No dynamic section

**[FACT]**

```text
$ readelf -d dist/linux-x86_64/tinycpu
There is no dynamic section in this file.
```

A dynamic section is where `DT_NEEDED` (the "please load this .so" list) lives.
Its complete absence means there is nothing for the dynamic loader to resolve.

**⇒ No `libc.so.6`. No `libm`. No `libpthread`. No shared object at all.**

### 2.2 No dynamic interpreter

**[FACT]**

```text
$ readelf -l dist/linux-x86_64/tinycpu | grep INTERP
(no output)
```

There is no `PT_INTERP` program header. In a dynamically linked ELF this header
names `/lib64/ld-linux-x86-64.so.2`, which the kernel launches to perform
linking before transferring control. Its absence means the kernel maps this
image and jumps straight to `e_entry`.

**⇒ No dynamic linker is used at all.**

### 2.3 No undefined symbols

**[FACT]**

```text
$ nm -u dist/linux-x86_64/tinycpu
(no output)
```

An undefined symbol is an import — the linker's record that "this address will
be supplied by another module at load time". There are none.

**⇒ The binary imports nothing from anyone.**

### 2.4 No relocations

**[FACT]**

```text
$ readelf -r dist/linux-x86_64/tinycpu
There are no relocations in this file.
```

No load-time fixups are required. Combined with `Type: EXEC` (not `DYN`), this
is a fully position-fixed static image.

### 2.5 Only `write` and `exit` at runtime

**[FACT]** Live syscall trace of the actual program:

```text
write(1, "TinyCPU v0.1.0-dev\n", 19)
write(1, "Platform: Linux x86-64\n", 23)
write(1, "Execution Environment: WSL2\n", 28)
write(1, "\n", 1)
write(1, "CPU Vendor: GenuineIntel\n", 25)
...
write(1, "BMI2: SUPPORTED\n", 16)
exit_group(0)
```

**⇒ Output is produced entirely by `write(2)` on fd 1; termination by
`exit_group(2)`.** There is no `printf`, `puts`, `fwrite`, `fflush` or any libc
I/O path — those would appear as additional syscalls and as libc symbols in the
image.

### 2.6 No libc / no C Runtime banner

**[FACT]** Complete absence of:

| Symbol family | Present? |
|---|---|
| `printf`, `puts`, `putchar`, `fwrite`, `write` (libc wrapper) | **No** |
| `malloc`, `free`, `calloc`, `realloc` | **No** |
| `__libc_start_main`, `__libc_csu_init`, `_init`, `_fini` | **No** |
| `memcpy`, `strlen`, `strcpy`, `memset` | **No** |
| `errno`, `__errno_location` | **No** |
| `crt1.o`, `crti.o`, `crtn.o`, `libc_nonshared.a` | **Not linked** (`-nostdlib`) |

## 3. How output and exit are actually implemented

**[FACT]** Both are raw syscalls in `src/linux_output.asm`:

```nasm
; output
mov     rdi, 1                  ; fd = stdout
mov     rsi, <buffer>           ; pointer
mov     rdx, <length>           ; byte count
mov     eax, 1                  ; __NR_write
syscall

; exit
mov     edi, <status>           ; exit code
mov     eax, 60                 ; __NR_exit
syscall
```

**[FACT] Robustness actually implemented and tested:**

| Concern | Handling | Test evidence |
|---|---|---|
| Partial write | loop until all bytes written, advancing pointer | [FACT] correct full output |
| `EINTR` | retried (`cmp rax, -4`) | [ASSUMPTION] not forced in test |
| Hard write error (`EPIPE`, `ENOSPC`, `EBADF`) | recorded; forces exit status 1 | **[FACT] T11: stdout→`/dev/full` ⇒ exit code 1** |
| Zero-length write | treated as done (no spin) | [ASSUMPTION] not forced |
| `syscall` clobbering RCX/R11 | counter kept in RBX, never in RCX/R11 | [FACT] see BUILD-REPORT §6.2 |

## 4. Platform separation

**[FACT]** The Linux image contains **no** Windows symbols:

```text
$ nm dist/linux-x86_64/tinycpu | grep -iE 'tc_win_|GetStdHandle|WriteConsoleW|ExitProcess'
(no output)
```

Present Linux backend symbols:

```text
0000000000401b60 T tc_out_puts
0000000000401ba8 T tc_out_flush
0000000000401ba9 T tc_out_exit
```

**⇒ Windows API code did not enter the Linux final link.** The Linux build
script never stages `win_output.asm` or `main.asm`; this is enforced
structurally, and confirmed here from the artifact.

## 5. Limitations

- **[NOT_VERIFIED]** Behaviour when stdout is a closed descriptor at startup
  (not exercised).
- **[NOT_VERIFIED]** Behaviour under `SIGPIPE` from a reader that exits early
  (the code handles the resulting `EPIPE` error path, but the signal
  interaction was not specifically tested).
- **[ASSUMPTION]** The `EINTR` retry path is correct by inspection; forcing a
  mid-write signal was not attempted.
