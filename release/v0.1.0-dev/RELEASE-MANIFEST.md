# TinyCPU v0.1.0-dev — Release Manifest

**Task:** `TINYCPU-FINAL-RELEASE-001` · **Phase F**
**Released by:** Lei Meng · **Email:** evangel2022@163.com
**License:** Apache License 2.0
**Date:** 2026-12-13

Markers: **FACT** · **INFERENCE** · **NOT_VERIFIED**

---

## 1. Download the right file

| Your system | File | Size |
|---|---|---|
| Windows 10/11, 64-bit | `tinycpu.exe` | **41,472 bytes** |
| x86-64 Linux | `tinycpu` | **95,816 bytes** |

Path inside this repository:

```
release/v0.1.0-dev/windows-x86_64/tinycpu.exe
release/v0.1.0-dev/linux-x86_64/tinycpu
```

---

## 2. SHA-256 — verify before running

| Artifact | SHA-256 |
|---|---|
| `tinycpu.exe` | `BED48742D8098670BA1A9679AD6D4242F980D32B18A80F135C3CFCA6ABF82295` |
| `tinycpu` | `9BAAC2B9EC4317D068305D8E71642349B8CA4772C7270AEFD81095FC773EA04D` |

```powershell
# Windows
Get-FileHash .\tinycpu.exe -Algorithm SHA256
```

```bash
# Linux
sha256sum tinycpu
```

---

## 3. Two Windows binaries — read this before comparing hashes

**[FACT] The Windows binary shipped in `release/` is newer than the P6-D historical binary.**

| Binary | Path | SHA-256 | Role |
|---|---|---|---|
| **Release** (ship this) | `release/v0.1.0-dev/windows-x86_64/tinycpu.exe` | `BED48742…2295` | includes the TUI private-path fix |
| Historical P6-D | `dist/p6d/windows-x86_64/tinycpu.exe` | `8BAD48B5…EED1` | preserved unchanged as evidence |

**Why a rebuild was necessary:** the P6-D Windows binary renders a developer's absolute export path
(an absolute, user-specific directory) on its TUI Export page. Publishing it would publish that path. The fix removes the
hardcoded string; the historical binary is kept unmodified in `dist/p6d/` as the P6-D record.

**[FACT] The Linux binary was NOT rebuilt for behaviour reasons** — it was recompiled from the updated
shared sources and came out **byte-identical** to the P6-D Linux binary
(`9BAAC2B9…EA04D`). The fix was Windows-only, so Linux is provably unchanged.

---

## 4. Platform and architecture

| Property | Windows | Linux |
|---|---|---|
| Format | PE32+ (`magic 20B`) | ELF64 `EXEC` |
| Machine | x86-64 (`0x8664`) | `Advanced Micro Devices X86-64` |
| Subsystem | Windows CUI (console) | N/A |
| Linking | dynamic to KERNEL32 only | **statically linked** |
| Entry point | `tc_entry` | `_start` |

**[FACT] 64-bit only.** Neither binary runs on 32-bit x86.

---

## 5. Runtime dependencies

### Windows

**[FACT]** Import table contains exactly one module:

```
KERNEL32.dll
```

**[FACT]** 16 imported functions, no CRT of any kind:

```
GetStdHandle              GetLastError              Sleep
GetNumberOfConsoleInputEvents                        GetConsoleMode
SetConsoleMode            ReadConsoleInputW         GetConsoleScreenBufferInfo
WriteConsoleW             CreateFileW               WriteFile
CloseHandle               ExitProcess               GetCommandLineW
GetModuleHandleW          GetProcAddress
```

**[FACT]** Absent: `msvcrt`, `ucrtbase`, `libcmt`, `vcruntime`, `api-ms-win-crt-*`, `user32`, `shell32`,
`advapi32`, `ntdll`.

### Linux

**[FACT]**

| Check | Result |
|---|---|
| `PT_INTERP` | **0** |
| dynamic section | **none** |
| undefined symbols | **0** |
| `DT_NEEDED` | **0** |
| libc references | **0** |

**INFERENCE:** the Linux binary cannot load any shared object at run time; every service is a raw
syscall.

---

## 6. Build identity

| Property | Value |
|---|---|
| Version string | `TinyCPU v0.1.0-dev` |
| Phase | P6-D + FINAL-RELEASE-001 privacy fix |
| Windows modules | 21 |
| Linux modules | 20 |
| Assembler | NASM (3.02 Windows / 2.14.02 Linux) |
| Linker | MSVC `link.exe` 14.52.37025 / GNU `ld` 2.34 |

---

## 7. Test verification

**[FACT]** All suites were executed against the **rebuilt** binaries in this task.

| Suite | Checks | PASS | FAIL | Result |
|---|---|---|---|---|
| P5.2 regression (Windows) | 51 | 51 | 0 | PASS |
| P6-A env + rule (Windows) | 20 | 20 | 0 | PASS |
| P6-B topology/cache/hv (Windows) | 42 | 42 | 0 | PASS |
| P6-B injection (Windows) | 22 | 22 | 0 | PASS |
| P6-C completion (Windows) | 63 | 63 | 0 | PASS |
| TUI real console (Windows) | 34 | 34 | 0 | PASS |
| AVX fault injection (Windows) | 8 | 8 | 0 | **PROVEN** |
| **Privacy path regression (new)** | 17 | 17 | 0 | PASS |
| P5.2 regression (Linux) | 52 | 52 | 0 | PASS |
| AVX fault injection (Linux) | 9 | 9 | 0 | **PROVEN** |
| **Total** | **318** | **318** | **0** | |

Logs: `reports/FINAL-RELEASE/logs/`

---

## 8. Known limitations

**[FACT] Verified environments are narrow.** All testing was on one machine:

* CPU: Intel Core i5-14600KF (Raptor Lake), single socket.
* Windows 11 build 26300 (native, hypervisor present).
* Ubuntu 20.04.6 LTS on WSL2, kernel `6.18.58.1-microsoft-standard-WSL2`.

**[NOT_VERIFIED] — not tested, no claim is made:**

| # | Gap |
|---|---|
| 1 | **AMD processors** — AMD cache leaf `0x8000001D` and topology leaf `0x8000001E` are **not implemented**; cache reports `NOT_AVAILABLE` on AMD |
| 2 | **Bare-metal Linux** — only WSL2 available |
| 3 | **Multi-socket systems** |
| 4 | **Hybrid P/E-core classification** — leaf `0x1A` not decoded |
| 5 | **Container environments** |
| 6 | **Windows 10 or earlier** |
| 7 | Guest where the hypervisor-present bit is clear (only exercised by an injected test build) |
| 8 | Non-WSL2 Linux distributions |

**[FACT] Other limitations:**

* Binaries are **not code-signed**; SmartScreen may warn on first Windows run.
* Hypervisor CPUID leaves above `0x40000000` are deliberately **not** read; the vendor 4CC is reported
  as evidence and not interpreted as a specific product.
* Privileged gates (`CR0`/`CR4`) are unreadable from user mode and are reported as
  `UNOBSERVABLE_PRIVILEGED` rather than measured.
* No long-duration soak testing has been performed.

---

## 9. License

**[FACT]** Apache License 2.0. Copyright (c) 2026 Lei Meng.

Full text: [`LICENSE`](../../LICENSE). Canonical: <https://www.apache.org/licenses/LICENSE-2.0>.

**[FACT] No third-party runtime dependencies**, therefore **no `NOTICE` file is required** and none is
provided.

---

## 10. Verification commands

```bash
# Linux — confirm the static guarantee
file tinycpu
readelf -l tinycpu | grep -c INTERP     # expect 0
nm -u tinycpu | wc -l                   # expect 0

# Both — confirm it runs
./tinycpu --cli
```

Report issues to **evangel2022@163.com**, including the output of `./tinycpu --report`.
