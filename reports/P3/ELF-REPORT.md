# TinyCPU — P3 ELF Report

**Task:** TINYCPU-P3-LINUX-MVP-001
**Artifact:** `dist/linux-x86_64/tinycpu`
**SHA256:** `6639EDFFC191DC8CFAE1E15A8B563B8D26B8EEA5E5D5AD716057A25734A11690`
**Size:** 14,824 bytes

Marker key: **[FACT]** executed and verified · **[NOT_VERIFIED]** out of scope.

Raw tool output: [`ELF-REPORT.txt`](ELF-REPORT.txt)

---

## 1. Verdict

**[FACT] The artifact is a valid, statically linked ELF64 x86-64 executable
with `_start` as its entry point, no dynamic interpreter, and no dynamic
section.** It runs on Ubuntu 20.04 WSL2 and exits with code 0.

## 2. `file` output

**[FACT]**

```text
dist/linux-x86_64/tinycpu: ELF 64-bit LSB executable, x86-64, version 1 (SYSV),
statically linked, not stripped
```

Each accepted attribute, item by item:

| Attribute | Expected | Observed | Status |
|---|---|---|---|
| Format | ELF64 | `ELF 64-bit` | **[FACT] PASS** |
| Byte order | LSB | `LSB` | **[FACT] PASS** |
| Machine | AMD x86-64 | `x86-64` | **[FACT] PASS** |
| ABI | SYSV | `version 1 (SYSV)` | **[FACT] PASS** |
| Linking | static | `statically linked` | **[FACT] PASS** |

## 3. `readelf -h` (ELF header)

**[FACT]**

```text
Magic:                     7f 45 4c 46 02 01 01 00 ...
Class:                     ELF64
Data:                      2's complement, little endian
Version:                   1 (current)
OS/ABI:                    UNIX - System V
Type:                      EXEC (Executable file)
Machine:                   Advanced Micro Devices X86-64
Entry point address:       0x401bd0
Number of program headers: 3
Number of section headers: 7
```

| Field | Requirement | Observed | Status |
|---|---|---|---|
| Class | ELF64 | `ELF64` | **[FACT] PASS** |
| Machine | AMD x86-64 | `Advanced Micro Devices X86-64` | **[FACT] PASS** |
| Type | executable | `EXEC` (not `DYN`/PIE) | **[FACT] PASS** |
| Entry point | `_start` | `0x401bd0` = address of `_start` | **[FACT] PASS** |

**[FACT] Entry point proof.** `nm` reports `_start` at `0x0000000000401bd0`,
numerically identical to the ELF `e_entry` of `0x401bd0`. This was verified
numerically by the test suite (T7), not by eye.

## 4. `readelf -l` (program headers)

**[FACT]**

```text
  Type   Offset   VirtAddr           PhysAddr           FileSiz  MemSiz  Flg Align
  LOAD   0x000000 0x0000000000400000 0x0000000000400000 0x0000e8 0x0000e8 R   0x1000
  LOAD   0x001000 0x0000000000401000 0x0000000000401000 0x000c20 0x000c20 R E 0x1000
  LOAD   0x002000 0x0000000000402000 0x0000000000402000 0x000197 0x0003b0 RW  0x1000
```

**[FACT]** There is **no `PT_INTERP` segment**. `/lib64/ld-linux-x86-64.so.2`
is never invoked; the kernel maps and jumps directly to `_start`.

**[FACT]** Segment layout is minimal and conventional: one R header page, one
R+X text segment, one RW data segment whose `MemSiz` (0x3b0) exceeds `FileSiz`
(0x197) to cover `.bss`. This is the standard static-executable shape.

## 5. `readelf -d` (dynamic section)

**[FACT]**

```text
There is no dynamic section in this file.
```

Therefore there are **no `DT_NEEDED` entries** — no `libc.so.6`, no
`libpthread`, no shared library of any kind. The binary cannot depend on
anything at runtime beyond the kernel.

## 6. `readelf -S` (sections)

**[FACT]** Seven sections, the expected set for a hand-linked static assembly
binary:

| Section | Type | Purpose |
|---|---|---|
| `.text` | PROGBITS | all code |
| `.data` | PROGBITS | initialised strings / tables |
| `.bss` | NOBITS | `g_state`, line buffer, scratch |
| (plus `.symtab`, `.strtab`, `.shstrtab`, and the null section) | — | symbols |

## 7. Entry-point disassembly

**[FACT]** `_start` as emitted:

```asm
401bd0:  and    rsp, -16              ; enforce 16-byte alignment
401bd4:  sub    rsp, 0x20             ; room for our calls
401bd8:  lea    rax, [txt_platform_linux]
401bdf:  mov    [g_platform_line], rax
401be6:  lea    rax, [txt_env_wsl2]
401bed:  mov    [g_env_line], rax
401bf4:  call   tc_cpu_query_max_leaves
401bf9:  call   tc_cpu_read_vendor
401bfe:  call   tc_cpu_read_brand
401c03:  call   tc_cpu_decode_fms
401c08:  call   tc_features_detect
401c0d:  call   tc_report_all
401c12:  call   tc_out_flush
401c17:  xor    edi, edi              ; exit code 0
401c19:  call   tc_out_exit           ; sys_exit(0)
401c1e:  ud2                           ; unreachable trap
```

**[FACT]** There is no CRT startup code: no `__libc_start_main`, no `_init`,
no `__start_c`. The first instruction is the alignment fixup, the last real
instruction is the exit syscall, and `ud2` guards the unreachable tail.

## 8. Runtime confirmation

**[FACT]** Executed on Ubuntu 20.04.6 LTS / kernel
6.18.58.1-microsoft-standard-WSL2 / x86_64:

- Exit code **0**
- Full report printed (`RUNTIME-OUTPUT.txt`)
- `strace` shows only `write(2)` and `exit_group(2)`

## 9. Limitations

- **[NOT_VERIFIED]** Execution on a non-WSL bare-metal Linux kernel. The ELF is
  a standard static x86-64 image and nothing in it is WSL-specific, but it was
  only *run* under WSL2.
- **[NOT_VERIFIED]** Execution on other distributions / glibc versions. Because
  there is no dynamic section and no libc, the usual glibc-version risk does
  not apply; this is a structural argument, not a test result.
- **[FACT]** The binary is not stripped (symbols retained). This is a
  deliberate choice for auditability at this stage; stripping is a release
  concern, not a correctness one.
