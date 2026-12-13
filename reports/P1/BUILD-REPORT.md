# TinyCPU — P1 Build Report

**Task:** TINYCPU-P1-WINDOWS-MVP-001
**Date:** 2026-12-12
**Artifact:** `dist\tinycpu.exe`
**SHA256:** `4038D8EE08939F7B36378987F4AAEBAA70ADE4CD4FF85C514B01DAF492DAF234`
**Size:** 6,144 bytes

Marker key: **[FACT]** executed and verified · **[ASSUMPTION]** not verified ·
**[NOT_VERIFIED]** out of scope this stage.

---

## 1. Build result

**[FACT] BUILD SUCCESS.** Full log: [`BUILD-LOG.txt`](BUILD-LOG.txt).

```text
-- Step 1: NASM assemble (win64 COFF) --
  OK  cpuid.obj          (830 bytes)
  OK  win_output.obj     (3971 bytes)
  OK  cpu_info.obj       (3582 bytes)
  OK  features.obj       (6835 bytes)
  OK  main.obj           (11575 bytes)

-- Step 2: link (PE32+, no CRT) --
  OK  tinycpu.exe  (6144 bytes)

-- PE summary --
  Machine       : 0x8664
  Magic         : 0x020b
  Subsystem     : 3 (WINDOWS_CUI)
  ImageBase     : 0x140000000
  EntryPointRVA : 0x000017d0
```

Invoked with:

```powershell
pwsh -File scripts\build.ps1 -Clean -Linker msvc
```

## 2. Toolchain used

| Component | Version | Path | Marker |
|---|---|---|---|
| NASM | 3.02 | `C:\Users\evangel\Tools\nasm-3.02\nasm-3.02\nasm.exe` | [FACT] |
| Linker (primary) | MSVC link.exe 14.52.37029.0 | `...\VC\Tools\MSVC\14.52.37025\bin\Hostx64\x64\link.exe` | [FACT] |
| Linker (fallback) | LLD 22.1.3 | `...\VC\Tools\Llvm\x64\bin\lld-link.exe` | [FACT] |
| Windows SDK | 10.0.26100.0 | `C:\Program Files (x86)\Windows Kits\10` | [FACT] |
| Import library | `kernel32.Lib` | `...\Lib\10.0.26100.0\um\x64\kernel32.Lib` | [FACT] |

Detailed: [`TOOLCHAIN-INFO.txt`](TOOLCHAIN-INFO.txt).

## 3. Exact assembler invocation

Per module:

```text
nasm -f win64 -g -F cv8 -I src\ -o build\<module>.obj src\<module>.asm
```

## 4. Exact linker invocation

```text
link.exe /nologo /subsystem:console /machine:x64 /entry:tc_entry /nodefaultlib
         /out:dist\tinycpu.exe /map:build\tinycpu.map /DEBUG:NONE /OPT:REF /OPT:ICF
         build\cpuid.obj build\win_output.obj build\cpu_info.obj
         build\features.obj build\main.obj
         C:\Program Files (x86)\Windows Kits\10\Lib\10.0.26100.0\um\x64\kernel32.Lib
```

Key points:

- `/entry:tc_entry` — custom assembly entry point. `mainCRTStartup` is never used.
- `/nodefaultlib` — no default libraries; the only library named is `kernel32.lib`.
- No `ucrt.lib`, `libcmt.lib`, `msvcrt.lib`, or `vcruntime.lib` is linked. **[FACT]**

## 5. Alternative linker verification

**[FACT]** The build was also run with the LLVM linker:

```powershell
pwsh -File scripts\build.ps1 -Linker lld
```

Result: `tinycpu.exe` 5,632 bytes, PE32+ x64, executed with exit code 0 and
correct output. The final committed artifact was then rebuilt with the primary
MSVC linker. Both paths work; MSVC is preferred.

## 6. Defects found and fixed during the build

These are recorded because they were real failures observed in this pass, not
hypothetical issues.

### 6.1 Link error LNK1146 — `/entry:` argument lost

**[FACT]** First link attempt failed:

```text
LINK : fatal error LNK1146: 没有用选项"/entry:"指定的参数
```

Cause: PowerShell emitted `'/entry:' + $EntrySymbol` as two separate argv
elements, so the linker saw `/entry:` with no value.

Fix: emit every value-bearing option as a single interpolated string
(`"/entry:$EntrySymbol"`, `"/out:$exePath"`, `"/map:$mapPath"`).

### 6.2 Link error LNK2017 — ADDR32 relocation against `.bss`

**[FACT]** Second link attempt failed:

```text
main.obj : error LNK2017: 没有 /LARGEADDRESSAWARE:NO，"ADDR32"到".bss"的重定位无效
LINK : fatal error LNK1165: 链接因链接地址信息错误而失败
```

Cause: `mov [linebuf + rdx], al` produces a 32-bit absolute relocation against
a `.bss` symbol. A 64-bit image is `/LARGEADDRESSAWARE:YES` by default, so the
linker correctly refuses it.

Fix: store the buffer base address at runtime (`lea rax, [linebuf]` /
`mov [linebase], rax`) and index through that register. The image now links
with zero 32-bit absolute relocations.

### 6.3 Output encoding — NUL-interleaved garbage on redirect

**[FACT]** First successful run captured through a pipe produced:

```text
T i n y C P U   v 0 . 1 . 0 - d e v
```

Cause: the original backend always widened to UTF-16 and used
`WriteConsoleW`. Correct for a console, wrong for a pipe or file, where the
UTF-16 bytes land directly in the byte stream. Worse, the original
zero-length `WriteConsoleW` probe returned failure on a redirected handle, so
the program silently chose the wrong path.

Fix: detect a real console with `GetConsoleScreenBufferInfo` (succeeds only
for console handles). Console → widen to UTF-16 + `WriteConsoleW`.
File/pipe → raw UTF-8/ASCII bytes + `WriteFile`.

**[FACT]** Verified after the fix:

- Console mode: renders correctly in a real `conhost` window, exit code 0.
- Redirect mode: `reports\P1\RUNTIME-OUTPUT.txt` is 653 bytes, **contains zero
  NUL bytes**, and is valid UTF-8.

This added one import, `GetConsoleScreenBufferInfo`, bringing the total to
five Win32 functions from KERNEL32.

## 7. Acceptance checklist (§6.A)

| Criterion | Status | Evidence |
|---|---|---|
| NASM assembles successfully | **[FACT] PASS** | 5/5 `.obj` produced, exit 0 per module |
| Link succeeds | **[FACT] PASS** | `link.exe` exit 0 |
| Produces a valid PE32+ x64 file | **[FACT] PASS** | machine `0x8664`, magic `0x20B`; confirmed by `peinfo.ps1`, `link /dump /headers`, `llvm-readobj` |
| Launches normally on Windows 11 x64 | **[FACT] PASS** | executed, exit code 0 |
| Exits normally, no crash | **[FACT] PASS** | exit code 0 in both console and redirected modes |

## 8. Known limitations of the build

- **[NOT_VERIFIED]** Binaries are not byte-for-byte reproducible. The PE header
  embeds a link timestamp, so each build yields a different SHA256. The final
  artifact hash above is authoritative for this report.
- **[NOT_VERIFIED]** No code signing. The binary is unsigned; SmartScreen or
  security software may prompt on first execution on other machines.
- **[ASSUMPTION]** Builds assume the exact machine layout recorded in
  `TOOLCHAIN-INFO.txt` (VS 18 Build Tools, SDK 10.0.26100.0). The scripts
  discover the SDK and toolset dynamically, but only this configuration was
  executed.
- **[NOT_VERIFIED]** Debug information: objects are assembled with CodeView 8
  (`-g -F cv8`), but the image is linked `/DEBUG:NONE`, so no PDB is produced.
