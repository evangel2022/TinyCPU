# TinyCPU — P3 Build Report (Linux x86-64)

**Task:** TINYCPU-P3-LINUX-MVP-001
**Date:** 2026-12-12
**Artifact:** `dist/linux-x86_64/tinycpu`
**SHA256:** `6639EDFFC191DC8CFAE1E15A8B563B8D26B8EEA5E5D5AD716057A25734A11690`
**Size:** 14,824 bytes

Marker key: **[FACT]** executed and verified · **[ASSUMPTION]** reasoned ·
**[NOT_VERIFIED]** out of scope.

Full log: [`BUILD-LOG.txt`](BUILD-LOG.txt)

---

## 1. Result

**[FACT] BUILD SUCCESS.** The build is byte-for-byte reproducible: re-linking
the same objects produced an identical SHA256 (`6639edff…1690`) on repeat runs.
`--build-id=none` and the absence of a link timestamp make this possible.

## 2. Toolchain

| Component | Version | Path | Marker |
|---|---|---|---|
| NASM | **2.14.02** | `/usr/bin/nasm` | [FACT] |
| GNU ld | **2.34** | `/usr/bin/ld` | [FACT] |
| Kernel | 6.18.58.1-microsoft-standard-WSL2 | — | [FACT] |
| Arch | x86_64 | — | [FACT] |
| Build filesystem | native ext4 (`/dev/sdd`), **not** `/mnt/e` | — | [FACT] |

## 3. Build location decision

**[FACT]** The build runs in `/home/user/TinyCPU-P3/`, on the native ext4 root
filesystem, as the P2 audit recommended. `/mnt/e` is a 9p `drvfs` mount without
the `metadata` option, so Unix permission and ownership bits are not persisted
there — unsuitable for producing a Linux executable.

**[FACT]** Sources are copied from the Windows project into
`/home/user/TinyCPU-P3/src/`, assembled there, and only the finished artifact is
copied back to `E:\AI-Apps\TinyCPU\dist\linux-x86_64\`. This satisfies the
P3 requirement that Linux assembly and linking must not happen on `/mnt/e`.

## 4. Exact commands

### 4.1 Assemble (per module)

```text
nasm -f elf64 -I src/ -o obj/<module>.o src/<module>.asm
```

Modules compiled for the Linux link:

```text
cpuid  cpu_info  features  report  linux_output  linux_main
```

`win_output.asm` and `main.asm` are **excluded by construction** — the build
script never stages them.

### 4.2 Link

```text
ld -m elf_x86_64 -static -nostdlib --build-id=none -e _start \
   -o out/tinycpu \
   obj/cpuid.o obj/cpu_info.o obj/features.o obj/report.o \
   obj/linux_output.o obj/linux_main.o
```

Linker flag rationale — each flag is deliberate, none is a size trick:

| Flag | Purpose |
|---|---|
| `-m elf_x86_64` | select the x86-64 ELF emulation explicitly |
| `-static` | no dynamic linking; fully self-contained image |
| `-nostdlib` | do **not** link libc / crt files |
| `-e _start` | entry point is the assembly `_start` symbol |
| `--build-id=none` | deterministic output (no build-id hash to vary) |

**[FACT]** No `-s`/`--strip-all`, no `-z noseparate-code`, and no other
aggressive size flags were used. The taskbook warned against unverified
dangerous link flags; only standard, well-understood flags appear here.

## 5. Build output

```text
-- Step 1: NASM assemble (elf64) --
  OK  cpuid.o          656 bytes
  OK  cpu_info.o       2752 bytes
  OK  features.o       4976 bytes
  OK  report.o         7024 bytes
  OK  linux_output.o   1296 bytes
  OK  linux_main.o     1824 bytes

-- Step 2: link static ELF64 (no libc) --
  OK  tinycpu  (14824 bytes)
  SHA256: 6639edffc191dc8cfae1e15a8b563b8d26b8eea5e5d5ad716057a25734a11690

-- Step 3: ELF structure verification --
  file: ELF 64-bit LSB executable, x86-64, version 1 (SYSV),
        statically linked, not stripped
  Class          : ELF64
  Type           : EXEC
  Machine        : Advanced Micro Devices X86-64
  Entry point    : 0x401bd0
  INTERP segment : none
  Dynamic section: none

-- Step 4: publish to dist/linux-x86_64/tinycpu --
  published, 14824 bytes
```

## 6. Defects found during the Linux build (real, recorded)

These were genuine failures observed while bringing up the Linux target. They
are documented because they changed the code.

### 6.1 NASM 2.14 rejects implicit operand size — link-time blocker [FACT]

```text
features.asm:310: error: operation size not specified
features.asm:321: error: operation size not specified
```

NASM 3.02 (Windows) infers the size of `mov [mem], imm`; NASM 2.14.02 requires
it. Fixed by adding `dword` to two stores of `TC_F_AVX2_HW`. Semantics
unchanged. A project-wide scan found no other occurrence.

### 6.2 `syscall` destroys R11 — first runtime crash (SIGSEGV) [FACT]

The first Linux binary built and linked cleanly but crashed on execution:

```text
Segmentation fault (core dumped)     exit code 139
```

`strace` showed 3-byte writes from wrong offsets, then `EFAULT`:

```text
write(1, "6", 16) = 1
write(1, "381", 3381) = 3
write(1, 0x7ffcf1393000, 3) = -1 EFAULT (Bad address)
--- SIGSEGV ---
```

**Cause:** the *x86-64 `syscall` instruction destroys RCX and R11* (the kernel
uses them to save return RIP and RFLAGS). The output routine kept the
"bytes remaining" counter in **R11**, so it decayed to garbage after the first
write and the pointer walked into unmapped memory.

**Fix:** keep the counter in RBX (callee-saved and preserved by the kernel),
save/restore it per the System V ABI, and reload RDX each iteration.

### 6.3 Register-convention mismatch RCX vs RDI — second runtime crash [FACT]

**Cause:** the shared formatter was extracted from Win64 code and passes the
string pointer in **RCX**. The Linux backend was first written for the System V
convention, reading **RDI** — which the caller never set. `line_emit` did
`lea rcx, [linebuf]; call tc_out_puts`, so `tc_out_puts` dereferenced garbage.

**Fix:** rather than forking the shared formatter (which would mean maintaining
two copies of the report logic and risking divergence), the Linux backend now
accepts the pointer in **RCX**, exactly as the caller supplies it, and adapts
internally. The decision and the hazard are documented in `linux_output.asm`.

**[FACT]** Both defects were caught by actually running the program. Neither
would have been visible from a successful link alone.

## 7. Acceptance checklist (§6.B adjacent build criteria)

| Criterion | Status |
|---|---|
| NASM assembles for `elf64` | **[FACT] PASS** — 6/6 objects |
| GNU ld links a static ELF64 | **[FACT] PASS** |
| Build performed on native ext4 | **[FACT] PASS** — `/home/user/TinyCPU-P3` |
| Windows-only modules excluded | **[FACT] PASS** — not staged |
| Reproducible output | **[FACT] PASS** — identical SHA256 on re-link |
| No unverified/dangerous link flags | **[FACT] PASS** — see §4.2 |

## 8. Limitations

- **[NOT_VERIFIED]** Build not exercised on a Linux distribution other than
  Ubuntu 20.04 (glibc-independent, but `ld`/`nasm` versions differ elsewhere).
- **[NOT_VERIFIED]** Not built for non-x86-64 architectures.
- **[ASSUMPTION]** NASM 2.14.02 is old (2018). It works, but the shared core is
  constrained to its syntax. Any future use of newer NASM features would break
  the Linux build until NASM is upgraded (out of scope; would need authorization).
