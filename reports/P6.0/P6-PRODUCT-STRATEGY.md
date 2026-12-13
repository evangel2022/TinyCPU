# TinyCPU P6.0 — Product Strategy

**Stage:** P6.0 read-only planning audit
**Baseline:** P5.2 (PASS)
**Date:** 2026-12-12
**Target product:** Cross-Platform CPU Diagnostic & Intelligence Console

Markers: **FACT** = verified from source/tests/history · **INFERENCE** = derived · **ASSUMPTION** = reasoned, unproven · **NOT_VERIFIED** = not established.

---

## 1. Product positioning

### 1.1 What TinyCPU actually is today

**[FACT]** TinyCPU is a **NASM x86-64, CRT-free, dual-platform CPU capability diagnostic tool**. Verified from source:

- 20 assembly source files, ~250 KB of NASM, zero C/C++/Rust/Python at runtime
- Windows: PE32+ x64, **KERNEL32.dll only**, 16 imports, no CRT (`dist/p5.2/windows-x86_64/tinycpu.exe`, 26,112 B)
- Linux: static ELF64, **0 PT_INTERP, 0 relocations, 0 undefined symbols** (`dist/p5.2/linux-x86_64/tinycpu`, 58,696 B)
- Interactive TUI (5 pages), classic CLI (32 lines, byte-stable since P1), 3 diagnostic CLI views (`--report`, `--cpuid`, `--features`)

**[FACT] Its genuinely distinctive asset is the three-layer capability model with recorded evidence** — not raw CPUID display. No mainstream CLI tool reports hardware / OS-enablement / application-usability as separate layers with the source bit, raw register word and derivation rule per capability. `cpuinfo`, `lscpu`, `coreinfo` and `hwinfo` report a flattened "Yes/No".

### 1.2 Positioning statement

> **TinyCPU answers "can this program actually run these instructions on this machine, and why?" — with the evidence for every verdict, on Windows and Linux, with no runtime dependency at all.**

That is a *capability/2 compliance* tool, not a *spec sheet* tool.

### 1.3 What it must NOT become

| Tempting but wrong | Why |
|---|---|
| A CPU spec sheet (more leaves, more fields) | Commodity; `lscpu` already wins; dilutes the evidence story |
| A benchmark / performance ranker | Least trustworthy thing to build on a VM-masked WSL2 host; invites meaningless "scores" |
| A single "CPU score" or grade | P5 explicitly forbade it; would destroy the auditability that is the product |
| A monitoring/telemetry agent | Different product class entirely |

---

## 2. Target users

| # | User | What they need | How TinyCPU serves it | Evidence of fit |
|---|---|---|---|---|
| **U1** | **Sysadmin / platform engineer** triaging "why does this binary crash with illegal instruction here but not there" | Separate *CPU lacks it* from *OS withheld the state* | L1 vs L2 vs L3 split; `SIGILL`-causing `CR0.EM`/`CR4.OSFXSR` distinguished from `XCR0` | **FACT** — P5.2 implements exactly this classification |
| **U2** | **Developer shipping SIMD-tuned software** (AVX2 dispatch paths) | Know whether a target can run the AVX2 branch | AVX/AVX2/FMA usability with OSXSAVE+XCR0 evidence | **FACT** — implemented, fault-injection proven |
| **U3** | **SRE / support engineer** collecting an artifact from a user's machine | One self-contained text file, no install, no dependency | Static binary + plain-text report, no runtime | **FACT** — 0 dependencies; export exists |
| **U4** | **Security / forensics analyst** | Trustworthy, auditable, offline tool | No network, no install, full evidence trail | **FACT** — no network code exists |
| **U5** | **Learner / technical writer** | Understand what the CPUID bits mean | Explorer with decoded-bit annotation + citations | **PARTIAL** — decoding exists for 14 capabilities only |

**[INFERENCE]** U1/U2/U3 are the paying/primary audience. U5 is reputational, not commercial.

---

## 3. Differentiation

| Capability | TinyCPU | `lscpu`/`/proc/cpuinfo` | `cpuinfo` | `coreinfo` (Sysinternals) | `hwinfo` |
|---|---|---|---|---|---|
| Hardware / OS / Usability as separate layers | **✔ with evidence** | ✘ flags only | ✘ | ✘ | ✘ |
| Per-capability source leaf + bit + raw word | **✔** | ✘ | ✘ | partially | ✘ |
| Explicit "unobservable from user mode" state | **✔ (P5.2)** | ✘ | ✘ | ✘ | ✘ |
| AVX OS-state gate proven by fault injection | **✔ (8–9 checks)** | ✘ | ✘ | ✘ | ✘ |
| Zero runtime dependency, static | **✔** | n/a | ✘ (Python) | ✘ (.NET) | ✘ |
| Same binary logic on Windows + Linux | **✔ shared core** | ✘ | ✘ | ✘ | ✘ |
| Topology / cache | **✘ MISSING** | ✔ | ✔ | ✔ | ✔ |
| Benchmark | **✘ MISSING** | ✘ | ✘ | ✔ | ✔ |

**[FACT]** Differentiation is real and defensible **only in the three-layer evidence column**. **[INFERENCE]** In every other row TinyCPU is behind or equal — which is exactly why the roadmap must deepen the evidence story rather than chase feature parity.

---

## 4. Functional boundaries (explicit non-goals)

**In scope (P6):**

1. Trustworthy **environment identification** (OS version, virtualization state) — *currently hardcoded, see §5*
2. **CPU topology** (packages / cores / threads / cache) from CPUID, with VM caveats
3. **Rule-integrity self-assertion** (no silent `UNSET`, complete rule coverage)
4. **Shareable export** (TXT + CSV, atomic, never overwrite)
5. **Deep diagnostic report** consolidating identity + CPUID + capability + topology + limitations

**Out of scope permanently or deferred:**

- JSON output (excluded by every phase's constraints)
- Network / remote collection / telemetry
- GUI, charts, animation
- AVX-512, cache-perf, frequency/thermal monitoring beyond topology reporting
- Benchmark **as an authoritative score** — see §6

---

## 5. The single most important strategic finding

**[FACT]** The OS identity and virtualization status are **compile-time string constants**, not detected:

```asm
main.asm:97      txt_os_win     db "Windows 11 x64", 0
main.asm:98      txt_virt_win   db "Physical host (no hypervisor-detectable guest)", 0
linux_main.asm:94  txt_os_linux db "Ubuntu 20.04.6 LTS / WSL2 kernel", 0
linux_main.asm:95  txt_virt_wsl2 db "Virtualized (WSL2 VM) - not bare metal", 0
```

**[FACT]** No OS-version or hypervisor detection code exists (`grep` for `RtlGetVersion|GetVersion|uname|/proc/version|IsWow64` → zero matches).

**[INFERENCE — high confidence]** This is the **largest credibility risk in the product**. The whole value proposition is "we tell you the evidence". A tool that prints `Physical host (no hypervisor-detectable guest)` on a Windows VM is making a **false factual claim**, and `Ubuntu 20.04.6 LTS` would be wrong on any other distro.

**[INFERENCE] Therefore environment identification graduates from a cosmetic line to a P6 correctness requirement.** This is not a nice-to-have.

---

## 6. Benchmark: strategically deferred

**[FACT]** No timing capability exists in the product (no `RDTSC`, no `QueryPerformanceCounter`, no `clock_gettime` anywhere in `src/`).

**[FACT] The measurement environment actively hostile to honest benchmarking:**

| Interference source | Evidence in this project |
|---|---|
| Hypervisor CPUID masking | WSL2 reports max basic `0x1c`, native Windows `0x20` — **same machine** |
| Logical-processor renumbering | leaf `0x0B` EDX = `0x18` (Windows) vs `0x0a` (WSL2) — **same machine** |
| Host CPU scheduling | WSL2 is a VM; guest scheduling is not authoritative |
| Frequency scaling / turbo | Leaf `0x15`/`0x16` present but **not decoded**; no P-state visibility |
| Shared cache with host | Unknown under virtualization |

**[INFERENCE] A microbenchmark run inside WSL2 would measure the *host's* contention more than the CPU's capability.** Publishing such numbers as a "CPU performance" result would be exactly the "假冒真实硬件验证" the taskbook forbids.

**Recommendation: DEFER benchmark to P6.2+ or permanently decline it.** If ever built, it must be labelled a *relative, machine-local, non-comparable microbenchmark* and must never emit a composite score.

---

## 7. Recommended roadmap

| Phase | Scope | Rationale | Exit condition |
|---|---|---|---|
| **P6.0** | This audit (read-only) | Establish truth before building | 3 reports accepted |
| **P6 MVP** | ① Environment identification (real detection) ② Topology ③ Export TXT/CSV ④ Rule integrity assertions ⑤ Consolidated report | Fixes the false-claim defect **and** adds shareable evidence | All P52 regression + new suites pass on both platforms |
| **P6.1** | Application ISA compatibility analysis | Needs a supported-requirement model; builds on the 3-layer engine | Schema + per-app comparison correct on both platforms |
| **P6.2+** | Benchmark (only if ever) | Hostile measurement environment; low credibility value | Would need controlled-hardware validation first |

**[INFERENCE] The ordering is mandatory, not arbitrary:** P6 MVP fixes a *false report* before adding *more report surface*. Shipping topology and CSV on top of a tool that misstates the OS would multiply the misinformation.

---

## 8. Release readiness (answering the product question)

**Question 8: after P6 MVP, would the project meet public-release technical conditions?**

**[FACT] What already qualifies:**

- Zero-dependency static binaries on both platforms — verified
- 0 CRT / libc linkage — verified by PE imports and ELF section inspection
- Deterministic, byte-stable classic CLI — verified (SHA256 identical across P5→P5.2)
- Strong regression harness: 51 Windows + 52 Linux + 8/9 AVX-injection + 34 TUI checks
- Honest status vocabulary and preserved history across 6 phases

**[FACT] What currently blocks a credible public release:**

| # | Blocker | Severity |
|---|---|---|
| B1 | **OS/virtualization identity is a hardcoded claim that can be false** | **HIGH — must fix before release** |
| B2 | No topology — users will expect core/thread counts from a "CPU console" | MEDIUM |
| B3 | Export is TXT-only, no CSV, target path is a fixed filename in CWD | MEDIUM |
| B4 | Rule integrity is not self-asserted (`L2R_UNSET` can survive silently — see gap analysis) | MEDIUM |
| B5 | **[FACT] No LICENSE/NOTICE and copyright holder unconfirmed** — a public release without a licence is not distributable | **HIGH — legal, but outside this project's authority** |
| B6 | Single-hardware validation: only Intel i5-14600KF tested; **no AMD, no bare-metal Linux, no Windows VM** | **HIGH for any compatibility claim** |

**[INFERENCE] Answer:** **No.** After P6 MVP the project would have strong *technical* release conditions, but B5 (licence) and B6 (hardware coverage) are outside what engineering alone can clear. B1 would have been fixed. A defensible public claim after P6 MVP would be narrow and honest:

> "A zero-dependency CPU capability diagnostic for x86-64 Windows and Linux, validated on Intel Core (12th–14th gen) under native Windows 11 and WSL2; reports hardware support, OS enablement and application usability separately with per-capability evidence."

Anything broader — especially any AMD or bare-metal guarantee — remains **NOT_VERIFIED**.
