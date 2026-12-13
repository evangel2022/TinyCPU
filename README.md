# TinyCPU

**A zero-dependency CPU diagnostic console for x86-64 Windows and Linux — written entirely in NASM assembly.**

<sub>English · **[中文](README.zh-CN.md)**</sub>

| | |
|---|---|
| **Author** | **Lei Meng** |
| **Email** | **evangel2022@163.com** |
| **Version** | `v0.1.0-dev` (pre-release, P6-D complete) |
| **License** | **[Apache License 2.0](LICENSE)** — see [License](#license) |

---

## What TinyCPU is

TinyCPU is a single-binary CPU diagnostic tool that answers a question most tools do not: **not just
"does this CPU support AVX2?", but "can this process actually execute AVX2 right now, and why?"**

It reports every capability in three separate layers — hardware support, OS enablement, and
application usability — and shows the raw CPUID evidence behind each verdict.

It is written entirely in x86-64 NASM assembly and links against **no C runtime and no libc**:

* **Windows** — a PE32+ executable whose only imported module is `KERNEL32.dll`.
* **Linux** — a statically linked ELF64 executable with no interpreter, no dynamic section, and no
  shared-library dependencies.

There is nothing to install. Copy one file and run it.

---

## Key capabilities

| Capability | What it does |
|---|---|
| **CPU identity** | Vendor, brand string, family/model/stepping, max CPUID leaves |
| **CPUID exploration** | Every leaf within the declared maximum, with raw EAX/EBX/ECX/EDX |
| **Three-layer capability analysis** | Hardware support → OS enablement → application usability, for 14 instruction sets |
| **OS-state evidence** | Raw register word, leaf:subleaf, register, bit, and a machine-readable reason code for every verdict |
| **Topology discovery** | Logical processors per level (SMT / core / package) via CPUID leaf `0x1F`, falling back to `0x0B` |
| **Cache discovery** | L1/L2/L3 type, size, ways, line size, and sharing, computed from CPUID leaf `0x04` |
| **Hypervisor detection** | Gated detection of the CPUID hypervisor namespace with vendor identification |
| **Interactive TUI** | Six pages with full keyboard navigation, resize handling, and idle CPU near zero |
| **CLI** | A stable 32-line summary plus four detailed diagnostic views |
| **TXT and CSV export** | Shareable reports that never overwrite an existing file |

---

## Feature overview

### CPU identity and CPUID exploration

TinyCPU reads the vendor string from `CPUID.0`, the brand string from `CPUID.0x80000002–4`, and
decodes family/model/stepping from `CPUID.1`. It then enumerates every basic and extended CPUID leaf
**within the maximum leaf the CPU itself declares** — it never probes beyond that boundary, because
doing so is undefined behaviour.

### Three-layer capability analysis

Every instruction set is evaluated in three layers:

| Layer | Question it answers | How it is determined |
|---|---|---|
| **L1 — Hardware support** | Does this CPU have the feature at all? | the CPUID support bit |
| **L2 — OS enablement** | Has the OS made the required state available? | `CR0`/`CR4` gates and, for AVX, `XGETBV` |
| **L3 — Application usability** | Can *this process* execute it now? | derived from L1 and L2 by a documented rule |

This separation is the core of the product. A CPU can report `SUPPORTED` at L1 while the OS has
withheld the state at L2, making L3 unusable — and that is invisible to tools that show only a
flattened yes/no.

### OS-state semantics and evidence reporting

Some gates are **privileged**. `CR0.EM`, `CR0.TS`, `CR4.OSFXSR` and `CR0.MP` cannot be read from user
mode. TinyCPU therefore does not pretend to measure them: it states the architectural gate and labels
the reason `UNOBSERVABLE_PRIVILEGED`. Only the AVX layer is genuinely *measured*, through a guarded
`XGETBV`.

Reasons are explicit and stable:

| Reason | Meaning |
|---|---|
| `NO_OS_GATE` | no OS arbitration exists (general-purpose-register-only instruction sets) |
| `TRANSIENT_OS_MANAGED` | the `CR0.TS` lazy-save class — normal OS state, recovered via `#NM` + `CLTS` |
| `UNOBSERVABLE_PRIVILEGED` | the gate is architecturally real but unreadable from user mode |
| `MEASURED` | the gate was actually observed via `XCR0` |
| `LEAF_ABSENT` | the CPU declares no such CPUID leaf |
| `NOT_CHECKED` | detection did not run |

### CPU topology and cache discovery

Topology is read from CPUID leaf `0x1F` (extended topology), falling back to `0x0B` when `0x1F` is
unavailable. Every level is enumerated by walking subleaves until a zero terminator, with hard caps so
malformed CPUID can never cause an unbounded loop.

Cache information comes from leaf `0x04`, with size computed by the documented formula
`(Ways+1) × (Partitions+1) × (LineSize+1) × (Sets+1)` in 64-bit arithmetic that rejects overflow and
physically implausible results.

### Hypervisor detection and its limits

TinyCPU reads the CPUID hypervisor namespace **only when `CPUID.1:ECX[31]` is set**, and only the base
leaf `0x40000000`. It reports the state, the present bit, the maximum hypervisor leaf and the raw
vendor 4CC.

It does **not** interpret that vendor string as a specific product. `Microsoft Hv` is reported as an
identifier, not as "you are running Hyper-V in a WSL2 container". That inference is left to you.

### CLI and interactive TUI

Run with no arguments in a terminal and you get the interactive TUI. Pass any switch and you get plain
text suitable for piping or redirection.

### Detailed TXT and CSV reports

Both formats are produced with exclusive-create semantics: an existing file is **refused**, never
overwritten. The CSV uses stable column names and separates status from value, so a blank cell can
never be mistaken for a measured zero.

---

## Screenshots

All screenshots are captured from the actual shipped binary (a terminal recording of the real TUI,
with ANSI escapes stripped). Nothing is mocked up.

**Overview page**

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

**Capability matrix (Features page)**

```text
Instruction Set Capability Matrix--------------------------------------------------------
  CAPABILITY          HW (hardware)    OS (enablement)   USE (app usability)
> MMX     YES           N/A             SUPPORTED
  SSE           YES           N/A             SUPPORTED
  ...
  AVX           YES           YES             SUPPORTED
  AVX2          YES           YES             SUPPORTED
  FMA           YES           YES             SUPPORTED
HW = CPUID bit only.  OS = OS state.  USE = what this process may execute.
```

**Topology page**

```text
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
```

More pages and full-resolution captures: [`docs/assets/tutorial/`](docs/assets/tutorial/).

---

## Supported platforms and verified environments

### Architecture

`x86-64` only. These are 64-bit binaries and will not run on 32-bit x86.

### What has actually been verified

| Property | Verified value |
|---|---|
| CPU | Intel Core i5-14600KF (Raptor Lake, family 6, model 0xB7, stepping 1) |
| Windows | Windows 11, build 26300, native (hypervisor present) |
| Linux | Ubuntu 20.04.6 LTS under **WSL2**, kernel `6.18.58.1-microsoft-standard-WSL2` |
| Sockets | single socket |

**Verified:** both binaries build, run, and pass the full regression suite on the environments above.

### What has NOT been verified

Please read this before relying on TinyCPU in an unfamiliar environment.

* **AMD processors** — never tested. The AMD cache leaf `0x8000001D` and topology leaf `0x8000001E`
  are **not implemented**; on an AMD CPU the cache section will report `NOT_AVAILABLE`.
* **Bare-metal Linux** — never tested (only WSL2 was available).
* **Multi-socket systems** — never tested.
* **Hybrid P/E-core classification** — CPUID leaf `0x1A` is not decoded, so cores are counted but not
  classified.
* **Container environments** — untested.
* **Windows versions other than 11** — untested.
* **A guest where the hypervisor-present bit is clear** — this branch is exercised only by an
  injected test build, never by real hardware.

TinyCPU does **not** claim universal CPU compatibility. It reports what it observes on the machine it
runs on, and labels what it cannot observe.

---

## Download and run

TinyCPU ships as one file per platform, with no installer and no dependencies.

### Windows x86-64

```
tinycpu.exe            41,472 bytes
SHA-256  BED48742D8098670BA1A9679AD6D4242F980D32B18A80F135C3CFCA6ABF82295
```

### Linux x86-64

```
tinycpu                95,816 bytes
SHA-256  9BAAC2B9EC4317D068305D8E71642349B8CA4772C7270AEFD81095FC773EA04D
```

**Windows** — copy `tinycpu.exe` anywhere and run it from a terminal:

```bat
tinycpu.exe
```

**Linux** — copy it, make it executable, and run it:

```bash
chmod +x tinycpu
./tinycpu
```

**Verify your download:**

```bash
# Linux
sha256sum tinycpu

# Windows PowerShell
Get-FileHash .\tinycpu.exe -Algorithm SHA256
```

> **Note:** the binaries are not code-signed. Windows SmartScreen may warn on first run of an
> unsigned executable — that is expected for this project's current state.

---

## CLI usage

TinyCPU recognises ten switches. Running with no switch opens the interactive TUI when a terminal is
attached, and falls back to plain text otherwise.

| Switch | Output |
|---|---|
| *(none)* | Interactive TUI if a real terminal is attached, else the classic report |
| `--cli`, `-c`, `--no-tui`, `--plain` | Force the classic 32-line plain-text report |
| `--report` | Full deep diagnostic report (10 sections) |
| `--cpuid` | Raw CPUID leaf dump |
| `--features` | Instruction-set dependency analysis |
| `--topology` | Topology, cache and hypervisor detail |
| `--export-txt <path>` | Write the deep report to a text file |
| `--export-csv <path>` | Write structured tables to a CSV file |

> **There is no `--help` switch.** An unrecognised argument is ignored and the classic report is
> printed. This is verified behaviour, not an omission in the docs — see
> [Tutorial 2](docs/tutorial/en/02-cli-usage.md).

### Exit codes

| Code | Meaning |
|---|---|
| `0` | success (for exports: file written) |
| `1` | export refused — the target file already exists |
| `2` | export failed — bad path or missing path argument |

### Verified examples

```bash
# Classic plain-text summary (32 lines)
./tinycpu --cli

# Full deep report
./tinycpu --report

# Raw CPUID dump
./tinycpu --cpuid

# Export a text report (fails if report.txt already exists)
./tinycpu --export-txt report.txt

# Export CSV
./tinycpu --export-csv report.csv
```

Real output of `--features`:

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

Full captured outputs: [`docs/assets/tutorial/cli-*.txt`](docs/assets/tutorial/).

---

## TUI usage and keyboard controls

Launch with no arguments in a terminal window.

### Pages

| Key | Page | Contents |
|---|---|---|
| `1` | **Overview** | CPU identity, architecture, environment |
| `2` | **Features** | Capability matrix across the three layers |
| `3` | **CPUID** | Scrollable raw leaf/subleaf dump |
| `4` | **System** | OS, platform, virtualization, detection scope |
| `5` | **Topology** | Topology levels, cache hierarchy, hypervisor info |
| `6` | **Export** | Write the report to the configured path |

### Controls

| Key | Action |
|---|---|
| `Up` / `Down` | move the selection within the page |
| `Left` / `Right` | previous / next page (wraps) |
| `Tab` | next page |
| `Shift+Tab` | previous page |
| `1`–`6` | jump directly to a page |
| `Enter` | activate the selected action |
| `R` | re-run detection |
| `F1` | help overlay |
| `Esc` | back to Overview |
| `Q` | quit (restores the terminal) |

The TUI idles at approximately 0 % CPU — it blocks on console input rather than polling.

---

## TXT and CSV export

Two ways to export:

**From the CLI** — the file is created only if it does not already exist:

```bash
./tinycpu --export-txt report.txt
./tinycpu --export-csv report.csv
```

**From the TUI** — page `6`, select *Action*, press `Enter`. The report is written to the path shown on
that page.

### Overwrite protection

Both platforms use exclusive-create semantics (`CREATE_NEW` on Windows, `O_EXCL` on Linux). If the
target exists, the export is **refused** and the existing file is left byte-for-byte untouched:

```text
$ ./tinycpu --export-txt report.txt     # first time
$ echo $?
0
$ ./tinycpu --export-txt report.txt     # second time
$ echo $?
1
```

Delete or rename the file to export again.

### What the CSV contains

Seven sections with stable column names — `environment`, `capabilities`, `topology`, `cache`,
`hypervisor`, `integrity`, `limitations`. Status columns are always separate from value columns, so a
blank numeric cell means "not computed", never "zero".

A real sample: [`docs/assets/tutorial/export-sample.csv`](docs/assets/tutorial/export-sample.csv).

---

## Technical architecture

### Source layout

```text
src/
  cpuid.asm            CPUID instruction wrapper, XGETBV
  cpuid_explore.asm    bounded leaf/subleaf enumeration
  cpu_info.asm         vendor, brand, family/model/stepping
  features.asm         instruction-set detection, AVX/XGETBV safety gate
  cap_table.asm        the 14 capability definitions and their rules
  capability.asm       three-layer derivation engine
  topo_collect.asm     topology / cache / hypervisor collection
  topo_cpuid.asm       real CPUID provider for the topology layer
  environ_hv.asm       hypervisor detection gate
  win_environ.asm      Windows OS version detection
  linux_environ.asm    Linux distribution and kernel detection
  report.asm           classic 32-line report
  report5.asm          three-layer matrix and evidence formatter
  report6.asm          deep diagnostic report
  report_topo.asm      topology / cache / hypervisor view
  export6.asm          TXT and CSV export
  tui.asm, tui_pages.asm, tui.inc     interactive TUI
  win_*.asm, linux_*.asm              platform backends
  shared.inc, capability.inc, topo.inc, environ.inc, tui.inc
```

### Runtime dependency notes

| Platform | Dependency result |
|---|---|
| Windows | `KERNEL32.dll` only — 16 imported functions, **no CRT**, no MSVCRT/UCRT/VCRuntime |
| Linux | static ELF64 — 0 `PT_INTERP`, no dynamic section, 0 undefined symbols, 0 relocations |

The Windows binary imports: `GetStdHandle`, `GetLastError`, `Sleep`,
`GetNumberOfConsoleInputEvents`, `GetConsoleMode`, `SetConsoleMode`, `ReadConsoleInputW`,
`GetConsoleScreenBufferInfo`, `WriteConsoleW`, `CreateFileW`, `WriteFile`, `CloseHandle`,
`ExitProcess`, `GetCommandLineW`, `GetModuleHandleW`, `GetProcAddress`.

### The AVX safety gate

`XGETBV` raises `#UD` — killing the process — if the CPU/OS does not advertise `OSXSAVE`. TinyCPU
only executes `XGETBV` after verifying `CPUID.1:ECX[27]`, and this is proven by fault injection: a
build with `OSXSAVE` forced to zero is verified to **not** consult `XGETBV`, to report AVX/AVX2/FMA as
unusable, and to leave BMI1/BMI2 unaffected.

### Build and test

Assembled with NASM and linked without a C runtime.

```powershell
# Windows
nasm -f win64 -I src/ -o build/<m>.obj src/<m>.asm
link /subsystem:console /machine:x64 /entry:tc_entry /nodefaultlib ...
```

```bash
# Linux
nasm -f elf64 -I src/ -o obj/<m>.o src/<m>.asm
ld -m elf_x86_64 -static -nostdlib --build-id=none -e _start -o tinycpu obj/*.o
```

### Continuous integration

Every push to `main` runs [`.github/workflows/ci.yml`](.github/workflows/ci.yml) on GitHub-hosted
runners. It does not deploy, tag, or release anything, and needs no secrets. It checks:

* the Linux build assembles and links, and the published release artifact still matches its
  recorded SHA-256 (a fresh build is reported but not pinned — its bytes depend on the
  assembler and linker versions on the host);
* the static-link guarantees hold — 0 `PT_INTERP`, 0 undefined symbols;
* every CLI view produces real content, and the deep report contains all ten sections with both rule
  integrity counters at zero;
* TXT/CSV export works and overwrite protection still refuses with exit code 1 / 2;
* the **published Windows binary** runs, carries no absolute developer path, and passes its privacy
  regression;
* every relative Markdown link in the repository resolves, the documented hashes match the real
  files, the historical P6-D binaries are unchanged, and `LICENSE` is Apache-2.0.

The hardware-dependent regression suites under `tests/` require a real Windows console and specific
CPUID behaviour, so they are run manually; their results are recorded under `reports/`.

---

## Test and verification summary

| Suite | Checks | Result |
|---|---|---|
| Platform acceptance (Windows) | 51 | PASS |
| Environment + rule integrity (Windows) | 20 | PASS |
| Topology / cache / hypervisor (Windows) | 42 | PASS |
| CPUID injection (Windows) | 22 | PASS |
| Deep report + export + TUI page (Windows) | 63 | PASS |
| TUI real-console (Windows) | 34 | PASS |
| AVX fault injection (Windows) | 8 | **PROVEN** |
| Platform acceptance (Linux) | 52 | PASS |
| AVX fault injection (Linux) | 9 | **PROVEN** |
| **Total** | **301** | **301 PASS, 0 FAIL** |

Tests are labelled by kind and never conflated:

* **RUN** — executed the shipped binary on real hardware.
* **INJECT** — executed a purpose-built binary containing a CPUID test double, to drive failure paths
  that real hardware will not produce on demand.
* **STATIC** — inspected source or artefact text.

Detailed evidence: [`reports/P6-D/`](reports/P6-D/) and [`reports/P6-C/`](reports/P6-C/).

---

## Known limitations

* **AMD is untested.** AMD-specific cache and topology leaves are not implemented.
* **Bare-metal Linux is untested.** Only WSL2 was available.
* **Multi-socket systems are untested.**
* **Hybrid P/E cores are not classified** — leaf `0x1A` is not decoded.
* **Under a hypervisor, topology and cache describe the guest**, not the silicon. TinyCPU says so on
  every affected page rather than presenting guest figures as physical hardware.
* **Privileged gates are not measured.** `CR0`/`CR4` are unreadable from user mode; the tool reports the
  architectural rule and labels it `UNOBSERVABLE_PRIVILEGED`.
* **Hypervisor leaves above `0x40000000` are deliberately not read.**
* **The binaries are not code-signed.**
* **Release provenance** is also recorded as SHA-256 manifests under `reports/`, so artefacts
  can be verified independently of Git history.
* **No long-duration soak testing** has been performed.

Full register: [`reports/P6-D/P6-D-KNOWN-LIMITATIONS.md`](reports/P6-D/P6-D-KNOWN-LIMITATIONS.md).

---

## License

**TinyCPU is released under the [Apache License 2.0](LICENSE).**

Copyright (c) 2026 **Lei Meng**

The full license text is in the [`LICENSE`](LICENSE) file at the root of this repository, and the
canonical version is published at <https://www.apache.org/licenses/LICENSE-2.0>.

### What this means for you

| Permission | Grant |
|---|---|
| Commercial use | ✅ permitted |
| Modification | ✅ permitted |
| Distribution | ✅ permitted |
| Private use | ✅ permitted |
| Patent use | ✅ permitted — **explicit patent grant** |
| Sublicensing | ✅ permitted |
| Trademark use | ❌ not granted |
| Liability / warranty | ❌ not provided |

### Your obligations

If you distribute TinyCPU or a work based on it, you must:

* include a copy of the Apache License 2.0,
* retain all copyright, patent, trademark and attribution notices,
* state the changes you made to any modified files,
* include any `NOTICE` file if one is present (see below),
* not use the author's trademarks without permission.

### Third-party notices

TinyCPU has **no third-party runtime dependencies**. Both binaries are built from this repository's own
assembly sources, with no vendored libraries, no package manifest, and no linked third-party code. The
Windows binary imports only `KERNEL32.dll` from the operating system; the Linux binary is statically
linked with no external libraries.

Consequently:

* **No `NOTICE` file is required**, and none is provided — there is no third-party attribution to
  carry. This is not an oversight.
* The Apache-2.0 adoption of TinyCPU does **not** imply that any dependency is Apache-2.0; it simply
  means there are none.
* Apache License 2.0 itself is a document published by the Apache Software Foundation under its own
  terms; it is referenced, not bundled as third-party code.

### Prior licensing status

Before this release, TinyCPU carried no license. All prior versions were published without an explicit
grant. Apache License 2.0 applies to this release and to subsequent versions; it cannot retroactively
grant rights over copies distributed earlier without a license.

---

## Documentation

| Document | Contents |
|---|---|
| [README.zh-CN.md](README.zh-CN.md) | 中文版说明（Chinese README） |
| [Tutorial 1 — Download and first launch](docs/tutorial/en/01-download-and-first-launch.md) | getting started |
| [Tutorial 2 — CLI usage](docs/tutorial/en/02-cli-usage.md) | every switch, verified |
| [Tutorial 3 — Interactive TUI](docs/tutorial/en/03-interactive-tui.md) | all six pages, every key |
| [Tutorial 4 — Capability interpretation](docs/tutorial/en/04-capability-interpretation.md) | the three layers explained |
| [Tutorial 5 — Deep report and export](docs/tutorial/en/05-deep-report-and-export.md) | TXT and CSV workflows |
| [Tutorial 6 — Platform notes and troubleshooting](docs/tutorial/en/06-platform-notes.md) | Windows, Linux, common errors |

Chinese tutorials: [`docs/tutorial/zh-CN/`](docs/tutorial/zh-CN/).

Release delivery report: [`reports/FINAL-RELEASE/FINAL-DELIVERY-REPORT.md`](reports/FINAL-RELEASE/FINAL-DELIVERY-REPORT.md).

---

## Author and contact

**Lei Meng**
**Email: evangel2022@163.com**

Bug reports, questions, and licensing enquiries are welcome at the address above.

---

<sub>TinyCPU `v0.1.0-dev` · pre-release · English README · [中文](README.zh-CN.md)</sub>
