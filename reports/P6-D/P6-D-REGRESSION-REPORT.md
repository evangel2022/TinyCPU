# TinyCPU P6-D — Regression Report

Markers: **FACT** executed · **INFERENCE** derived · **NOT_VERIFIED** not established.

---

## 1. Purpose

P6-C touched 15 production source files including `src/features.asm` (which holds the AVX/XGETBV
gate). This report records the full regression proving nothing that worked before stopped working.

---

## 2. Regression matrix

**[FACT] 301 checks, 301 PASS, 0 FAIL** across both platforms.

| Suite | Baseline at P6-B | P6-D result | Verdict |
|---|---|---|---|
| P5.2 regression (Windows) | 51 PASS | **51 PASS** | no regression |
| P6-A env + rule integrity (Windows) | 20 PASS | **20 PASS** | no regression |
| P6-B topology/cache/hv (Windows) | 42 PASS | **42 PASS** | no regression |
| P6-B injection (Windows) | 22 PASS | **22 PASS** | no regression |
| TUI real console (Windows) | 33 PASS | **34 PASS** | +1 (new page) |
| AVX injection (Windows) | 8 PROVEN | **8 PROVEN** | no regression |
| P5.2 regression (Linux) | 52 PASS | **52 PASS** | no regression |
| AVX injection (Linux) | 9 PROVEN | **9 PROVEN** | no regression |
| P6-C completion (Windows) | — | **63 PASS** | new |

**[FACT]** The TUI count rose from 33 to **34** because a sixth page gained its own render check —
not because an assertion was loosened. No check was deleted, merged or skipped anywhere in this phase.

---

## 3. The specific guarantees re-proven

### 3.1 AVX / XGETBV safety gate

**[FACT]** `src/features.asm` was modified (one stack local moved), so this was the highest-risk change
and was re-proven from scratch:

| Check | Result |
|---|---|
| G1 survives injected `OSXSAVE = NOT_SUPPORTED` | PASS |
| G2 full report still emitted | PASS |
| G3 `AVX OS Enabled = NOT_AVAILABLE`, **XGETBV not consulted** | PASS |
| G4 `AVX Usable = NOT_SUPPORTED` despite hardware support | PASS |
| G5 AVX2 degrades | PASS |
| G6 FMA degrades | PASS |
| G7 **BMI1/BMI2 unaffected** | PASS |
| G8 XGETBV reachable only through the OSXSAVE-guarded call | PASS |
| G9 (Linux) release binary built without the fault-injection define | PASS |

**[FACT]** Windows **8/8 PROVEN**, Linux **9/9 PROVEN**.

### 3.2 P5.2 four-rule model

**[FACT]** Unchanged and re-verified:

| Check | Meaning | Result |
|---|---|---|
| D2 | POPCNT/BMI1/BMI2 → `NO_OS_GATE` | PASS |
| D2b | SSE family + AES-NI → `UNOBSERVABLE_PRIVILEGED` | PASS |
| D2c | MMX → `TRANSIENT_OS_MANAGED` (not `NO_OS_GATE`) | PASS |
| D2d | AVX family → `MEASURED` | PASS |
| D2e | MMX and SSE/AES-NI do not share a rule | PASS |
| L1–L6 | rule descriptions, no retired text, OS-REQ consumption, privileged disclaimer, MEASURED only for AVX, L3 derivation unchanged | PASS |

### 3.3 Classic CLI byte compatibility

**[FACT]** The classic 32-line output is **byte-identical to the P5.2 binary** (692 bytes, compared
directly against `dist/p5.2/windows-x86_64/tinycpu.exe`). Linux likewise produces 32 lines with no
ANSI escapes.

### 3.4 Other surfaces

| Surface | Result |
|---|---|
| `--cpuid` | PASS on both platforms |
| `--features` | PASS on both platforms |
| `--topology` | PASS on both platforms |
| `--report` | all 10 sections, both platforms |
| TUI five original pages | PASS (P4–P7) |
| TUI keys, resize, console restore, export | PASS (K/Z/E series) |

---

## 4. Regressions that occurred and were fixed

**[FACT] Five transient regressions appeared during P6-C and were each resolved before the final run.**
They are recorded because the record should show what broke, not only that it ended green.

| # | Regression | Cause | Resolution |
|---|---|---|---|
| R1 | `--report` showed every capability as `NOT_SUPPORTED` with `raw 0x00000000` | the D1 stack-local relocation broke a composed index expression (`[rbp-64 + 8]` did not follow the base to `[rbp-120]`) | corrected the composed offsets |
| R2 | Export wrote 0-byte files | `terr_export` locals aliased the Win64 outgoing-argument slots | moved locals clear of `[rsp+32..48]` |
| R3 | Every export reported write failure | the WriteFile result was held in caller-saved EDI across `CloseHandle` | moved it to callee-saved R12 and added a zero-byte check |
| R4 | P5.2 test D5 failed | the new report's `OK`/`FAIL` verdict words collided with the forbidden-token list | reworded to `consistent` / `INCONSISTENT` |
| R5 | TXT export segfaulted on Linux only | the capture sink popped an unpushed RBX | made it a tail call |

**[INFERENCE]** All five were caught by the regression suites rather than by inspection, which is the
argument for running the full matrix after touching shared code.

---

## 5. Test-tooling changes made during P6-D

**[FACT]** These are test-infrastructure changes, not product changes:

| File | Change | Why |
|---|---|---|
| `tests/avx_safety_gate.ps1` | module list += `report6`, `export6` | the injected build must link the new modules |
| `tests/avx_safety_gate_linux.sh` | module list and link line += `report6`, `export6`; CRLF → LF | same, plus a line-ending fault introduced by editing |
| `tests/p6a_env_rule.ps1` | module list += `report_topo`, `topo_cpuid`, `topo_collect`, `report6`, `export6` | same |
| `tests/p6b_inject.ps1` | `RELEASE_MODS` += `report6`, `export5`-equivalent modules | same |
| `tests/win_tui_verify.ps1` | page table gains Topology; Export moves to key 6 | the page set genuinely changed |
| `tests/p6c_completion.ps1` | new | P6-C acceptance suite |

**[FACT] No assertion was weakened and no test was deleted.**

---

## 6. NOT_VERIFIED

| # | Item |
|---|---|
| N1 | Regression on AMD hardware |
| N2 | Regression on bare-metal Linux |
| N3 | Long-duration soak testing (no run exceeded a few minutes) |
