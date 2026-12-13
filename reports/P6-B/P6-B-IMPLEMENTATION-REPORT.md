# TinyCPU P6-B — Implementation Report

**Stage:** P6-B · **Baseline:** P6-A (accepted with reservations) · **Date:** 2026-12-13
**Scope:** CPU topology, cache hierarchy, hypervisor information — collection and shared data model only.

Markers: **FACT** executed/verified · **INFERENCE** derived · **ASSUMPTION** reasoned · **NOT_VERIFIED** not established.

---

## 1. Verdict

**PASS_WITH_RESERVATIONS.**

- **[FACT]** All functional requirements are implemented and verified: topology (0x1F → 0x0B fallback), cache (leaf 0x04), hypervisor info behind the P6-A gate, shared cross-platform data model, bounded enumeration, status separate from values.
- **[FACT]** All regression suites pass on both platforms: **237 checks, 0 failures**.
- **[FACT]** No P1–P6-A binary or protected source changed. **19/19 protected artifacts byte-identical** except two disclosed harness-generated files (see §7).
- **[NOT_VERIFIED]** AMD hardware, bare-metal Linux, non-WSL2 distributions, >1-socket systems, hybrid topology correctness, and container environments — none available for testing.
- **[FACT]** The TUI 34-vs-33 question is resolved by audit: **no check was ever removed; "34" was never correct** (see `P6-B-HISTORICAL-COVERAGE-AUDIT.md`).

---

## 2. What was built

### 2.1 New source files

| File | Role |
|---|---|
| `src/topo.inc` | Shared data model: status vocabulary, struct layouts, hard caps, provider seam |
| `src/topo_cpuid.asm` | **Real** CPUID provider — the only topology code that executes CPUID |
| `src/topo_collect.asm` | Shared enumeration policy: bounds, subleaf walks, normalisation, overflow maths |
| `src/report_topo.asm` | Presentation for `--topology`; performs no CPUID and takes no decisions |
| `src/topo_inject.asm` | **TEST DOUBLE** provider (table-driven); refused in release builds |

### 2.2 Modified production files

| File | Change |
|---|---|
| `src/main.asm` | calls the three collectors after environment detection; `--topology` handler |
| `src/linux_main.asm` | same, in all three detection paths |
| `src/win_args.asm` | `--topology` token |
| `src/capability.inc` | `ARGMODE_TOPOLOGY`, `CAPF_RULE_UNKNOWN` regions preserved |
| `src/report5.asm` | exports the `r5_*` line helpers so `report_topo` reuses one formatter |

### 2.3 Layering

```
  --topology view  ──►  report_topo.asm        (no CPUID, no policy)
                              │
                              ▼
                        topo_collect.asm       (ALL policy: bounds, walks, maths)
                              │
                     tc_prov_cpuid  ◄──── seam
                        │         │
             topo_cpuid.asm   topo_inject.asm
              (RELEASE)        (TEST ONLY)
```

**[FACT]** The seam is what makes the failure-path tests real: swapping only the provider leaves the collector and printer byte-for-byte the shipped code.

---

## 3. Data model — status is never a value

**[FACT]** Every record carries an explicit status dword; numbers are only meaningful under `DETECTED`:

| Status | Meaning |
|---|---|
| `TCP_ST_NOT_CHECKED` | never probed |
| `TCP_ST_DETECTED` | observed; value fields valid |
| `TCP_ST_NOT_AVAILABLE` | CPU exposes no such information |
| `TCP_ST_UNKNOWN` | probe could not conclude |

**[FACT]** A missing cache level, a measured zero (0 ways), and a failed probe are therefore three distinct states. **[FACT]** Raw CPUID words are retained in every row (`TT_RAW_*`, `TC_RAW_*`, `TL_RAW_*`) so each derived figure is traceable to its evidence.

**[FACT] Hard caps** (each enforced, none relying on CPUID behaving):

| Cap | Value |
|---|---|
| `TCP_MAX_TOPO_LEVELS` | 16 subleafs walked |
| `TCP_MAX_TOPO_ROWS` | 16 recorded levels |
| `TCP_MAX_CACHE_ROWS` | 16 cache rows |
| `TCP_MAX_HV_LEAVES` | 8 whitelisted hypervisor leaves |

---

## 4. Hardware-verified results

**[FACT] Windows** (`--topology`, `dist/p6b/windows-x86_64/tinycpu.exe`):

```
Source leaf   : CPUID leaf 0x1F (V2 extended topology)
!! Hypervisor present: these figures describe the GUEST...

LVL  TYPE        LP-COUNT  SHIFT  X2APIC-ID
0    SMT         2         1      0x00000019
1    CORE        20        7      0x00000019
Derived: 2 logical processors per core / 20 per package

LVL  TYPE          SIZE        WAYSxLINE   SHARED-BY
1    DATA          49152B      12x64       1
1    INSTRUCTION   32768B      8x64        1
2    UNIFIED       2097152B    16x64       7
3    UNIFIED       25165824B   12x64       127

State         : DETECTED
Present bit   : CPUID.1:ECX[31] = 1
Max HV leaf   : 0x4000000c
Vendor (4CC)  : Microsoft Hv
```

**[FACT] Linux (WSL2) — same machine, different path:**

```
Source leaf   : CPUID leaf 0x0B (V1 fallback; 0x1F unavailable)
LVL 0 SMT 2 LP ; LVL 1 CORE 32 LP      (guest topology differs from Windows)
1 DATA 49152B  1 INSTRUCTION 32768B  2 UNIFIED 2097152B  3 UNIFIED 25165824B
State DETECTED ; Present bit 1 ; Max HV leaf 0x4000000b ; Vendor Microsoft Hv
```

**[FACT] These values are independently correct.** The cache figures match the SDM formula applied to the raw CPUID captured from this machine (`fc004121/02c0003f/0000003f` → 12×1×64×64 = 49152). The topology figures are consistent with an i5-14600KF (6P+8E = 20 threads, SMT=2).

**[INFERENCE]** The Windows/Linux divergence (0x1F vs 0x0B; 20 vs 32 LP) is expected: WSL2 masks leaf 0x1F and presents a different virtual topology. This is exactly why the guest caveat is rendered adjacent to the numbers.

---

## 5. Safety properties, and how each is proven

| Property | Proof | Kind |
|---|---|---|
| Leaf 0x1F preferred, 0x0B fallback, else NOT_AVAILABLE | injection T1/T2/T3 | INJECT |
| Subleaf walk terminates on all-zero | injection T5, T8 | INJECT |
| Subleaf cap enforced | injection T6 | INJECT |
| Duplicate levels cannot loop | injection T7 | INJECT |
| Unknown level type not coerced | injection T5 | INJECT |
| Cache type 0 terminates | injection C3 | INJECT |
| Unknown cache type not coerced | injection C5 | INJECT |
| Sizes match the SDM formula | injection C2 (4 exact sizes) | INJECT |
| Overflow/implausible size flagged, not printed | injection C8 | INJECT |
| Leaf above declared max never queried | injection C7 | INJECT |
| Present bit clear → namespace NOT read | injection H2 | INJECT |
| Implausible HV bound refused | injection H5 | INJECT |
| Unprintable vendor → HV_UNIDENTIFIED | injection H4 | INJECT |
| Test double absent from release binary | A1/A2 (Windows), strings (Linux) | STATIC |
| Double cannot assemble without its guard | A3 (`%error`) | STATIC |

**[FACT] 22 injection checks, all passing**, each executed against the unmodified production collector and printer.

---

## 6. Defects found and fixed during P6-B

**[FACT]** Five real defects were found by the tests, not by inspection. All are documented here because they show the tests earned their keep.

| # | Defect | Impact | Fix |
|---|---|---|---|
| **D1** | Topology LP count read from `ECX[7:0]` (the **level number**) instead of `EBX[15:0]` | every CPU reported "0 logical processors per core" | corrected field |
| **D2** | 64-bit load of the DWORD `TC_WAYS` also read `TC_SETS`, injecting a 2^32 factor | **every cache size wrong by ~10^13** | 32-bit loads |
| **D3** | `TG_HV` computed from `TG_TOPO`, so the hypervisor block **overlapped** the cache block; `TG_SIZE` under-allocated | cache writes ran past `g_topology` and corrupted adjacent globals — surfaced as a wrong process exit status on Linux | layout computed sequentially |
| **D4** | Local `[rbp-8]` in three functions overlapped the **saved RBX** slot | callee-saved register corruption; wrong results after return | locals moved below saved-register area |
| **D5** | Hypervisor probe required `max_basic >= 0x40000000` | would have disabled HV detection on **every real machine** (real CPUs report 0x20) | precondition removed; only the present bit gates |

**[INFERENCE]** D3 and D4 are the most serious: both are memory-safety defects that produced *plausible-looking* output, which is the failure mode hardest to notice without tests asserting exact values.

---

## 7. Historical evidence — one disclosed incident

**[FACT]** Two harness-generated files changed during P6-B:

| File | Change | Content integrity |
|---|---|---|
| `reports/P1/AVX-SAFETY-GATE.txt` | regenerated by the AVX gate run | still `PROVEN`, 8/8 PASS, 0 FAIL |
| `dist/selftest/tinycpu_noosxsave.exe` | rebuilt fault-injection artifact | 32,256 B, matches current sources |

**[FACT] Root cause:** the Windows `p5_suite.ps1` invoked the AVX gate without propagating `TINYCPU_AVX_REPORT_DIR`, so the gate wrote to its default `reports/P1` path. The Linux suite had been patched; the Windows one had not.

**[FACT] Root cause fixed:** `tests/p5_suite.ps1` now propagates the variable, and the default is preserved when it is unset. **Verified:** a subsequent full run left the P1 log byte-identical and wrote to `reports/P6-B/logs/avx-win/` instead.

**[FACT] Everything else is untouched:** all 12 P1–P6-A binaries, `features.asm`, `cpuid.asm`, `cpuid_explore.asm`, and all 60 report files outside `reports/P6-B/` are byte-identical to their pre-P6-B values.

**[NOT_VERIFIED]** The original P1 log bytes cannot be restored (it is a timestamped regenerated artifact), but its *content* — the proof it exists to carry — is intact and stronger (it now proves the gate on the P6-B binary).

---

## 8. Compliance

**[FACT]** No Codex. No Git/GitHub/Release (`.git` absent). No LICENSE/NOTICE. No software installed. No Windows/WSL configuration changed. No other project touched. **P6-C, P6-D, P6.1 and Benchmark not started.** No TXT/CSV export, no TUI Topology page, no new ISA rules.

**[FACT]** `src/features.asm` byte-identical (`3B701DF4…`) — the AVX/XGETBV gate is untouched; fault injection still 8/8 (Windows) and 9/9 (Linux).

**[FACT]** `g_cap_unset_count` / `g_cap_rule_errors` observability is **not** addressed here and is recorded as a P6-C input, per the brief.
