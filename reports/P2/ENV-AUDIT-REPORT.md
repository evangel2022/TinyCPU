# TinyCPU — P2 Linux / WSL2 Environment Audit Report

**Task:** TINYCPU-P2-LINUX-ENV-AUDIT-001
**Date:** 2026-12-12
**Engine:** DeepSeek Harness (DSH)
**Project:** `E:\AI-Apps\TinyCPU`
**Audit type:** READ-ONLY environment audit
**Verdict:** **PASS_WITH_RESERVATIONS**

Marker key: **[FACT]** command executed and result observed ·
**[ASSUMPTION]** inferred from environment, not directly proven ·
**[NOT_VERIFIED]** not executed in this stage by design.

Full evidence: [`WINDOWS-WSL-INFO.txt`](WINDOWS-WSL-INFO.txt) ·
[`LINUX-SYSTEM-INFO.txt`](LINUX-SYSTEM-INFO.txt) ·
[`TOOLCHAIN-INFO.txt`](TOOLCHAIN-INFO.txt) · [`CPU-INFO.txt`](CPU-INFO.txt) ·
[`COMMAND-LOG.txt`](COMMAND-LOG.txt) · [`SHA256SUMS.txt`](SHA256SUMS.txt)

---

## 1. Executive Summary

**[FACT]** The Ubuntu-20.04 WSL2 environment is **suitable for TinyCPU Linux
development**. It boots normally, runs the x86-64 Linux kernel, and already has
the exact toolchain TinyCPU needs: **NASM 2.14.02 with confirmed `elf64` output**
and **GNU Binutils 2.34** (`ld`, `as`, `objdump`, `readelf`, `ar`, `nm`,
`strip`), plus `file` 5.38 and Python 3.8.10 for the auxiliary test driver.

**[FACT]** Nothing needs to be installed for a TinyCPU Linux build. No package
manager command was run, nothing was added or upgraded.

**[FACT]** The current user is `user`, UID 1000, **not root**, with a writable
home directory at `/home/user` on a native `ext4` root filesystem — which is
the correct place to run a Linux build.

**Key reservations:**

1. **[FACT] `/mnt/e` is a 9p `drvfs` mount without the `metadata` option.** Every
   file there appears as `0777`, and ownership/executable bits are not
   persisted. The Linux build should therefore **not** be run with its outputs
   placed directly on `E:\AI-Apps\TinyCPU` under WSL; the project should be
   staged or built under `/home/user` and the artifacts copied back, or the
   implications accepted explicitly.
2. **[NOT_VERIFIED] Zero build test was performed**, exactly as the taskbook
   requires. Tool *presence* is proven; that NASM→ELF64→`ld`→runnable-binary
   actually works end-to-end is **not** proven and is explicitly deferred.
3. **[ASSUMPTION] OSXSAVE cannot be read from `/proc/cpuinfo`.** The Linux
   kernel does not publish `CPUID.1:ECX[27]` as a separate flag. TinyCPU must —
   and will — read the CPUID bit directly, exactly as the Windows build does.
4. **[NOT_VERIFIED]** The WSL kernel headers present on this system are a stub
   (no full kernel source), so the kernel's flag-name table could not be
   cited from source on this host.

---

## 2. WSL Status

| Item | Value | Marker |
|---|---|---|
| Windows | Windows 11 Enterprise, build 26300, x64 | [FACT] |
| WSL version | **3.0.5.0** | [FACT] |
| WSL kernel (from Windows) | 6.18.58.1-1 | [FACT] |
| WSLg | 1.0.79 | [FACT] |
| Ubuntu-20.04 registered | **Yes** | [FACT] |
| Ubuntu-20.04 version | **2 (WSL2)** | [FACT] |
| Default UID | 1000 | [FACT] |
| State before audit | Stopped | [FACT] |
| State after authorized start | **Running** | [FACT] |
| Boot probe result | `BOOT_OK`, exit 0 | [FACT] |
| `.wslconfig` | exists, `[wsl2] networkingMode=mirrored` — **read only, not modified** | [FACT] |
| WSL1 | not supported on this machine (from earlier P1 audit) | [FACT] |

**[FACT]** The distro was started with a plain `wsl -d Ubuntu-20.04 --exec ...`
invocation. No configuration was changed to enable it.

## 3. Linux System

| Item | Value | Marker |
|---|---|---|
| `uname -a` | `Linux DESKTOP-93AG06F 6.18.58.1-microsoft-standard-WSL2 #1 SMP PREEMPT_DYNAMIC Tue Oct 27 00:24:11 UTC 2026 x86_64 x86_64 x86_64 GNU/Linux` | [FACT] |
| `uname -m` | **x86_64** | [FACT] |
| Kernel | 6.18.58.1-microsoft-standard-WSL2 | [FACT] |
| Distribution | **Ubuntu 20.04.6 LTS (Focal Fossa)** | [FACT] |
| `ID` / codename | `ubuntu` / `focal` | [FACT] |
| User | `user`, UID 1000, GID 1001 | [FACT] |
| Groups | `sudo`, `docker`, `adm`, `video`, `plugdev`, … | [FACT] |
| Working directory | `/mnt/e/AI-Apps/TinyCPU` (Windows drive visible) | [FACT] |
| Root filesystem | `/dev/sdd` on `/` — `ext4`, 1007 G total, 825 G available | [FACT] |
| Memory | 15 GiB total, 4 GiB swap | [FACT] |
| Stack limit | 8192 KB | [FACT] |
| `/etc/wsl.conf` | absent (defaults in effect) | [FACT] |
| Hypervisor | Microsoft (WSL2 VM), virtualization type "full" | [FACT] |

## 4. Assembler — NASM

| Property | Value | Marker |
|---|---|---|
| Present | **YES** | [FACT] |
| Path | `/usr/bin/nasm` | [FACT] |
| Version | **NASM version 2.14.02** | [FACT] |
| Architecture support | x86-64 assembly, `-f elf64` | [FACT] |
| **ELF64 output** | **SUPPORTED** — `-hf` lists `elf64  ELF64 (x86_64) object files (e.g. Linux)` | [FACT] |
| Other relevant formats | `elf32`, `elfx32`, `bin`, `win64`, `win32`, `macho64`, `aout` | [FACT] |
| Build test executed | **NO** — not authorized at this stage | [NOT_VERIFIED] |

**[FACT] Version note and reservation.** Ubuntu 20.04 ships NASM **2.14.02**
(2018), while the Windows side uses NASM **3.02**. Both support `elf64`. The
2.14 line is older and has a different preprocessor/warning surface from 3.02;
a shared source tree that uses newer NASM 3.x syntax or macros could fail to
assemble under 2.14.02. This is a real portability consideration for the shared
core and is recorded as a reservation, not a blocker — no source has been
written yet, so the constraint can be designed for from the start (restrict the
shared core to NASM 2.14-compatible syntax, or upgrade NASM later with explicit
authorization).

## 5. ELF64 and Linker Status

| Property | Value | Marker |
|---|---|---|
| ELF64 support overall | **Confirmed via multiple independent means** | [FACT] |
| `readelf` recognises ELF64 x86-64 | demonstrated on `/bin/sh`: `Class: ELF64`, `Machine: Advanced Micro Devices X86-64` | [FACT] |
| `as` target | x86_64 | [FACT] |
| `ld` emulations | `elf_x86_64`, `elf32_x86_64`, `elf_i386`, `i386pep`, `i386pe`, … | [FACT] |
| Linker for TinyCPU | GNU `ld` 2.34, emulation `elf_x86_64` | [FACT] |
| Static / no-libc linking feasible | GNU ld supports `-static` and `-nodefaultlibs`-style bare linking | [ASSUMPTION] — not exercised |
| Build test executed | **NO** | [NOT_VERIFIED] |

## 6. Toolchain Inventory

Every entry below records: existence, full version, path, target-arch support,
and whether a build test was actually run.

| Tool | Exists | Version | Path | Target arch | Build test |
|---|---|---|---|---|---|
| nasm | **YES** | NASM 2.14.02 | `/usr/bin/nasm` | x86-64, elf64 ✓ | **[NOT_VERIFIED]** none run |
| ld | **YES** | GNU ld (Binutils for Ubuntu) 2.34 | `/usr/bin/ld` | elf_x86_64 ✓ | **[NOT_VERIFIED]** none run |
| as | **YES** | GNU assembler 2.34 | `/usr/bin/as` | x86-64 ✓ | **[NOT_VERIFIED]** none run |
| objdump | **YES** | GNU objdump 2.34 | `/usr/bin/objdump` | x86-64 ✓ | **[NOT_VERIFIED]** none run |
| readelf | **YES** | GNU readelf 2.34 | `/usr/bin/readelf` | x86-64 ✓ (observed on /bin/sh) | n/a (inspection tool) |
| file | **YES** | file-5.38 | `/usr/bin/file` | recognises ELF64 | n/a (inspection tool) |
| ar | **YES** | GNU ar 2.34 | `/usr/bin/ar` | x86-64 | **[NOT_VERIFIED]** |
| nm | **YES** | GNU nm 2.34 | `/usr/bin/nm` | x86-64 | **[NOT_VERIFIED]** |
| strip | **YES** | GNU strip 2.34 | `/usr/bin/strip` | x86-64 | **[NOT_VERIFIED]** |
| gcc | **YES** | gcc (Ubuntu 9.4.0-1ubuntu1~20.04.2) 9.4.0 | `/usr/bin/gcc` | x86-64 | **[NOT_VERIFIED]** — present only, **never used** |
| g++ | **YES** | 9.4.0 | `/usr/bin/g++` | x86-64 | **[NOT_VERIFIED]** — **never used** |
| clang | **NO** | — | — | — | n/a |
| clang++ | **NO** | — | — | — | n/a |
| ld.lld | **NO** | — | — | — | n/a |
| lld | **NO** | — | — | — | n/a |
| make | **YES** | GNU Make 4.2.1 | `/usr/bin/make` | n/a | **[NOT_VERIFIED]** |
| cmake | **NO** | — | — | — | n/a |
| pkg-config | **YES** | 0.29.1 | `/usr/bin/pkg-config` | n/a | not needed |
| gdb | **NO** | — | — | — | n/a |
| strace | **YES** | 5.5 | `/usr/bin/strace` | x86-64 | **[NOT_VERIFIED]** |
| ltrace | **YES** | 0.7.3 | `/usr/bin/ltrace` | x86-64 | **[NOT_VERIFIED]** |
| python3 | **YES** | **Python 3.8.10** | `/usr/bin/python3` | x86_64, 64-bit; **runs** | n/a (test driver) |
| sha256sum | **YES** | coreutils | `/usr/bin/sha256sum` | verified functional | n/a |
| bash | **YES** | 5.0.17(1)-release | `/usr/bin/bash` | n/a | n/a |
| sh → dash | **YES** | dash | `/bin/sh` → `/usr/bin/dash` | n/a | n/a |
| python (no 3 suffix) | **NO** | — | — | — | n/a |

**[FACT] Important clarification.** `gcc` and `g++` exist. They are **not**
part of the TinyCPU build path and were **not** invoked. Their presence is
recorded only because the taskbook asked whether they exist. TinyCPU remains
pure assembly with no C/C++ and no C Runtime on either platform.

## 7. Python and Auxiliary Environment

| Item | Value | Marker |
|---|---|---|
| Python 3 version | **3.8.10** | [FACT] |
| Runs correctly | Yes — `sys.version 3.8.10`, `platform.machine() x86_64`, `architecture 64bit` | [FACT] |
| SHA-256 tool | `sha256sum` present; `printf abc \| sha256sum` → `ba7816bf…15ad` (matches the known SHA-256 of "abc") | [FACT] |
| Shell | bash 5.0.17; `/bin/sh` is dash | [FACT] |
| Role | Python is permitted **only** as a future auxiliary test driver | [FACT] |

**[ASSUMPTION]** A Python-based Linux test driver would parallel the Windows
`tests/cpuid_oracle.py`, but note the version gap: Linux has **3.8.10**,
Windows has **3.14.4**. Any shared test driver must stay within Python 3.8
syntax and library availability.

## 8. Linux Syscall Development Conditions

| Condition | Result | Marker |
|---|---|---|
| x86-64 architecture | **x86_64** confirmed by `uname -m`, `lscpu`, `getconf LONG_BIT=64` | [FACT] |
| ELF64 execution environment | Kernel runs ELF64 x86-64 binaries (`/bin/sh` is ELF64 x86-64) | [FACT] |
| Linux syscall ABI applicability | Standard x86-64 Linux syscall ABI (`syscall` instruction, RAX = syscall number, args in RDI/RSI/RDX/R10/R8/R9) applies to this kernel | [ASSUMPTION] — the ABI is a property of x86-64 Linux and this is an x86-64 Linux kernel; no syscall was exercised from an assembly program |
| `syscall` instruction available | `syscall` flag present in `/proc/cpuinfo` | [FACT] |
| Syscall reference available | `/usr/include/x86_64-linux-gnu/asm/unistd_64.h` present | [FACT] |
| `/proc/kallsyms` | present | [FACT] |
| Dynamic loader present | `/lib64/ld-linux-x86-64.so.2` present (informational; a static no-libc TinyCPU ELF would not need it) | [FACT] |
| Ordinary user (not root) | **uid=1000, is_root=NO** | [FACT] |
| Home directory writable by user | `/home/user`, `HOME writable: YES` | [FACT] |
| User-space executable placement | `/home/user` on `ext4` root with full Unix metadata; execution permitted by default | [ASSUMPTION] — no test binary was created or executed to prove it |
| Privilege escalation used | **NONE** — no `sudo` command was issued | [FACT] |

**[ASSUMPTION] Syscall ABI, stated precisely.** The x86-64 Linux system-call
convention is defined by the kernel architecture, and `/proc/cpuinfo` advertises
`syscall`, `lm`, `nx`, and `rdtscp`. Therefore the Linux port's planned
"direct syscalls, no libc" design is applicable here. It is still marked
[ASSUMPTION] rather than [FACT] because this audit did **not** run any assembly
program that invoked a syscall — proving it would require the build test the
taskbook forbids at this stage.

### 8.1 Filesystem reservation — `/mnt/e` is 9p without `metadata`

**[FACT]** `/mnt/e` is mounted as:

```text
E:\ on /mnt/e type 9p (rw,noatime,aname=drvfs;path=E:\;uid=1000;gid=1001;
                      symlinkroot=/mnt/,cache=0x5,access=client,msize=65536,...)
```

**[FACT]** The mount options contain **no `metadata` option**. Consequently an
existing Windows file appears as `-rwxrwxrwx user:user`, and Unix permission
bits and ownership are not persisted in the Windows filesystem.

**Implications for TinyCPU (recorded, not acted upon):**

- An ELF binary built with output redirected onto `/mnt/e` may not reliably
  carry a usable executable bit when WSL re-reads it; the mount's blanket
  `0777` display happens to mask this for the existing `.exe`, but that is a
  display artifact, not real metadata.
- Cross-OS toolchains and scripts frequently misbehave on 9p (case sensitivity,
  line endings, permissions, file locking).
- **Recommended approach (for a later authorized stage):** run Linux builds
  under `/home/user` (native ext4, full metadata) and copy only the finished
  artifacts into `E:\AI-Apps\TinyCPU\dist\`, or enable `metadata` in
  `.wslconfig` **only with explicit user authorization** — this audit did not
  change `.wslconfig`.

## 9. CPU Reference Data

**[FACT]** From `/proc/cpuinfo` and `lscpu` (read-only; **no CPUID program was
built or run**):

| Property | Value |
|---|---|
| `vendor_id` | **GenuineIntel** |
| `model name` | **Intel(R) Core(TM) i5-14600KF** |
| `cpu family` | **6** |
| `model` | **183** |
| `stepping` | **1** |
| `cpuid level` | 28 |
| `microcode` | `0xffffffff` (masked under WSL) |
| Logical processors | 20 (10 cores × 2 threads, 1 socket) |
| Hypervisor | Microsoft; `hypervisor` flag present |

**[FACT]** These values **match the Windows P1 build exactly** (Family 6,
Model 183, Stepping 1). That is a strong cross-platform consistency signal: a
future Linux TinyCPU should produce the same identity block as the Windows one.

**[FACT] Target features present in Linux flags:**

| TinyCPU feature | Linux flag token | Present |
|---|---|---|
| MMX | `mmx` | PRESENT |
| SSE | `sse` | PRESENT |
| SSE2 | `sse2` | PRESENT |
| SSE3 | `pni` | PRESENT |
| SSSE3 | `ssse3` | PRESENT |
| SSE4.1 | `sse4_1` | PRESENT |
| SSE4.2 | `sse4_2` | PRESENT |
| AES-NI | `aes` | PRESENT |
| POPCNT | `popcnt` | PRESENT |
| AVX | `avx` | PRESENT |
| AVX2 | `avx2` | PRESENT |
| FMA | `fma` | PRESENT |
| BMI1 | `bmi1` | PRESENT |
| BMI2 | `bmi2` | PRESENT |

### 9.1 OSXSAVE observation — important design note

**[FACT]** The Linux `/proc/cpuinfo` flags line contains `xsave`, `xsaveopt`,
`xsavec`, `xsaves`, and `xgetbv1`, but contains **no `osxsave` token**.

**[ASSUMPTION]** This is a naming/reporting convention of the Linux kernel, not
an indication that `CPUID.1:ECX[27]` is 0. The presence of the `xsave` family of
flags together with `avx`/`fma` strongly suggests OSXSAVE is in fact set: an OS
that reports XSAVE-based AVX state is, by definition, capable of saving the
state. **[NOT_VERIFIED]** A definitive reading would require executing `CPUID`
bit 27 directly, which this stage forbids (no build/run permitted).

**[FACT] Consequence for TinyCPU.** This data **must not** be used to drive
AVX gating on Linux. The Linux build will read `CPUID.1:ECX[27]` directly with
the same wrapper already written in `src/cpuid.asm`, preserving the P1 design:

```text
AVX_HARDWARE   = CPUID.1:ECX[28]
OSXSAVE        = CPUID.1:ECX[27]
XGETBV         only when OSXSAVE == 1
AVX_OS_ENABLED = (XCR0 & 0x6) == 0x6
AVX_USABLE     = HW && OSXSAVE && OS_EN
```

The shared core is unchanged; only the output backend and entry point differ.

**[NOT_VERIFIED]** The kernel's own flag-name table could not be consulted from
source: `/usr/src/linux-headers-6.18.58.1-microsoft-standard-WSL2` exists but is
a **stub containing only an `include/` directory**, with no `cpufeatures.h`.

## 10. Acceptance Checklist

### A. WSL
| Criterion | Status |
|---|---|
| Ubuntu-20.04 registered | **[FACT] PASS** |
| WSL2 version confirmed | **[FACT] PASS** — distro VERSION 2, WSL 3.0.5.0 |
| Ubuntu boots normally | **[FACT] PASS** — `BOOT_OK`, exit 0 |
| Kernel and architecture confirmed | **[FACT] PASS** — 6.18.58.1-microsoft-standard-WSL2, x86_64 |

### B. Toolchain
| Criterion | Status |
|---|---|
| NASM status confirmed | **[FACT] PASS** — 2.14.02 at `/usr/bin/nasm` |
| ELF64 support confirmed | **[FACT] PASS** — `-f elf64` listed by `-hf` |
| GNU Binutils status confirmed | **[FACT] PASS** — 2.34 (ld, as, objdump, readelf, ar, nm, strip) |
| Linker status confirmed | **[FACT] PASS** — GNU ld 2.34, `elf_x86_64` emulation |
| readelf / objdump / file confirmed | **[FACT] PASS** — readelf 2.34, objdump 2.34, file 5.38 |
| Python auxiliary environment confirmed | **[FACT] PASS** — 3.8.10, runs |

### C. Syscall conditions
| Criterion | Status |
|---|---|
| x86-64 architecture confirmed | **[FACT] PASS** |
| Linux syscall ABI applicability confirmed | **[ASSUMPTION] PASS** — kernel/arch support it; not exercised |
| Ordinary-user execution permission | **[FACT] PASS** (user, UID 1000, non-root, writable home on ext4); actual execution of a user binary **[NOT_VERIFIED]** |

### D. Safety and compliance
| Criterion | Status |
|---|---|
| No software installed | **[FACT] PASS** — no apt/pip/etc. run |
| No software upgraded | **[FACT] PASS** — no apt upgrade/update |
| No configuration modified | **[FACT] PASS** — `.wslconfig`, `/etc/wsl.conf`, shell rc untouched |
| No system files modified | **[FACT] PASS** |
| No Git operations | **[FACT] PASS** — no git command executed |
| No source created or modified | **[FACT] PASS** — `src/` unchanged; no `.asm`, `.o`, `.elf` created |
| All audit files written only to `reports\P2\` | **[FACT] PASS** |

## 11. Explicitly Not Verified

| Item | Why | Marker |
|---|---|---|
| NASM assembles a real `.asm` to `.o` | Taskbook §5 forbids assembling | **[NOT_VERIFIED]** |
| `ld` links a runnable ELF64 | Taskbook §5 forbids linking | **[NOT_VERIFIED]** |
| The produced ELF actually executes | Same prohibition | **[NOT_VERIFIED]** |
| Static, libc-free ELF links cleanly | Same prohibition | **[NOT_VERIFIED]** |
| Direct `syscall` instructions work from user code here | Requires a test binary | **[NOT_VERIFIED]** |
| `CPUID.1:ECX[27]` actual value | Requires a CPUID program | **[NOT_VERIFIED]** |
| NASM 2.14.02 compatibility of the eventual shared core | No source written yet | **[NOT_VERIFIED]** |
| Building on `/mnt/e` vs `/home/user` behaviour | Would require creating artifacts | **[NOT_VERIFIED]** |
| Kernel flag-name table (OSXSAVE naming) from source | Only stub headers available | **[NOT_VERIFIED]** |
| Behaviour under root/sudo | Prohibited and unnecessary | **[NOT_VERIFIED]** |

## 12. Conclusion

The Linux half of TinyCPU's environment is **present and complete enough to
build a pure-assembly ELF64 program**: NASM with `elf64`, the full GNU binutils,
a working linker, and inspection tools. Nothing is missing and nothing needs to
be installed.

The verdict is **PASS_WITH_RESERVATIONS** rather than an unqualified PASS for
three reasons: the mandatory no-build restriction means tool *capability* is
established but tool *function* is not; NASM on Linux (2.14.02) is older than on
Windows (3.02), which constrains the shared core; and `/mnt/e` is a 9p mount
without Unix metadata, so Linux build outputs should be produced under
`/home/user` rather than on the Windows drive.

The environment is **ready for a separately authorized P3 Linux MVP build
stage**. No development was begun, and the distro remains running only because
it was started for this audit.
