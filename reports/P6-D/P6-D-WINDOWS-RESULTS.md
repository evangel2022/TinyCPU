# TinyCPU P6-D — Windows Results

Markers: **FACT** executed · **INFERENCE** derived · **NOT_VERIFIED** not established.

---

## 1. Binary under test

| Item | Value |
|---|---|
| Path | `dist/p6d/windows-x86_64/tinycpu.exe` |
| Size | **41 472 bytes** |
| SHA-256 | `8BAD48B56745F793F4E8838A5FE59855FC099589691A3C17B51E1F4E68CEEED1` |
| Format | PE32+ x64, subsystem CUI |
| Imports | **KERNEL32.dll only**, 16 functions |
| Modules | 21 assembled, 0 failures |

---

## 2. Suites executed

**[FACT] All commands below were run from `E:\AI-Apps\TinyCPU` against the binary above.**

| # | Suite | Command | Checks | PASS | FAIL | Log |
|---|---|---|---|---|---|---|
| W1 | P5.2 regression | `pwsh tests\p5_suite.ps1 -Exe <exe> -OutFile logs\P5-REGRESSION-WINDOWS.txt` | 51 | **51** | 0 | `reports/P6-D/logs/P5-REGRESSION-WINDOWS.txt` |
| W2 | P6-A env + rule integrity | `pwsh tests\p6a_env_rule.ps1 -Exe <exe> -OutFile logs\P6A-TEST-WINDOWS.txt` | 20 | **20** | 0 | `reports/P6-D/logs/P6A-TEST-WINDOWS.txt` |
| W3 | P6-B topology/cache/hv | `pwsh tests\p6b_topology.ps1 -Exe <exe> -OutFile logs\P6B-TEST-WINDOWS.txt` | 42 | **42** | 0 | `reports/P6-D/logs/P6B-TEST-WINDOWS.txt` |
| W4 | P6-B injection | `pwsh tests\p6b_inject.ps1 -OutFile logs\P6B-TEST-INJECT.txt` | 22 | **22** | 0 | `reports/P6-D/logs/P6B-TEST-INJECT.txt` |
| W5 | P6-C completion | `pwsh tests\p6c_completion.ps1 -Exe <exe> -OutFile reports\P6-C\P6C-TEST-WINDOWS.txt` | 63 | **63** | 0 | `reports/P6-C/P6C-TEST-WINDOWS.txt` |
| W6 | TUI real console | `pwsh tests\win_tui_verify.ps1 -Quick -Exe <exe> -OutFile logs\TUI-WINDOWS.txt` | 34 | **34** | 0 | `reports/P6-D/logs/TUI-WINDOWS.txt` |
| W7 | AVX fault injection | `pwsh tests\avx_safety_gate.ps1` (with `TINYCPU_AVX_REPORT_DIR` redirected) | 8 | **8** | 0 | `reports/P6-D/logs/avx-win/AVX-SAFETY-GATE.txt` |
| | **TOTAL** | | **240** | **240** | **0** | |

---

## 3. Evidence-kind breakdown

**[FACT]** Taken verbatim from the per-check kind labels in the logs:

| Suite | RUN | INJECT | STATIC |
|---|---|---|---|
| W1 P5.2 | 48 | 2 | 1 |
| W2 P6-A | 10 | 3 | 7 |
| W3 P6-B hardware | 28 | 0 | 14 |
| W4 P6-B injection | 0 | **22** | 0 |
| W5 P6-C | 53 | 0 | 10 |
| W6 TUI | 34 | 0 | 0 |
| W7 AVX injection | 0 | **8** | 0 |
| **Total** | **173** | **35** | **32** |

**[FACT]** The three kinds are never conflated: a RUN check executed the shipped binary, an INJECT
check executed a purpose-built binary containing a CPUID test double, and a STATIC check inspected
source or artefact text.

---

## 4. Selected runtime evidence

**[FACT] Classic CLI: 32 lines, 692 bytes, byte-identical to the P5.2 binary.**

**[FACT] Deep report sections present:** IDENTITY, THREE-LAYER CAPABILITY MATRIX, RAW EVIDENCE,
XSAVE / AVX STATE EVIDENCE, RULE INTEGRITY, CPU TOPOLOGY, CACHE HIERARCHY, HYPERVISOR,
DATA PROVENANCE, DETECTION LIMITS.

**[FACT] Topology (hardware):**

```
Source leaf   : CPUID leaf 0x1F (V2 extended topology)
0 SMT  2 LP    1 CORE 20 LP    2 logical processors per core, 20 per package
L1D 49152 B 12x64   L1I 32768 B 8x64   L2 2097152 B 16x64   L3 25165824 B 12x64
Hypervisor: DETECTED, present bit 1, max leaf 0x4000000c, vendor "Microsoft Hv"
```

**[FACT] Rule integrity:** `g_cap_unset_count = 0`, `g_cap_rule_errors = 0`, verdict `consistent`.

**[FACT] Export:** TXT 6 752 B, CSV 2 282 B, second attempt refused (exit 1) with the file's SHA-256
unchanged.

**[FACT] TUI:** six pages, `Topology5` present, idle CPU 0.000–0.623 %, all 34 checks pass.

---

## 5. Injection coverage

**[FACT] 22 P6-B collector injections** drive the real collector through a table-driven CPUID double:
missing `0x1F` (fallback to `0x0B`), both leaves absent, multi-subleaf walk, all-zero terminator,
unknown level type, subleaf cap, duplicate levels, unknown cache type, cache-type-0 terminator,
impossible geometry, absent cache, out-of-range leaf, hypervisor present/absent/unidentifiable,
implausible namespace bound, and max-basic-leaf 0.

**[FACT] 8 AVX injections** prove the XGETBV gate: with OSXSAVE forced to `NOT_SUPPORTED`, XGETBV is
never consulted, AVX/AVX2/FMA degrade to `NOT_SUPPORTED` while hardware still reports support, and
BMI1/BMI2 are unaffected.

---

## 6. NOT_VERIFIED

| # | Item |
|---|---|
| N1 | Any non-Intel CPU |
| N2 | A Windows guest VM other than this Hyper-V host |
| N3 | Multi-socket topology |
| N4 | Hypervisor `present bit = 0` on real hardware |
