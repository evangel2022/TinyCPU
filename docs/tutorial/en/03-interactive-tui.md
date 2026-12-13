# Tutorial 3 — Interactive TUI

**[English](03-interactive-tui.md)** · [中文](../zh-CN/03-interactive-tui.md)

| | |
|---|---|
| **Author** | **Lei Meng** |
| **Email** | **evangel2022@163.com** |

---

## Launching

Run TinyCPU with no arguments in a terminal window:

```bash
./tinycpu
```

TinyCPU checks whether a real console is attached. If it is, the TUI starts. If output is redirected
or piped, it falls back to the plain-text report automatically — you do not have to remember a flag.

All screens in this tutorial are captured from the actual program (terminal recordings with ANSI
escape sequences stripped, so they show the character cells the program drew).

---

## The layout

Every page shares the same frame:

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6      <- tab bar
Page Title------------------------------------------------------  <- title + rule
  content...
Up/Down  Left/Right page  1-6 jump  Tab  Enter  R redetect  F1 help  Esc back  Q quit
```

The tab bar shows all six pages with the digit that jumps to each one. The bottom line always
lists the available keys.

---

## Page 1 — Overview

Press `1`.

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6
CPU Overview----------------------------------------------------------
> CPU Vendor: GenuineIntel
  CPU Brand:     Intel(R) Core(TM) i5-14600KF
  Family:        0x00000006 (8)
  Model:         0x000000b7 (8)
  Stepping:      0x00000001 (8)
  Architecture:  x86-64 (AMD64)
  CPUID:         max basic 0x1c   max ext 0x80000008
  Environment:   Ubuntu 20.04.6 LTS  /  Hypervisor present (CPUID.1:ECX[31]=1)
Up/Down  Left/Right page  1-6 jump  Tab  Enter  R redetect  F1 help  Esc back  Q quit
```

**What it tells you:** who made the CPU, what model it is, which revision, and what environment you
are running in. The `Environment` line is itself a detection result — TinyCPU reads the operating
system identity at startup rather than assuming one.

**Expected result:** your own machine's identity. The values above are from the test machine.

---

## Page 2 — Features

Press `2`.

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6
Instruction Set Capability Matrix--------------------------------------------------------
  CAPABILITY          HW (hardware)    OS (enablement)   USE (app usability)
> MMX     YES           N/A             SUPPORTED
  SSE           YES           N/A             SUPPORTED
  SSE2          YES           N/A             SUPPORTED
  SSE3          YES           N/A             SUPPORTED
  SSSE3         YES           N/A             SUPPORTED
  SSE4.1        YES           N/A             SUPPORTED
  SSE4.2        YES           N/A             SUPPORTED
  AES-NI        YES           N/A             SUPPORTED
  POPCNT        YES           N/A             SUPPORTED
  AVX           YES           YES             SUPPORTED
  AVX2          YES           YES             SUPPORTED
  FMA           YES           YES             SUPPORTED
  BMI1          YES           N/A             SUPPORTED
  BMI2          YES           N/A             SUPPORTED
HW = CPUID bit only.  OS = OS state.  USE = what this process may execute.
```

**How to read it:** three columns, three layers.

* **HW** — is the bit set in CPUID? Shown as `YES` / `NO`.
* **OS** — has the OS enabled the required state? `YES`, `NO`, or `N/A` when there is no OS gate at all.
* **USE** — can this process execute it? Always one of the four status words.

Note that MMX/SSE/POPCNT/BMI show `N/A` in the OS column while AVX shows `YES`. That is the whole
point of the tool: only AVX requires an OS-enabled state that TinyCPU can actually observe.

> **Note on rendering:** the TUI condenses the layered values to `YES` / `NO` / `N/A` for the narrow
> columns. The exact four-word vocabulary (`SUPPORTED`, `NOT_SUPPORTED`, `NOT_AVAILABLE`,
> `NOT_CHECKED`) appears in full in `--report` and `--export-csv`. See
> [Tutorial 4](04-capability-interpretation.md).

---

## Page 3 — CPUID

Press `3`. Use `Up` / `Down` to scroll.

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6
CPUID Explorer----------------------------------------------------------------------
     LEAF      SL   EAX        EBX        ECX        EDX
> 0x00000000  sl 0  0x0000001c  0x756e6547  0x6c65746e  0x49656e69
  0x00000001  sl 0  0x000b0671  0x0a200800  0xfffa3223  0x1f8bfbff
  0x00000004  sl 0  0x3c004121  0x02c0003f  0x0000003f  0x00000000
  ...
Only leaves within CPUID.0 / CPUID.0x80000000 max-leaf are read.
Up/Down  Left/Right page  1-6 jump  Tab  Enter  R redetect  F1 help  Esc back  Q quit
```

**What it tells you:** the raw registers for every leaf the CPU declares. This is the ground truth
every other page is derived from.

Leaf `0x00000000` reads back `EAX=0x1c` — the maximum basic leaf — and the vendor bytes in
EBX/EDX/ECX. You can verify the vendor decoding yourself from those three words.

The footer line is a guarantee, not decoration: **the tool will not read past the declared maximum**.

---

## Page 4 — System

Press `4`.

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6
System & Environment------------------------------------------------
> OS:  Ubuntu 20.04.6 LTS
  Platform:      Linux x86-64
  Environment:   Linux
  Virtualisation: Hypervisor present (CPUID.1:ECX[31]=1)
  Architecture:  x86-64 (AMD64)
  Terminal Size: 100x32 cells
  Interaction:   Interactive TUI
CPU data reflects what this process is shown, not necessarily bare metal.
Detection scope of this build:
  CPUID leaves queried : 0x0..0x0000001c  and 0x80000000..0x80000008
  Instructions used    : CPUID and, only when OSXSAVE is set, XGETBV
  Not detected         : cache/TLB, frequency, benchmark, AVX-512
Up/Down  Left/Right page  1-6 jump  Tab  Enter  R redetect  F1 help  Esc back  Q quit
```

**What it tells you:** the detected OS, the platform, whether you are virtualized, and — importantly —
**what the tool does not detect**.

Read this page before trusting any other. Under a hypervisor, everything you see is the guest's view.

---

## Page 5 — Topology

Press `5`.

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6
Topology, Cache & Hypervisor----------------------------------------------------------------
  NOTE: hypervisor present - figures describe the guest, not the silicon.
Source leaf           CPUID 0x0B (V1 fallback)
  LVL TYPE        LP  X2APIC
  0   SMT        2  0000000a
  1   CORE        32  0000000a
Logical per core 2 logical processors
Logical per pkg  32 logical processors
Cache Hierarchy----------------------------------------------------------------
  1   DATA        48 KiB
  1   INSTRUCTION        32 KiB
  2   UNIFIED        2048 KiB
  3   UNIFIED        24576 KiB
Hypervisor----------------------------------------------------------------
State            DETECTED
Vendor 4CC       Microsoft Hv
Integrity        0 unset / 0
  Sources: CPUID leaves 0x1F/0x0B, 0x04, 0x40000000. See --report for
```

**What it tells you:**

| Line | Meaning |
|---|---|
| `Source leaf` | which CPUID leaf produced the topology. `0x1F` is preferred; `0x0B` is the fallback when `0x1F` is unavailable. |
| `LVL / TYPE / LP` | logical processors at that hierarchy level |
| `X2APIC` | the x2APIC ID of the current processor |
| `Cache Hierarchy` | level, type and size in KiB |
| `Vendor 4CC` | the raw hypervisor identifier |

**Why the guest banner matters:** this capture reports **32** logical processors per package. The same
physical machine reports **20** under native Windows. Both are what the respective environment
exposes; neither is the silicon. TinyCPU says so rather than presenting a guest figure as hardware.

**The vendor string is not interpreted.** `Microsoft Hv` is reported as evidence. TinyCPU does not
claim to know which product that implies.

---

## Page 6 — Export

Press `6`.

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6
Export Diagnostic Report--------------------------------------------------
> Action: Write plain-text diagnostic report
  Target Path:   tinycpu-report.txt
Writes a plain-text report. Existing files are never overwritten.
Select 'Action' and press Enter to write it.
Report preview (written file contains):
  + identity, 3-layer matrix, raw evidence, XSAVE block
  AVX L1 hardware  : SUPPORTED
  AVX L2 OS enabled: SUPPORTED
  AVX L3 usable    : SUPPORTED
  XCR0             : 0x00000007
Up/Down  Left/Right page  1-6 jump  Tab  Enter  R redetect  F1 help  Esc back  Q quit
```

**To export:** select `Action` with `Up`/`Down` (it is the first item), press `Enter`. The file is
written to the path shown.

**Overwrite protection:** if the file already exists the export is **refused** and the status line
says so. Your existing file is never touched. Delete it or rename your target if you want to export
again.

Full details: [Tutorial 5](05-deep-report-and-export.md).

---

## Keyboard reference

| Key | Action |
|---|---|
| `Up` / `Down` | move the selection within the current page |
| `Left` / `Right` | previous / next page, wrapping around |
| `Tab` | next page |
| `Shift+Tab` | previous page |
| `1`–`6` | jump directly to a page |
| `Enter` | activate the selected action |
| `R` | re-run detection (useful after resuming from sleep) |
| `F1` | help overlay |
| `Esc` | back to Overview |
| `Q` | quit and restore the terminal |

### Resizing

Resizing the terminal works at any time — the TUI redraws to the new size.

If the window becomes too small to draw a page, TinyCPU shows an under-size warning instead of
garbled output. Make the window larger and the page returns.

### Idle behaviour

The TUI blocks waiting for keyboard input and idles at approximately 0 % CPU. It does not poll.

---

## Quitting safely

Press `Q`. TinyCPU restores the console state it changed (cursor, colours, input mode).

If your terminal ever looks wrong after an interrupted run (for example after killing the process),
type `reset` in that terminal to recover. Console restore is covered by the project's test suite; if
you find a reproducible case where it fails, please report it.

---

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| Plain text instead of the TUI | No real terminal is attached (output is piped or redirected). Run directly in a terminal, or use `--cli` deliberately. |
| TUI does not respond to keys | Make sure the terminal window has focus. |
| Page shows a small-window warning | Increase the terminal size. |
| Colours look wrong | The TUI uses ANSI colours. Set your terminal to a colour-capable profile. |
| Garbled characters after quit | Run `reset`. |

---

## Next

* [Tutorial 4 — Capability interpretation](04-capability-interpretation.md)
* [Tutorial 5 — Deep report and export](05-deep-report-and-export.md)

---

**Author:** Lei Meng · **Email:** evangel2022@163.com
