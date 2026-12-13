# TinyCPU Tutorials

**Author: Lei Meng** · **Email: evangel2022@163.com**

Welcome. These tutorials walk through TinyCPU from first launch to interpreting a full capability
report. Every command, exit code and screen in them was captured from the actual shipped binary — if
something here does not match what you see, that is a bug worth reporting.

<sub>English · **[中文](../zh-CN/README.md)**</sub>

---

## Start here

If you have never run TinyCPU, read Tutorial 1. It takes about two minutes.

| # | Tutorial | What you will learn | Time |
|---|---|---|---|
| 1 | [Download and first launch](01-download-and-first-launch.md) | get the right file, verify it, run it | 2 min |
| 2 | [CLI usage](02-cli-usage.md) | every switch, every exit code | 10 min |
| 3 | [Interactive TUI](03-interactive-tui.md) | all six pages and every key | 10 min |
| 4 | [Capability interpretation](04-capability-interpretation.md) | the three-layer model and why it matters | 15 min |
| 5 | [Deep report and export](05-deep-report-and-export.md) | full reports, TXT and CSV | 10 min |
| 6 | [Platform notes and troubleshooting](06-platform-notes.md) | Windows, Linux, common errors | as needed |

---

## Suggested path

**"I just want to know if this machine can run AVX2."**
Tutorial 1 → Tutorial 2 (run `--report`) → Tutorial 4 (find the AVX row).

**"I am diagnosing why an application crashed."**
Tutorial 4 (understand L1 vs L2 vs L3) → Tutorial 5 (export a report to share).

**"I want to script against TinyCPU."**
Tutorial 2 (exit codes) → Tutorial 5 (CSV schema and status columns).

**"Something is not working."**
Tutorial 6.

---

## The one idea worth understanding

Most CPU tools answer "does the CPU support this feature?". TinyCPU answers a harder and more useful
question:

> **Can this process execute it right now — and if not, which layer is blocking it?**

That is why every capability is reported across three layers — hardware support, OS enablement, and
application usability — instead of a single yes/no.

[Tutorial 4](04-capability-interpretation.md) explains this in detail. If you read only one tutorial,
read that one.

---

## Conventions used in these tutorials

| Convention | Meaning |
|---|---|
| `./tinycpu` | the Linux binary; on Windows use `tinycpu.exe` |
| Exit code `0` / `1` / `2` | success / export refused (file exists) / export failed (bad path) |
| Screens shown in `text` blocks | real captures of the running program, ANSI escapes stripped |
| **Verified** | actually executed on the test machine |
| **Not verified** | stated as such, never presented as tested |

---

## What TinyCPU has and has not been tested on

**Verified:** Windows 11 (native) and Ubuntu 20.04.6 on WSL2, on an Intel Core i5-14600KF.

**Not verified:** AMD processors, bare-metal Linux, multi-socket systems, container environments,
hybrid P/E-core classification.

TinyCPU does not claim universal CPU compatibility. See
[Tutorial 6](06-platform-notes.md) for the full boundary.

---

## Documentation

* [English README](../../../README.md)
* [中文 README](../../../README.zh-CN.md)
* [Release preparation report](../../../reports/RELEASE-PREP/RELEASE-PREP-REPORT.md)
* [Known limitations](../../../reports/P6-D/P6-D-KNOWN-LIMITATIONS.md)

---

**Author:** Lei Meng · **Email:** evangel2022@163.com
