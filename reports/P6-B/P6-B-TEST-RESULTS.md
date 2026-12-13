# TinyCPU P6-B — Test Results

Markers: **FACT** executed · **INFERENCE** derived · **NOT_VERIFIED** not established.

---

## 1. Summary — 237 checks, 0 failures

| # | Suite | Checks | PASS | FAIL | Result | Log |
|---|---|---|---|---|---|---|
| 1 | P6-B topology/cache/HV (real hardware, Windows) | 42 | **42** | 0 | **PASS** | `P6B-TEST-WINDOWS.txt` |
| 2 | P6-B injection (deterministic CPUID double) | 22 | **22** | 0 | **PASS** | `P6B-TEST-INJECT-WINDOWS.txt` |
| 3 | P5.2 regression (Windows) | 51 | **51** | 0 | **PASS** | `logs/P5-REGRESSION-WINDOWS.txt` |
| 4 | P6-A env + rule integrity (Windows) | 20 | **20** | 0 | **PASS** | `logs/P6A-TEST-WINDOWS.txt` |
| 5 | TUI real-console (Windows) | 33 | **33** | 0 | **PASS** | `logs/TUI-WINDOWS.txt` |
| 6 | AVX fault injection (Windows) | 8 | **8** | 0 | **PROVEN** | `logs/avx-win/AVX-SAFETY-GATE.txt` |
| 7 | P5.2 regression (Linux) | 52 | **52** | 0 | **PASS** | `logs/P5-REGRESSION-LINUX.txt` |
| 8 | AVX fault injection (Linux) | 9 | **9** | 0 | **PROVEN** | `logs/avx-linux/AVX-SAFETY-REPORT-linux.txt` |
| | **Total** | **237** | **237** | **0** | | |

**[FACT] TUI idle CPU: 0.000 %** (single-core basis) on the final run.

---

## 2. Real hardware vs injected — the distinction that matters

| Kind | Count | Meaning |
|---|---|---|
| **RUN** — executed against the shipped binary on real hardware | **28** (of the 42) | observed behaviour of this machine |
| **INJECT** — executed against a test build with a CPUID double | **22** | deterministic exercise of failure paths |
| **STATIC** — source/binary inspection | **14** (of the 42) | structural guarantees |

**[FACT] The 28 RUN checks** cover: topology rows captured, 0x1F/0x0B source leaf, multi-level walk, SMT and CORE levels present, non-zero LP/core, guest caveat rendered, four cache levels, plausible sizes, line size, hypervisor state/bit/bound/vendor/disclaimer, plus legacy CLI and the three existing views.

**[FACT] The 22 INJECT checks** cover the paths this hardware will never produce. Each is listed in `P6-B-IMPLEMENTATION-REPORT.md` §5 with its ID.

**[INFERENCE] Why this split matters:** a suite that only ran on this machine would silently "pass" the branches for a missing 0x1F, an unknown cache type, or `present bit = 0` — because none of those occur here. The injection suite is the only evidence those branches work.

---

## 3. Injection method (and why it is trustworthy)

**[FACT]** For each injection case the script:
1. rewrites the CPUID table in `tests/topo_inject_stub.asm`,
2. links a binary from the **unmodified release sources**, with only `src/topo_cpuid.asm` replaced by `src/topo_inject.asm`,
3. runs `--topology` and asserts on the text.

**[FACT]** The collector (`topo_collect.asm`) and printer (`report_topo.asm`) under test are therefore **byte-identical to the shipped code**; only the CPUID answer source differs.

**[FACT] Three independent guards keep the double out of release builds:**

| Guard | Evidence |
|---|---|
| `%error` unless `-DTCP_BUILD_TEST_DOUBLE` | check A3 |
| Duplicate-symbol collision with the real provider | both define `tc_prov_cpuid` |
| Release-binary scan for markers | checks A1, A2 — `TCP_TEST_DOUBLE_MARKER`, `TSTUB_MARKER`, `tcp_double_table` all **absent** |

**[FACT] Independently confirmed on both shipped binaries:**

```
Windows  TCP_TEST_DOUBLE_MARKER: absent   TSTUB_MARKER: absent   tcp_double_table: absent
Linux    markers found by strings: 0
```

---

## 4. Historical test logs

**[FACT] All logs were redirected to `reports/P6-B/logs/` and `reports/P6-B/`.** The AVX harnesses accept `TINYCPU_AVX_REPORT_DIR` and the Linux suite accepts `TINYCPU_BUILD_ROOT`, both added in P6-A/P6-B.

**[FACT] One overwrite still occurred and is disclosed** — see §7.

---

## 5. What the tests caught (they were not decorative)

**[FACT] Five real defects were found by these tests, not by reading the code:**

| # | Defect | Caught by |
|---|---|---|
| D1 | LP count read from the wrong register (`ECX[7:0]` = level number) | real-hardware run showed "0 LP per core" |
| D2 | 64-bit load of a DWORD field multiplied sizes by 2^32 | real-hardware run showed absurd sizes |
| D3 | `g_topology` block layout overlapped and under-allocated | Linux exit status became 1 |
| D4 | Function locals overlapped the saved-RBX slot | callee-saved corruption after return |
| D5 | Hypervisor probe demanded `max_basic >= 0x40000000` | hypervisor section degenerated to UNKNOWN on real hardware |
| D6 | Physically impossible cache size printed as a measurement | injection C8 initially failed |

**[INFERENCE]** Every one of these produced *plausible-looking* output. Without assertions on exact values, all six would have shipped.

---

## 6. NOT_VERIFIED

| # | Item |
|---|---|
| N1 | AMD hardware (topology, cache `0x8000001D`, `0x8000001E`) |
| N2 | Bare-metal Linux |
| N3 | Windows guest VM other than this Hyper-V host |
| N4 | Hypervisor `present bit = 0` on real hardware — **only the double exercised it** |
| N5 | `HV_UNIDENTIFIED` on real hardware — **only the double exercised it** |
| N6 | Multi-socket systems |
| N7 | Hybrid P/E core classification (leaf 0x1A not decoded) |
| N8 | Container-visible topology |
| N9 | Non-WSL2 Linux distributions |

---

## 7. Historical evidence incidents

**[FACT] Two harness-generated files changed during P6-B:**

| File | Why | Content intact? |
|---|---|---|
| `reports/P1/AVX-SAFETY-GATE.txt` | AVX gate rewrote its own log | **yes** — still `PROVEN`, 8/8 PASS, 0 FAIL |
| `dist/selftest/tinycpu_noosxsave.exe` | fault-injection build regenerated | **yes** — 32,256 B, matches current sources |

**[FACT] Root cause:** `tests/p5_suite.ps1` invoked the AVX gate without propagating `TINYCPU_AVX_REPORT_DIR`, so the gate wrote to its default `reports/P1` path. (The Linux suite had already been patched; the Windows one had not.)

**[FACT] Root cause FIXED and verified:** the Windows suite now propagates the variable while preserving the default when unset. A subsequent full run left `reports/P1/AVX-SAFETY-GATE.txt` **byte-identical** and wrote to `reports/P6-B/logs/avx-win/` instead.

**[FACT] Everything else untouched:** all 12 P1–P6-A binaries, `src/features.asm`, `src/cpuid.asm`, `src/cpuid_explore.asm`, and all 60 report files outside `reports/P6-B/` are byte-identical to their pre-P6-B values (verified against the snapshot in `build/p6b_guard.json`).

---

## 8. Reproducing

```powershell
# release build, Windows
nasm -f win64 -I src/ -o build/p6b/<m>.obj src/<m>.asm     # 19 modules
link /nologo /subsystem:console /machine:x64 /entry:tc_entry /nodefaultlib `
     /out:dist/p6b/windows-x86_64/tinycpu.exe <objects> <kernel32.Lib>

# ---- tests ----
pwsh tests/p6b_topology.ps1 -Exe dist/p6b/windows-x86_64/tinycpu.exe
pwsh tests/p6b_inject.ps1                     # builds its own doubles
$env:TINYCPU_AVX_REPORT_DIR='reports/P6-B/logs/avx-win'
pwsh tests/p5_suite.ps1 -Exe <exe>
pwsh tests/p6a_env_rule.ps1 -Exe <exe>
pwsh tests/win_tui_verify.ps1 -Quick -Exe <exe>
pwsh tests/avx_safety_gate.ps1

# Linux
TINYCPU_EXE=<elf> TINYCPU_OUT=<out> TINYCPU_WORK=<dir> bash tests/p5_suite.sh
TINYCPU_BUILD_ROOT=<dir> bash tests/avx_safety_gate_linux.sh
```
