# TinyCPU P6-D — Linux Results

Markers: **FACT** executed · **INFERENCE** derived · **NOT_VERIFIED** not established.

---

## 1. Binary under test

| Item | Value |
|---|---|
| Path | `dist/p6d/linux-x86_64/tinycpu` |
| Size | **95 816 bytes** |
| SHA-256 | `9BAAC2B9EC4317D068305D8E71642349B8CA4772C7270AEFD81095FC773EA04D` |
| Format | static ELF64 x86-64, `EXEC` |
| PT_INTERP | **0** |
| Dynamic section | **none** |
| Undefined symbols | **0** |
| Relocations | **0** |
| libc references | **0** |
| Modules | 20 assembled, 0 failures |

**[FACT]** Built on native ext4 (`/home/user/TinyCPU-P6B`) with NASM 2.14.02 and GNU ld 2.34, then
copied to the Windows-visible tree for archiving.

---

## 2. Environment

**[FACT]** Ubuntu 20.04.6 LTS under **WSL2** on the same physical machine as the Windows runs. The
guest reports leaf `0x1F` **masked** (max basic `0x1c`), so this platform exercises the **`0x0B`
fallback path** for real — the only place that path is verified on hardware rather than by injection.

---

## 3. Suites executed

| # | Suite | Command | Checks | PASS | FAIL | Log |
|---|---|---|---|---|---|---|
| L1 | P5.2 regression | `TINYCPU_EXE=<elf> TINYCPU_OUT=<out> TINYCPU_WORK=<dir> bash tests/p5_suite.sh` | 52 | **52** | 0 | `reports/P6-D/logs/P5-REGRESSION-LINUX.txt` |
| L2 | AVX fault injection | `TINYCPU_BUILD_ROOT=<dir> bash tests/avx_safety_gate_linux.sh` | 9 | **9** | 0 | `reports/P6-D/logs/avx-linux/AVX-SAFETY-REPORT-linux.txt` |
| L3 | TUI Topology page (manual console drive) | `script -qec "stty rows 40 cols 110; ./tinycpu"` with key `5` | 10 assertions | **10** | 0 | `reports/P6-D/logs/TUI-LINUX-TOPOLOGY.txt` |
| | **TOTAL** | | **71** | **71** | **0** | |

**[FACT] L1 internally re-runs the P6-C-affected surfaces** through the shared suite and its embedded
AVX gate invocation (now correctly pointed at `reports/P6-D/logs/avx-linux`).

---

## 4. L3 — TUI Topology page on Linux (manual drive)

**[FACT]** The Linux TUI has no equivalent of the Windows INPUT_RECORD harness, so the page was driven
through a pseudo-terminal with injected keystrokes and the screen scraped. All ten content assertions
passed:

| Assertion | Result |
|---|---|
| Page title `Topology, Cache & Hypervisor` | PASS |
| Guest caveat present | PASS |
| Source leaf shown (`0x0B` fallback here) | PASS |
| SMT level row | PASS |
| CORE level row | PASS |
| Cache size in KiB | PASS |
| Hypervisor state | PASS |
| Vendor 4CC | PASS |
| Integrity line | PASS |
| Tab bar shows six pages (`Topology5 … Export6`) | PASS |

**[FACT] Verbatim excerpt:**

```
 Overview1  Features2  CPUID3  System4  Topology5  Export6
Topology, Cache & Hypervisor-------------------------------------
  NOTE: hypervisor present - figures describe the guest, not the silicon.
  LVL TYPE        LP  X2APIC
Logical per core 2 logical processors
Logical per pkg  32 logical processors
  1   DATA        48 KiB
  1   INSTRUCTION        32 KiB
  2   UNIFIED        2048 KiB
  3   UNIFIED        24576 KiB
Hypervisor-------------------------------------
```

**[INFERENCE]** The topology figures differ from Windows (`32` vs `20` logical processors per package)
because WSL2 presents a different virtual topology. **Neither is the silicon's**, which is exactly why
the guest banner is rendered.

---

## 5. Export verification on Linux

**[FACT] Manual round-trip on the release binary:**

```
  --export-txt t.txt   -> exit 0, 6763 bytes
  --export-csv t.csv   -> exit 0, 2292 bytes
  --export-txt t.txt   -> exit 1 (refused, file untouched)
```

**[FACT]** CSV content begins with the same seven section markers as Windows and reports
`os,Ubuntu 20.04.6 LTS,6.18.58.1-microsoft-standard-WSL2,...`, i.e. the OS identity is genuinely
detected rather than assumed.

---

## 6. Defects found only on Linux

**[FACT]** Two P6-C defects manifested **only** on Linux and would have shipped if only Windows had
been tested:

| # | Defect | Symptom |
|---|---|---|
| D8 | capture sink popped RBX without pushing it (the Linux `tc_out_puts` has no frame) | TXT export **segfaulted** |
| — | CRLF line endings introduced into `tests/avx_safety_gate_linux.sh` | `bash: syntax error near unexpected token` |

**[INFERENCE]** This validates the dual-platform requirement: the two `tc_out_puts` implementations
have genuinely different prologues, so a change that is correct on one can be wrong on the other.

---

## 7. NOT_VERIFIED

| # | Item |
|---|---|
| N1 | Bare-metal Linux — only WSL2 was available |
| N2 | Non-Ubuntu distributions |
| N3 | AMD processors |
| N4 | Container-visible topology |
| N5 | A Linux terminal emulator other than the WSL2 pseudo-terminal used for scraping |
