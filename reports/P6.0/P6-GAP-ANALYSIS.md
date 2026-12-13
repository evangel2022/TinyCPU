# TinyCPU P6.0 — Gap Analysis

**Stage:** P6.0 read-only audit · **Baseline:** P5.2 PASS · **Date:** 2026-12-12

Markers: **FACT** verified by reading source/tests/reports · **INFERENCE** derived · **ASSUMPTION** reasoned · **NOT_VERIFIED** not established.

**Method note [FACT]:** every status below was established by reading `src/`, `tests/` and `reports/`. **No README or summary report was taken as proof of implementation.** No source file, test, script or report was modified; no build or test was executed.

---

## 1. Current capability matrix

### 1.1 Detection core

| # | Capability | Status | Source evidence |
|---|---|---|---|
| 1.1 | CPU vendor string (CPUID.0 EBX/EDX/ECX) | **IMPLEMENTED** | `cpu_info.asm tc_cpu_read_vendor`; verified test **B1** decodes vendor from the raw dump |
| 1.2 | Brand string (0x80000002–4) | **IMPLEMENTED** | `cpu_info.asm tc_cpu_read_brand`; `TC_BRAND_OK` flag; CLI `CPU Brand` line |
| 1.3 | Family / Model / Stepping | **IMPLEMENTED** | `cpu_info.asm tc_cpu_decode_fms`; CLI lines; test **T4/K2** |
| 1.4 | Max basic / extended leaf | **IMPLEMENTED** | `tc_cpu_query_max_leaves`; test **A1/A4/A5** |
| 1.5 | Leaf/Subleaf enumeration | **PARTIAL** | `cpuid_explore.asm` enumerates **all basic leaves ≤ max**, all extended ≤ max ext, **but subleaf 0 only — except leaf 7 which gets subleaf 1**. Leaf `0x0D` (XSAVE, many subleaves), `0x04` (cache, one per cache level), `0x0B`/`0x1F` (topology, one per level) are **truncated at subleaf 0**. |
| 1.6 | Raw EAX/EBX/ECX/EDX per row | **IMPLEMENTED** | 32-byte `CX_ROW` records; `--cpuid` prints 43 rows on Windows |
| 1.7 | Boundary safety (no CPUID past declared max) | **IMPLEMENTED** | `cpuid_explore.asm` guards; test **A2** re-parses and asserts 0 violations |
| 1.8 | Decoded-bit annotation | **PARTIAL** | 14 bits decoded (`cap_table.asm`); everything else raw-only, with TUI stating it explicitly |
| 1.9 | **CPU topology (packages/cores/threads)** | **MISSING** | grep for `0x0B/0x1F/topolog/thread/core/smt` → only the leaf is *dumped raw*, never *decoded*. No level walk. |
| 1.10 | **Cache topology** | **MISSING** | leaf `0x04` and `0x8000001D` are dumped raw only; `0x1D` returns all-zero on this CPU (unimplemented) |
| 1.11 | **Logical processor count / affinity** | **MISSING** | grep `GetSystemInfo|GetActiveProcessorCount|sched_getaffinity|sysconf` → **0 matches** |
| 1.12 | **Hybrid (P/E core) detection** | **MISSING** | leaf `0x1A` (`0x40000001`) is dumped raw; no decode |
| 1.13 | **ISA requirement vs capability comparison** | **MISSING** | no concept of a target application anywhere in `src/` |

### 1.2 Three-layer capability model

| # | Capability | Status | Source evidence |
|---|---|---|---|
| 2.1 | L1 hardware support from CPUID bit | **IMPLEMENTED** | `capability.asm` `.l1_set`; test **K4** re-derives all 14 from quoted raw bits |
| 2.2 | L2 OS enablement | **IMPLEMENTED** | four-rule dispatch; AVX path measures XCR0 |
| 2.3 | L3 application usability | **IMPLEMENTED** | non-AVX `L3=L1`; AVX gated; test **L6** |
| 2.4 | Raw evidence retained per capability | **IMPLEMENTED** | `struct tc_cap`: leaf, subleaf, reg, bit, raw, flags, XCR0, OS_REQ, L2_REASON |
| 2.5 | `L2_REASON` (P5.2) | **IMPLEMENTED** | 7 reason codes; printed in `--report`; tests **D2–D2e**, **L1–L5** |
| 2.6 | `CR_OS_REQ` consumed | **IMPLEMENTED** | `capability.asm:199-200` copies to `CAP_OS_REQ`; test **L3** asserts 14/14 |
| 2.7 | Rule isolation MMX / XMM / AVX | **IMPLEMENTED** | dispatch order `AVX → MMX → XMM → BIT_ONLY`; AVX first; test **D2e** |
| 2.8 | Four status tokens only | **IMPLEMENTED** | test **D5** asserts no foreign vocabulary |

### 1.3 Interfaces

| # | Capability | Status | Source evidence |
|---|---|---|---|
| 3.1 | Classic CLI, 32 lines, no ANSI | **IMPLEMENTED** | 692 B, SHA256 `A7A90045…` identical P5→P5.2 |
| 3.2 | `--report` three-layer matrix + evidence | **IMPLEMENTED** | `report5.asm`; Windows 59 lines |
| 3.3 | `--cpuid` deep dump | **IMPLEMENTED** | 43 Windows rows, bounded table |
| 3.4 | `--features` dependency analysis | **IMPLEMENTED** | 4 rule definitions printed |
| 3.5 | `--cli` / `-c` / `--no-tui` / `--plain` | **IMPLEMENTED** | Linux `argv` scan; Windows `GetCommandLineW` scan |
| 3.6 | Unknown switch ignored | **IMPLEMENTED** | test **J7** |
| 3.7 | TUI 5 pages | **IMPLEMENTED** | 34/34 real-console checks; 0.000 % idle CPU |
| 3.8 | TUI resize + small-terminal hint | **IMPLEMENTED** | tests Z1–Z5 |
| 3.9 | Mode = real terminal capability, not env guess | **IMPLEMENTED** | `GetConsoleMode` both handles / `tcgetattr` both fds |
| 3.10 | **Export TXT** | **IMPLEMENTED** | `terr_export`; `O_EXCL` / `CREATE_NEW`; refusal verified |
| 3.11 | **Export CSV** | **MISSING** | no CSV code anywhere |
| 3.12 | Export path selectable | **MISSING** | fixed filename `tinycpu-report.txt` in CWD |
| 3.13 | **Consolidated deep report** (identity + CPUID + caps + topology + limits) | **PARTIAL** | `--report` covers identity + caps + evidence; **no topology, no explicit limitations section** |

### 1.4 Platform / environment identification — **the critical gap**

| # | Capability | Status | Source evidence |
|---|---|---|---|
| 4.1 | Platform string | **IMPLEMENTED** | compile-time constant |
| 4.2 | **OS version** | **PARTIAL → effectively MISSING** | **hardcoded**: `main.asm:97 "Windows 11 x64"`, `linux_main.asm:94 "Ubuntu 20.04.6 LTS / WSL2 kernel"`. **No detection code exists.** |
| 4.3 | **Virtualization status** | **PARTIAL → effectively MISSING** | **hardcoded**: `main.asm:98 "Physical host (no hypervisor-detectable guest)"`, `linux_main.asm:95 "Virtualized (WSL2 VM) - not bare metal"`. |
| 4.4 | Architecture string | **IMPLEMENTED** | compile-time (correct for a single-arch build) |
| 4.5 | Terminal size / interaction mode | **IMPLEMENTED** | live from `GetConsoleScreenBufferInfo` / `TIOCGWINSZ` |

**[FACT]** `grep -E 'RtlGetVersion|GetVersion|uname|/proc/version|IsWow64|GetNativeSystemInfo' src/` returns **zero matches**.

**[FACT]** Consequence: on a Windows guest VM the tool asserts *"Physical host (no hypervisor-detectable guest)"* — a **false claim**. On Fedora/Debian/Arch Linux it asserts *"Ubuntu 20.04.6 LTS"* — also false.

### 1.5 Build, dependency, test, history

| # | Capability | Status | Evidence |
|---|---|---|---|
| 5.1 | Windows build | **IMPLEMENTED** | NASM 3.02 → link 14.52; 26,112 B |
| 5.2 | Linux build | **IMPLEMENTED** | NASM 2.14.02 → ld 2.34; 58,696 B |
| 5.3 | Windows deps | **IMPLEMENTED** | KERNEL32.dll only; 16 imports; no CRT |
| 5.4 | Linux deps | **IMPLEMENTED** | static ELF64; 0 PT_INTERP, 0 dyn, 0 undef, 0 relocs |
| 5.5 | Test coverage | **IMPLEMENTED** | 51 Win + 52 Linux + 8/9 AVX-injection + 34 TUI |
| 5.6 | AVX fault injection | **IMPLEMENTED** | 8/8 Windows, 9/9 Linux, `PROVEN` |
| 5.7 | History preservation | **PARTIAL** | P1–P5.2 preserved **except** `reports/P5/TEST-LINUX.txt`, overwritten in P5.2 and marked SUPERSEDED (documented in `reports/P5.2/P5.2-TEST-RESULTS.md` §6) |
| 5.8 | Git version control | **MISSING (by constraint)** | `.git` absent; no commit history exists |

---

## 2. P6 candidate feasibility

### 2.1 Deep diagnostic report — **HIGH feasibility, LOW risk**

- **[FACT]** `report5.asm` + `capability.asm` already produce matrix + raw evidence + XSAVE block.
- **[INFERENCE]** Work is mostly *assembly of existing data* plus two new sections (topology, limitations).
- **[FACT]** Reuse: `r5_puts/r5_pad/r5_reason_desc` helpers, `tc_report5_caps`, `tc_cx_enumerate`.
- **Must not duplicate P5**: `--report` stays the capability view; P6 adds *topology* and *limitations* sections and a combined deep report.

### 2.2 CPU topology — **MEDIUM feasibility, HIGH interpretive risk**

| Source | Availability on this machine | Evidence |
|---|---|---|
| Leaf `0x0B` (extended topology) | **present**, subleaf 0 dumped: `EAX=1 EBX=2 ECX=0x100 EDX=0x18` | P5 runtime log |
| Leaf `0x1F` (V2 topology) | **present**, subleaf 0: `EAX=1 EBX=2 ECX=0x100 EDX=0x18` | P5 runtime log |
| Leaf `0x04` (deterministic cache) | **present**, subleaf 0: `EAX=0xfc004121` | P5 runtime log |
| Leaf `0x8000001D` (AMD cache) | **all zero → unimplemented** here | P5 runtime log |
| Leaf `0x1A` (hybrid) | present `0x40000001` | P5 runtime log |

**[FACT] Blocking technical fact:** the current enumerator writes **only subleaf 0** for these leaves. Topology requires walking subleaves until `EAX[4:0] == 0`, which the enumerator does not do. **This is a new enumeration loop, not a reuse of the existing one.**

**[FACT] Hostile-environment evidence (same physical CPU, two environments):**

| Leaf | Native Windows 11 | WSL2 Linux |
|---|---|---|
| Max basic leaf | `0x20` | `0x1c` |
| `0x0B:0` EDX (x2APIC id) | `0x18` | `0x0a` |

**[INFERENCE]** The x2APIC ID is **renumbered by the hypervisor**. Therefore any topology the tool reports under WSL2/VM describes the *virtual* CPU layout, not the silicon. Reporting "16 cores / 24 threads" inside WSL2 would be **a claim about the VM**, and stating it as the machine's topology would be misleading.

**Verdict: implementable, but only with a mandatory VM caveat rendered adjacent to the numbers.**

### 2.3 ISA compatibility analysis — **MEDIUM feasibility, needs a new input**

- **[FACT]** The 3-layer engine already yields "can this process execute X".
- **[FACT]** There is **no notion of a required ISA set** anywhere.
- **[INFERENCE]** Work = define a requirement schema (e.g. `avx2`, `sse4.2`, `bmi2`) + compare against L3, explicitly refusing to equate CPUID support with executability.
- **[INFERENCE]** Low technical risk; the danger is **design** risk — it must express "unsatisfied because OS withheld state" vs "unsatisfied because CPU lacks it", which the model already supports.

### 2.4 TXT/CSV export — **HIGH feasibility, LOW risk**

- **[FACT]** `terr_export` exists on both platforms with **atomic create**: Windows `CreateFileW(..., CREATE_NEW, ...)` (`win_term.asm:691`), Linux `open(O_WRONLY|O_CREAT|O_EXCL)` (`linux_term.asm`, `O_EXCL=0x80`).
- **[FACT]** Overwrite refusal verified on both platforms (tests E1–E3).
- **[FACT]** Path is currently the fixed `tinycpu-report.txt`; selecting a path is new work.
- **[INFERENCE]** CSV is a formatting exercise over the same `g_state` — no new detection, no new imports, no JSON.

### 2.5 Lightweight benchmark — **LOW feasibility value, HIGH risk — recommend DEFER**

- **[FACT]** No timing primitive exists; `RDTSC` would be a **new instruction surface** and a new safety consideration.
- **[FACT]** The only environment available is WSL2 (VM) + native Windows on a **shared, virtualized host**.
- **[INFERENCE]** Measurement would be dominated by host contention and hypervisor scheduling — the least defensible claim the tool could make.
- **[FACT]** `--report`/TUI already state benchmark is "not detected", so there is no gap to close.

---

## 3. Technical debt register

| # | Item | Evidence | Severity | Recommendation |
|---|---|---|---|---|
| **TD1** | **`L2R_UNSET` can survive silently.** Set at `capability.asm:202`; only converted by a rule branch. A future 15th capability added without a branch would keep `UNSET`; **no test asserts its absence** (`grep UNSET tests/` → 0). | `capability.asm:202`, `capability.inc:211` | **MEDIUM** | P6: add a post-build assertion + test that every capability's `L2_REASON != UNSET` |
| **TD2** | **No rule-completeness assertion.** Dispatch is `AVX → MMX → XMM → fall-through`. The fall-through silently treats *any* unknown rule as `RULE_BIT_ONLY`, so a typo'd new rule id would become "no OS gate" instead of failing. | `capability.asm:283-290` | **MEDIUM** | P6: replace fall-through with explicit `RULE_BIT_ONLY` compare + an `L2R_UNSET`-preserving "unknown rule" diagnostic (or assemble-time check) |
| **TD3** | **OS/virt identity hardcoded** (see §1.4) | `main.asm:97-98`, `linux_main.asm:94-95` | **HIGH** | P6 MVP: real detection or explicit "not detected" labelling |
| **TD4** | Topology leaves truncated at subleaf 0 | `cpuid_explore.asm` `cmp r12d,7` | **MEDIUM** | P6: subleaf-walk loop for 0x0B/0x1F/0x04 |
| **TD5** | Struct padding: `CAP_SIZE=56` with fields ending at offset 52 → 4 unused bytes | `capability.inc` 44/48 defined, 52..55 pad | **LOW** | Acceptable; allocate deliberately or document |
| **TD6** | `RULE_AES_GPR = 99` retained as a retired sentinel | `capability.inc:187` | **LOW** | Keep; it prevents silent aliasing (a *good* debt) |
| **TD7** | Export target path fixed to CWD | `main.asm`, `linux_main.asm` s_export_path_* | **LOW** | P6: allow path selection |
| **TD8** | `reports/P5/TEST-LINUX.txt` overwritten (P5.2), SUPERSEDED header added; original unrecoverable | `reports/P5.2/P5.2-TEST-RESULTS.md` §6 | **LOW (documented)** | Already disclosed; **recorded here for completeness** |
| **TD9** | No version control → no diffable provenance across phases | `.git` absent | **MEDIUM (process)** | Out of scope by constraint; note for the project owner |
| **TD10** | Only one CPU model tested (Intel i5-14600KF) | all test logs | **HIGH for release claims** | Extend hardware matrix before any broad compatibility statement |

**[FACT] Structural integrity is currently sound:** `CAP_SIZE=56`, `CAP_L2_REASON=48`, `CAP_OS_REQ=44`, `TC_CAPS_BYTES=784`, `TC_STATE_SIZE=984`, and **all 49 stride references across `src/` are symbolic — zero literal 48/56 strides**.

**[FACT] Rule isolation is intact:** dispatch checks `RULE_AVX_STATE` **first**; `src/features.asm` was not modified in P5.2 (hash unchanged), so the `XGETBV` guard is untouched.

---

## 4. Cross-platform feasibility

| Dimension | Windows x64 | Linux x86-64 | Marker |
|---|---|---|---|
| Build toolchain | NASM 3.02 + link 14.52 | NASM 2.14.02 + ld 2.34 | **FACT** |
| Artifact | PE32+ 26,112 B | static ELF64 58,696 B | **FACT** |
| Dependencies | KERNEL32.dll only (16 imports) | 0 PT_INTERP / 0 undef / 0 relocs | **FACT** |
| Detection core | shared `cpuid/cpu_info/features/cap_table/capability/cpuid_explore` | **identical sources** | **FACT** |
| TUI backend | `win_term.asm` (VT + INPUT_RECORD) | `linux_term.asm` (termios raw) | **FACT** |
| Export atomicity | `CREATE_NEW` | `O_EXCL` | **FACT** |
| CLI byte-stability | 692 B, SHA `A7A90045…` | 32 lines, 0 ESC | **FACT** |
| Test parity | 51 checks | 52 checks | **FACT** |
| **OS identity** | **hardcoded** | **hardcoded** | **FACT** |
| **Topology detail** | leaf 0x1F available | leaf 0x1F **masked** (max `0x1c`) | **FACT** |

### 4.1 Environment truth table

| Environment | Max basic leaf | Topology trustworthy? | Marker |
|---|---|---|---|
| Native Windows 11 (this host) | `0x20` | **closest to silicon** — still a guest if the host is virtualized | **FACT** observed |
| WSL2 (this host) | `0x1c` | **NO** — 0x1F masked; x2APIC id renumbered `0x18`→`0x0a` | **FACT** observed |
| Bare-metal Linux | unknown | expected authoritative | **NOT_VERIFIED** |
| Windows guest VM | unknown | **NO** — hypervisor controls leaves | **NOT_VERIFIED** |
| AMD any | unknown | unknown (leaf `0x8000001D` cache path untested; all-zero here) | **NOT_VERIFIED** |

**[FACT] The product already labels WSL2 correctly by luck of a hardcoded string**, but for the *right* reason it must detect it.

**[INFERENCE] Design rule for P6:** every topology figure must carry the environment it was observed in, and the tool must never present VM-renumbered topology as physical.

---

## 5. Risk and NOT_VERIFIED register

| # | Item | Marker |
|---|---|---|
| N1 | AMD hardware behaviour (any leaf, any rule) | **NOT_VERIFIED** |
| N2 | Bare-metal Linux behaviour | **NOT_VERIFIED** |
| N3 | Windows guest VM behaviour (hypervisor leaf masking) | **NOT_VERIFIED** |
| N4 | Topology correctness on CPUs >1 socket | **NOT_VERIFIED** |
| N5 | Hybrid (P/E core) decode correctness | **NOT_VERIFIED** (leaf 0x1A present but undecoded) |
| N6 | Container (Docker/LXC) view of topology | **NOT_VERIFIED** |
| N7 | Behaviour on non-WSL2 Linux distros | **NOT_VERIFIED** — and currently **misreported** by the hardcoded string |
| N8 | `L2R_UNSET` residue under a future rule addition | **NOT_VERIFIED** (no assertion) |
| N9 | Benchmark measurement error budget | **NOT_VERIFIED** (never measured; no timing code) |

---

## 6. Answering the required product questions

1. **Does TinyCPU already have a professional-diagnostics foundation?** **Yes, partially.** The evidence machinery (3-layer model, raw evidence, reason codes, fault-injection proof, zero-dependency static binaries) is genuinely professional-grade. The *environment identification* layer is not: it is hardcoded and can be false. **[FACT] + [INFERENCE]**

2. **Three most valuable P6 functions?**
   **(a) Real environment identification** (fixes a false claim — credibility)
   **(b) Topology with VM caveats** (closes the largest functional gap)
   **(c) Shareable TXT/CSV export + consolidated report** (makes it usable as evidence)

3. **What reuses existing code directly?** Report formatting (`report5.asm` helpers), CSV/export plumbing (`terr_export`), the 3-layer engine, the safe enumerator, both platform backends, the CLI/TUI dispatch, and the frozen classic CLI. **[FACT]**

4. **What needs new low-level CPU detection?** Subleaf-walking for `0x0B`/`0x1F`/`0x04` (topology + cache), and — on Linux — reading `/proc/cpuinfo`/`sysfs` for processor count; on Windows `GetActiveProcessorCount`/`GetLogicalProcessorInformationEx`. **[INFERENCE]** The latter would add **new KERNEL32 imports** (allowed: scope stays KERNEL32).

5. **What misfires in VM/WSL2?** Topology (leaf masked, ids renumbered), cache sizes, physical core/thread counts, and any benchmark. **[FACT] for the leaf/ID evidence; [INFERENCE] for the rest.**

6. **Should benchmark be deferred?** **Yes — strongly.** No timing code exists, the only available environment is virtualized, and the product already declares it out of scope. **[FACT] + [INFERENCE]**

7. **Minimal deliverable demo?** One static binary per platform that opens a TUI with a **Topology** page, prints a **consolidated deep report** to stdout with an explicit *Evidence / Limitations* footer, and writes **both TXT and CSV** (atomically, never overwriting) — while the classic 32-line CLI stays byte-identical. Details in `P6-MVP-SPEC.md`.

8. **Release-ready after P6?** **Technically close; not yet.** Blockers B1 (false environment claim) would be fixed, B2/B3/B4 closed. **B5 (no licence) and B6 (single-CPU validation) remain and are outside engineering's authority.** See `P6-PRODUCT-STRATEGY.md` §8.

---

## 7. Audit-scope evidence (zero modification)

**[FACT]** This audit was strictly read-only. Verified at 2026-12-12 23:23 against a
pre-audit baseline captured at 23:21:17:

| Check | Result |
|---|---|
| Files modified outside `reports/P6.0/` after the audit began (23:21:11) | **0** |
| Files created | **exactly 3**, all in `reports/P6.0/` |
| `reports/` directories | `P1, P2, P3, P4, P4.1, P5, P5.2, P6.0` (only P6.0 is new) |
| Source, tests, scripts, build scripts | **not modified, not executed** |
| `dist/` artifacts | **not rebuilt, not modified** |
| Builds run / tests run | **0 / 0** |
| `.git` | absent (no Git operation possible or attempted) |
| LICENSE/NOTICE created | 0 |
| Total project files (excl. `build/`) | 117 → **120** (+3 reports) |

**[FACT] Note on timestamps 23:09–23:12:** files `reports/P1/AVX-SAFETY-GATE.txt`,
`reports/P3/AVX-SAFETY-REPORT-linux.txt` and `dist/selftest/tinycpu_noosxsave.exe`
carry those times. They were written by the **preceding P5.2 turn** when the AVX
fault-injection harnesses were re-run — **not by this audit**. **[FACT]** Both logs
still record `PROVEN` with 8/8 and 9/9 PASS and 0 FAIL, so their content integrity
is intact. This is the same class of harness-regenerates-its-own-log event that
P5 disclosed, and is recorded here for completeness rather than as a new incident.

**[NOT_VERIFIED]** No runtime behaviour was observed in this audit beyond reading
existing P5/P5.2 logs. Every capability status in §1 is a **source/test read**,
not a newly executed test.
