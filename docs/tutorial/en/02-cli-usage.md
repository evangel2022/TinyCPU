# Tutorial 2 — CLI Usage

**[English](02-cli-usage.md)** · [中文](../zh-CN/02-cli-usage.md)

| | |
|---|---|
| **Author** | **Lei Meng** |
| **Email** | **evangel2022@163.com** |

---

## About the "help" output

TinyCPU has **no `--help` switch**. This is a deliberate, verified fact about the current build, not
a documentation gap.

If you pass `--help`, `-h`, `--version`, `-v` or any other unrecognised argument, TinyCPU **ignores it
and prints the classic 32-line report**:

```bash
$ ./tinycpu --help
TinyCPU v0.1.0-dev
Platform: Linux x86-64
Execution Environment: Linux
...
$ echo $?
0
```

So the switch table below *is* the help text. Every entry has been executed against the shipped
binary and its output captured.

---

## The complete switch list

| Switch | Output | Lines |
|---|---|---|
| *(none)* | Interactive TUI if a real terminal is attached, else the classic report | — |
| `--cli` | Classic plain-text report | 32 |
| `-c` | same as `--cli` | 32 |
| `--no-tui` | same as `--cli` | 32 |
| `--plain` | same as `--cli` | 32 |
| `--report` | Deep diagnostic report, 10 sections | 125 |
| `--cpuid` | Raw CPUID leaf dump | 46 |
| `--features` | Instruction-set dependency analysis | 31 |
| `--topology` | Topology, cache and hypervisor detail | 31 |
| `--export-txt <path>` | Write the deep report to a file | — |
| `--export-csv <path>` | Write structured tables to a CSV file | — |

Line counts are from the Linux build on the test machine; they vary with the number of CPUID leaves
and CPUID entries your CPU exposes.

---

## 1. The classic report

**Four switches do the same thing** — force plain text instead of the TUI: `--cli`, `-c`, `--no-tui`,
`--plain`.

```bash
./tinycpu --cli
```

```text
TinyCPU v0.1.0-dev
Platform: Linux x86-64
Execution Environment: Linux

CPU Vendor: GenuineIntel
CPU Brand: Intel(R) Core(TM) i5-14600KF
Family: 0x00000006 (6)
Model: 0x000000b7 (183)
Stepping: 0x00000001 (1)

CPUID Max Leaf (Basic): 0x0000001c (28)
CPUID Max Leaf (Extended): 0x80000008 (2147483656)

Instruction Set:
MMX: SUPPORTED
SSE: SUPPORTED
...
BMI2: SUPPORTED
```

**Expected result:** exactly 32 lines of ASCII text, no ANSI colour codes, exit code `0`. This output
is byte-identical to the project's original P1 release, which you can use as a regression check.

**When to use it:** piping into `grep`, saving to a file, or reading on a terminal that mangles colour.

---

## 2. Deep diagnostic report

```bash
./tinycpu --report
```

This is the fullest single view of the CPU. It contains ten sections:

```text
# IDENTITY
# THREE-LAYER CAPABILITY MATRIX
# RAW EVIDENCE (source of every verdict above)
# XSAVE / AVX STATE EVIDENCE
# RULE INTEGRITY
# CPU TOPOLOGY
# CACHE HIERARCHY
# HYPERVISOR
# DATA PROVENANCE
# DETECTION LIMITS
```

Selected excerpts from real output:

```text
# RULE INTEGRITY
--------------------------------------------------------------------------
  Capabilities with unassigned L2_REASON : 0   (g_cap_unset_count; ...)
  Unrecognised rule dispatch errors     : 0   (g_cap_rule_errors; ...)
  Integrity verdict                     : consistent
```

```text
# CPU TOPOLOGY
--------------------------------------------------------------------------
  Source leaf   : CPUID leaf 0x0B (V1 fallback; 0x1F unavailable)
  !! Hypervisor present: these figures describe the GUEST, not the silicon.

LVL  TYPE                LP-COUNT  SHIFT  X2APIC-ID
0    SMT            2           1         0x00000008
1    CORE           32          5         0x00000008

  Logical processors per core    : 2
  Logical processors per package : 32
```

**Expected result:** exit code `0`, roughly 125 lines.

**Why the integrity section matters:** if a future capability were added without a matching rule, the
`unassigned L2_REASON` count would become non-zero and the verdict would read `INCONSISTENT`. The tool
will not silently report a capability it does not understand.

---

## 3. Raw CPUID dump

```bash
./tinycpu --cpuid
```

```text
TinyCPU v0.1.0-dev - CPUID Deep Dump

LEAF          SL   EAX         EBX         ECX         EDX         
0x00000000    sl 0  0x0000001c  0x756e6547  0x6c65746e  0x49656e69
0x00000001    sl 0  0x000b0671  0x0a200800  0xfffa3223  0x1f8bfbff
0x00000004    sl 0  0x3c004121  0x02c0003f  0x0000003f  0x00000000
...
```

**Expected result:** every leaf from `0x0` to the declared maximum basic leaf, plus every extended
leaf from `0x80000000` to the declared extended maximum.

**Important:** TinyCPU never reads a leaf above the maximum the CPU itself declares. Reading beyond
that boundary is undefined behaviour, and the tool refuses to do it.

**What you can do with it:** decode `0x00000000` to see the vendor string in EBX/EDX/ECX
(`0x756e6547` = "Genu", `0x6c65746e` = "ntel", `0x49656e69` = "ineI").

---

## 4. Instruction-set dependency analysis

```bash
./tinycpu --features
```

```text
TinyCPU v0.1.0-dev - Instruction Set Dependency Analysis

# DEPENDENCY RULES
--------------------------------------------------------------------------
CAP      SOURCE       BIT MASK     USABILITY
--------------------------------------------------------------------------
MMX      0x00000001:0   0x00800000  SUPPORTED
SSE      0x00000001:0   0x02000000  SUPPORTED
...
```

Each row shows the **CPUID source** (`leaf:subleaf`), the **bit mask** being tested, and the resulting
usability. This is the "show me why" view.

---

## 5. Topology, cache and hypervisor

```bash
./tinycpu --topology
```

```text
# CPU TOPOLOGY  (P6-B)
--------------------------------------------------------------------------
  Source leaf   : CPUID leaf 0x0B (V1 fallback; 0x1F unavailable)
  !! Hypervisor present: these figures describe the GUEST as this process sees it, not the silicon.

LVL  TYPE                LP-COUNT  SHIFT  X2APIC-ID
0    SMT            2           1         0x00000008
1    CORE           32          5         0x00000008

# CACHE HIERARCHY  (P6-B)
--------------------------------------------------------------------------
LVL  TYPE                SIZE    WAYSxLINE  SHARED-BY
1    DATA           49152B            12x64       1
1    INSTRUCTION    32768B            8x64        1
2    UNIFIED        2097152B          16x64       1
3    UNIFIED        25165824B         12x64       31

# HYPERVISOR INFO  (P6-B)
--------------------------------------------------------------------------
  State         : DETECTED
  Present bit   : CPUID.1:ECX[31] = 1
  Max HV leaf   : 0x4000000b
  Vendor (4CC)  : Microsoft Hv
```

**Read the guest banner carefully.** Under a hypervisor these numbers describe the virtual machine
you are in, not the physical CPU. The same machine gave 20 logical processors under native Windows
and 32 under WSL2 — both "correct", both virtual.

---

## 6. Export

```bash
./tinycpu --export-txt report.txt
./tinycpu --export-csv report.csv
```

These are covered in [Tutorial 5](05-deep-report-and-export.md).

---

## Exit codes — verified

| Code | Meaning |
|---|---|
| `0` | success (all read-only views, and a successful export) |
| `1` | export refused because the target file already exists |
| `2` | export failed: bad path, or the path argument was missing |

Only the export switches can return non-zero. All read-only switches return `0`, including when an
unrecognised switch was ignored.

---

## Quick reference

```bash
./tinycpu                 # TUI in a terminal, plain text otherwise
./tinycpu --cli           # force the 32-line report
./tinycpu --report        # deep report, 10 sections
./tinycpu --cpuid         # raw CPUID leaves
./tinycpu --features      # per-capability source and bit
./tinycpu --topology      # topology, cache, hypervisor
./tinycpu --export-txt f  # write text report to f
./tinycpu --export-csv f  # write CSV report to f
```

---

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `--help` prints CPU info instead of help | There is no `--help`. See the top of this page. |
| Export returns exit code 1 | The target file exists. Delete or rename it, or choose another path. |
| Export returns exit code 2 | The directory does not exist, or you forgot the path argument. |
| Output looks like the TUI when piping | You have a terminal attached. Add `--cli` to force text. |

---

## Next

* [Tutorial 3 — Interactive TUI](03-interactive-tui.md)
* [Tutorial 4 — Capability interpretation](04-capability-interpretation.md)

---

**Author:** Lei Meng · **Email:** evangel2022@163.com
