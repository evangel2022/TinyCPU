# TinyCPU P6-D — Dependency Audit

Markers: **FACT** measured · **INFERENCE** derived · **NOT_VERIFIED** not established.

---

## 1. Summary

**[FACT] No dependency was added, removed or changed relative to P5.2.** Both platforms still satisfy
the architecture constraint: **no CRT / no libc at runtime.**

| Platform | Dependency result |
|---|---|
| Windows x86-64 | **KERNEL32.dll only**, 16 imported functions, no CRT of any kind |
| Linux x86-64 | **static ELF64**, 0 `PT_INTERP`, no dynamic section, 0 undefined symbols, 0 relocations, 0 libc references |

---

## 2. Windows audit

**[FACT] PE headers** (`link /dump /headers`):

```
  8664 machine (x64)
  20B magic # (PE32+)
  6.00 subsystem version
  3 subsystem (Windows CUI)
```

**[FACT] Dependencies** (`link /dump /dependents`):

```
  KERNEL32.dll
```

**[FACT] Forbidden modules — all absent:**

| Module | Status |
|---|---|
| msvcrt | absent |
| ucrtbase | absent |
| libcmt | absent |
| vcruntime | absent |
| api-ms-win-crt-* | absent |
| shell32 | absent |
| user32 | absent |
| advapi32 | absent |
| ntdll | absent (reached dynamically via `GetProcAddress`, not imported) |

**[FACT] The complete import set — 16 functions:**

```
GetStdHandle              GetLastError              Sleep
GetNumberOfConsoleInputEvents                        GetConsoleMode
SetConsoleMode            ReadConsoleInputW         GetConsoleScreenBufferInfo
WriteConsoleW             CreateFileW               WriteFile
CloseHandle               ExitProcess               GetCommandLineW
GetModuleHandleW          GetProcAddress
```

**[INFERENCE]** All 16 are core process/console/file APIs available on every supported Windows
version. `GetModuleHandleW` + `GetProcAddress` are used only to reach `RtlGetVersion` in ntdll for the
OS build number, which is why ntdll does not appear in the import table — the KERNEL32-only invariant
is preserved by design, not by luck.

**[FACT] Forbidden code markers — all absent:** `MSVCRT`, `UCRT`, `TCP_TEST_DOUBLE_MARKER`,
`TSTUB_MARKER`, `tcp_double_table`.

---

## 3. Linux audit

**[FACT] File identity:**

```
  ELF 64-bit LSB executable, x86-64, version 1 (SYSV), statically linked, not stripped
  Class:   ELF64
  Type:    EXEC (Executable file)
  Machine: Advanced Micro Devices X86-64
```

**[FACT] Linker-level checks:**

| Check | Result |
|---|---|
| `PT_INTERP` segments | **0** |
| dynamic section | **none** |
| undefined symbols (`nm -u`) | **0** |
| `R_X86_64_*` relocations | **0** |
| `DT_NEEDED` entries | **0** |
| libc references (`libc.so`, `__libc`) | **0** |
| test-double markers | **0** |

**[INFERENCE]** A binary with zero `PT_INTERP`, zero `DT_NEEDED` and zero relocations cannot load any
shared object at run time; every service it uses is a raw syscall.

---

## 4. What P6-C added, and why it needed nothing new

**[FACT]** The three P6-C features were implemented entirely on existing primitives:

| Feature | Primitive used | New dependency |
|---|---|---|
| Deep report | existing `r5_*` formatter + `tc_out_puts` | none |
| TXT export | existing `terr_export` (`CreateFileW`/`open`) | none |
| CSV export | existing `terr_export` | none |
| TUI Topology page | existing `buf_*` primitives + `g_topology` | none |

**[FACT]** The only new Windows API usage is none at all: `CreateFileW`, `WriteFile` and `CloseHandle`
were already imported for the TUI export feature introduced before P5.

---

## 5. Build toolchain (not a runtime dependency)

| Platform | Assembler | Linker |
|---|---|---|
| Windows | NASM 3.02 | MSVC `link.exe` 14.52.37025 |
| Linux | NASM 2.14.02 | GNU `ld` 2.34 |

**[FACT]** Neither toolchain ships with the product; the binaries have no runtime relationship with
them.

---

## 6. NOT_VERIFIED

| # | Item |
|---|---|
| N1 | Behaviour on Windows versions older than the API set used (all 16 imports are long-standing, but not tested on e.g. Windows 7) |
| N2 | Static linking against a non-glibc-targeted kernel image (the binary uses raw syscalls, so this is expected to be irrelevant, but was not tested) |
| N3 | Running the Linux binary under a seccomp profile that denies any syscall it uses |
