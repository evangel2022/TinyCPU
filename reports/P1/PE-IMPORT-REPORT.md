# TinyCPU — P1 PE Import Report

**Task:** TINYCPU-P1-WINDOWS-MVP-001
**Date:** 2026-12-12
**Artifact:** `dist\tinycpu.exe`
**SHA256:** `4038D8EE08939F7B36378987F4AAEBAA70ADE4CD4FF85C514B01DAF492DAF234`
**Size:** 6,144 bytes

Marker key: **[FACT]** executed and verified · **[ASSUMPTION]** not verified ·
**[NOT_VERIFIED]** out of scope this stage.

Full raw evidence: [`PE-IMPORT-REPORT.txt`](PE-IMPORT-REPORT.txt).

---

## 1. Verdict

**[FACT] PASS — the executable has no C Runtime dependency.**

The image imports exactly **one** DLL, `KERNEL32.dll`, and only five functions
from it. No `VCRUNTIME*`, `MSVCP*`, `MSVCRT`, `UCRTBASE`, or
`api-ms-win-crt-*` module appears anywhere in the import table. There is no
delay-load directory either.

This is established from the bytes of the final PE file, not from the fact
that the source never calls a C function.

## 2. PE structure

**[FACT]** Parsed directly from the file by `scripts\peinfo.ps1`:

| Field | Value |
|---|---|
| DOS signature | `MZ` present |
| PE signature | `PE\0\0` present |
| Machine | `0x8664` = `IMAGE_FILE_MACHINE_AMD64` (x64) |
| Optional header magic | `0x020B` = **PE32+ (64-bit)** |
| Subsystem | `3` = `IMAGE_SUBSYSTEM_WINDOWS_CUI` (console) |
| ImageBase | `0x140000000` |
| Entry point RVA | `0x000017D0` |
| Sections | 3 |

Sections:

| Section | VA | Virtual size | Raw size |
|---|---|---|---|
| `.text` | `0x00001000` | `0x000D7E` | `0x000E00` |
| `.rdata` | `0x00002000` | `0x0000020E` | `0x000400` |
| `.data` | `0x00003000` | `0x000043D0` | `0x000200` |

**[FACT]** Section characteristics confirm the image is executable
(`0x60000020` on `.text`) and writable data only in `.data`.

## 3. Import table

**[FACT]** Complete import table, parsed from the file:

```text
KERNEL32.dll
  - GetConsoleScreenBufferInfo
  - WriteConsoleW
  - WriteFile
  - ExitProcess
  - GetStdHandle
```

**[FACT]** Delay-load import directory: **ABSENT** (data directory entry 13 is
zero, verified by `Get-PEDelayedImports`).

Why these five functions:

| Function | Purpose |
|---|---|
| `GetStdHandle` | obtain the standard output handle |
| `GetConsoleScreenBufferInfo` | detect whether stdout is a real console |
| `WriteConsoleW` | write UTF-16 text to a console |
| `WriteFile` | write UTF-8 bytes to a redirected file or pipe |
| `ExitProcess` | terminate with a status code (no CRT exit path exists) |

None of these is a C Runtime function. All are ordinary Win32 API exports of
`KERNEL32.dll`. **[FACT]**

## 4. Explicit CRT exclusion

**[FACT]** The link line used:

```text
/nodefaultlib  <all objects>  kernel32.Lib
```

- `/nodefaultlib` prevents the linker from injecting any default library.
- The only library named is `kernel32.lib` from Windows SDK 10.0.26100.0.
- `ucrt.lib`, `libcmt.lib`, `msvcrt.lib`, `vcruntime.lib` were **not** named
  and therefore cannot appear.
- There is no `mainCRTStartup`; the entry point is the assembly symbol
  `tc_entry`, set explicitly with `/entry:tc_entry`.

## 5. Cross-validation by three independent tools

**[FACT]** Three separate tools, written by different vendors, agree on the
import set:

### 5.1 Microsoft `link.exe /dump /dependents`

```text
File Type: EXECUTABLE IMAGE

  Image has the following dependencies:

    KERNEL32.dll
```

### 5.2 LLVM `llvm-readobj --coff-imports`

```text
Format: COFF-x86-64
Arch: x86_64
AddressSize: 64bit
Import {
  Name: KERNEL32.dll
  Symbol: GetConsoleScreenBufferInfo (560)
  Symbol: WriteConsoleW (1636)
  Symbol: WriteFile (1637)
  Symbol: ExitProcess (395)
  Symbol: GetStdHandle (776)
}
```

### 5.3 LLVM `llvm-readobj --file-headers`

```text
Format: COFF-x86-64
Arch: x86_64
AddressSize: 64bit
  Machine: IMAGE_FILE_MACHINE_AMD64 (0x8664)
  Magic: 0x20B
  Subsystem: IMAGE_SUBSYSTEM_WINDOWS_CUI (0x3)
  IMAGE_DLL_CHARACTERISTICS_DYNAMIC_BASE (0x40)
  IMAGE_DLL_CHARACTERISTICS_HIGH_ENTROPY_VA (0x20)
  IMAGE_DLL_CHARACTERISTICS_NX_COMPAT (0x100)
```

**[FACT]** Bonus security properties visible in the headers: the image is
ASLR-enabled (`DYNAMIC_BASE`), uses high-entropy VA, and is NX-compatible.

## 6. Built-in check in the test suite

**[FACT]** `scripts\test.ps1` performs this verification automatically on every
run as check **T8**, plus **T8b** for the delay-load directory. Both pass, so
the "no C Runtime" property is regression-tested rather than checked once by
hand.

## 7. Notes and limitations

- **[FACT]** The binary is unsigned and has no embedded manifest. Neither
  affects the CRT finding.
- **[NOT_VERIFIED]** Whether any Windows system-provided DLL performs an
  internal CRT load is out of scope; the criterion is what *this* image
  declares as a dependency, and that is `KERNEL32.dll` alone.
- **[ASSUMPTION]** A future build that adds functionality may need additional
  Win32 imports (for example `HeapAlloc` from `kernel32.dll`, or
  `GetComputerNameExW`). The test suite guards this: T8 fails if any CRT module
  ever appears in the import table.
