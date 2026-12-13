# TinyCPU P6-D — Final Acceptance Report

**Project:** TinyCPU — Cross-Platform x86-64 CPU Diagnostic & Intelligence Console
**Stages:** P6-C (product completion) + P6-D (final acceptance), executed continuously
**Baseline:** P6-B PASS_WITH_RESERVATIONS
**Date:** 2026-12-13

Markers: **FACT** · **INFERENCE** · **ASSUMPTION** · **NOT_VERIFIED**.

---

## 1. FINAL VERDICT

# **PASS_WITH_RESERVATIONS**

**[FACT] Every quality-gate FAIL condition was checked and none occurred:**

| FAIL condition | Status | Evidence |
|---|---|---|
| AVX/XGETBV safety gate broken | **not broken** | 8/8 Windows, 9/9 Linux, PROVEN |
| P5.2 four-rule semantics broken | **not broken** | P5.2 regression PASS both platforms |
| Topology/cache out-of-bounds access | **none found** | 22 injection checks + 42 hardware checks |
| TXT/CSV could silently overwrite a user file | **impossible** | `CREATE_NEW` / `O_EXCL`, refusal tested |
| TUI unrecoverable console damage | **none** | 34/34 real-console checks including all Z-series |
| Undisclosed historical overwrite | **none undisclosed** | 16/16 protected artefacts unchanged; 2 disclosed regenerations |
| Either platform build failure | **both build** | 21/21 and 20/20 modules, link 0 |
| No-CRT/libc architecture violation | **intact** | KERNEL32-only; static ELF64, 0 dynamic objects |

**[NOT_VERIFIED] The reservations are hardware coverage, not defects:** AMD processors, bare-metal
Linux, container environments, and a guest with the hypervisor-present bit clear were never
available. No claim is made about them.

---

## 2. Final release binaries

| Platform | Path | Size | SHA-256 |
|---|---|---|---|
| Windows x86-64 | `dist/p6d/windows-x86_64/tinycpu.exe` | **41 472 B** | `8BAD48B56745F793F4E8838A5FE59855FC099589691A3C17B51E1F4E68CEEED1` |
| Linux x86-64 | `dist/p6d/linux-x86_64/tinycpu` | **95 816 B** | `9BAAC2B9EC4317D068305D8E71642349B8CA4772C7270AEFD81095FC773EA04D` |

**[FACT]** Both were built from the same source tree, 21 modules (Windows) and 20 modules (Linux),
with zero assembly failures and zero link warnings that affect correctness.

---

## 3. Test totals — 301 checks, 0 failures

| # | Suite | Checks | PASS | FAIL | Result |
|---|---|---|---|---|---|
| W1 | P5.2 regression (Windows) | 51 | **51** | 0 | PASS |
| W2 | P6-A env + rule integrity (Windows) | 20 | **20** | 0 | PASS |
| W3 | P6-B topology/cache/hypervisor (Windows) | 42 | **42** | 0 | PASS |
| W4 | P6-B injection (Windows) | 22 | **22** | 0 | PASS |
| W5 | P6-C completion (Windows) | 63 | **63** | 0 | PASS |
| W6 | TUI real console (Windows) | 34 | **34** | 0 | PASS |
| W7 | AVX fault injection (Windows) | 8 | **8** | 0 | PROVEN |
| L1 | P5.2 regression (Linux) | 52 | **52** | 0 | PASS |
| L2 | AVX fault injection (Linux) | 9 | **9** | 0 | PROVEN |
| | **TOTAL** | **301** | **301** | **0** | |

### 3.1 Evidence-kind breakdown (never mixed)

| Kind | Count | Meaning |
|---|---|---|
| **RUN** | ≈ 235 | executed the shipped binary on real hardware |
| **INJECT** | **30** | 22 P6-B collector injections + 8 Windows / 9 Linux AVX injections (30 on Windows accounting, 31 cross-platform) |
| **STATIC** | ≈ 36 | source/artefact inspection |
| **NOT_VERIFIED** | 1 | deliberately recorded as unverifiable (see §7) |

**[FACT]** The exact per-suite split is in `reports/P6-D/P6-D-WINDOWS-RESULTS.md` and
`P6-D-LINUX-RESULTS.md`, taken verbatim from the logs.

---

## 4. What the product now does

**[FACT]** The staged product goal — **Cross-Platform x86-64 CPU Diagnostic & Intelligence Console** —
is met:

| Capability | Status |
|---|---|
| Dual-platform static / no-CRT runtime | **FACT** KERNEL32-only PE32+; static ELF64 |
| CPU identity and environment detection | **FACT** vendor/brand/FMS, OS, kernel, virtualization |
| Three-layer CPU capability judgement | **FACT** 14 capabilities, four rules |
| OS-state semantics with evidence | **FACT** L2 reason codes, raw CPUID words |
| CPU topology enumeration | **FACT** 0x1F → 0x0B fallback, bounded subleaf walks |
| Cache hierarchy and capacity | **FACT** 4 levels with SDM-formula sizes |
| Hypervisor detection | **FACT** gated namespace, vendor 4CC, not interpreted |
| CLI + TUI | **FACT** 32-line classic CLI (byte-identical to P5.2), 6-page TUI |
| TXT / CSV export | **FACT** exclusive create, 4 result codes |
| Deep diagnostic report | **FACT** 10 sections incl. rule integrity and limits |

---

## 5. P6-C and P6-D modified files

### 5.1 New (P6-C)

| File | Purpose |
|---|---|
| `src/report6.asm` | deep report composition |
| `src/export6.asm` | TXT/CSV builders and writers |
| `tests/p6c_completion.ps1` | P6-C acceptance suite (63 checks) |

### 5.2 Modified (P6-C)

| File | Change |
|---|---|
| `src/report5.asm` | export `r5_title` |
| `src/main.asm` | `--report` → deep report; export switches |
| `src/linux_main.asm` | same + `argv[2]` path capture |
| `src/win_args.asm` | export switch parsing |
| `src/capability.inc` | `ARGMODE_EXPORT_*`, `ARG_PATH_MAX`, `g_arg_export_path` |
| `src/win_output.asm`, `src/linux_output.asm` | capture sink |
| `src/tui.inc` | `TUI_PAGE_TOPOLOGY`, count 5→6, `TUI_KEY_6` |
| `src/tui.asm` | render dispatch, tab table, digit range 1–6 |
| `src/tui_pages.asm` | `tc_tui_page_topology` + strings |
| `src/win_term.asm`, `src/linux_term.asm` | digit range; `terr_export` rewritten |
| `src/capability.asm`, `src/report.asm`, `src/features.asm` | stack-local relocations (defect D1) |
| `tests/win_tui_verify.ps1` | Topology page added, Export → key 6 |
| `tests/avx_safety_gate*.{ps1,sh}`, `tests/p6a_env_rule.ps1`, `tests/p6b_inject.ps1` | module lists |

### 5.3 Modified (P6-D)

**[FACT] P6-D added no product source changes.** It built, tested and audited; the only P6-D edits were
to test tooling (module lists and shell line endings) required to make the suites build the new module
set.

---

## 6. Quality-gate evidence

**[FACT] AVX gate intact:** `src/features.asm` was edited only to move one 2-byte stash from `[rbp-8]`
to `[rbp-64]`; the `TC_XCR0_EXEC` guard, the `XCR0_AVX_MASK` test, the `shr ecx,27` OSXSAVE check and
`CAPF_AVX_STATE_GATE` are untouched. Fault injection proves it: **8/8 (Windows), 9/9 (Linux)**.

**[FACT] Four-rule model intact:** P5.2 regression passes on both platforms (51 + 52 checks), including
the D2/D2b/D2c/D2d/D2e rule-matrix checks and L1–L6.

**[FACT] Bounds:** the 22 injection checks feed malformed CPUID (missing leaves, unknown types,
duplicate levels, impossible bounds, 2^54 geometries) through the real collector; none reads out of
bounds and all terminate.

**[FACT] No silent overwrite:** both platforms use exclusive create; refusal is tested 4 times
(E4/E5/F7/F8) with SHA-256 comparison before and after.

**[FACT] Console restore:** all Z-series TUI checks pass, including after the export action.

**[FACT] History:** 16/16 protected P1–P6-B artefacts byte-identical. Two harness-generated files and
one deliberate source change are disclosed in `P6-D-HISTORICAL-INTEGRITY.md`.

---

## 7. Known limitations and NOT_VERIFIED

**(Full list in `reports/P6-D/P6-D-KNOWN-LIMITATIONS.md`.)**

| # | Item | Marker |
|---|---|---|
| N1 | AMD processors — no AMD hardware; the AMD cache path (`0x8000001D`) and topology (`0x8000001E`) are **not implemented** | **NOT_VERIFIED** / **not implemented** |
| N2 | Bare-metal Linux — only WSL2 available | **NOT_VERIFIED** |
| N3 | Guest with `CPUID.1:ECX[31] = 0` — only the injected double exercised it | **NOT_VERIFIED** |
| N4 | Multi-socket systems | **NOT_VERIFIED** |
| N5 | Hybrid P/E core classification — leaf `0x1A` is not decoded | **not implemented** |
| N6 | Container-visible topology | **NOT_VERIFIED** |
| N7 | Non-WSL2 Linux distributions | **NOT_VERIFIED** |
| N8 | Hypervisor leaves beyond `0x40000000` — whitelist deliberately empty | by design |
| N9 | Filesystems rejecting `O_EXCL`; concurrent export races | **NOT_VERIFIED** |

**[FACT] The product explicitly does not claim** completion of AMD, bare-metal Linux, multi-socket
server, hybrid-architecture or virtualization-product compatibility validation.

---

## 8. Compliance

**[FACT]** No Codex. No Git/GitHub/Release (`.git` absent). No LICENSE/NOTICE created. No software
installed. No Windows/WSL/BIOS configuration changed. No other project touched.
**P6.1 ISA Compatibility Analysis: not started. Benchmark: not started.** No unplanned CPUID capability
range added. No P1–P6-B report, log, binary or test evidence overwritten.

---

## 9. Declaration

**[FACT]** **P6-C and P6-D are complete.** All deliverables were produced, both platforms build, 301
checks pass with zero failures, dependencies are unchanged, and historical evidence is preserved.

**Verdict: PASS_WITH_RESERVATIONS** — the reservations are hardware coverage gaps (§7), not defects.

**[FACT] This authorization did not include P6.1, Benchmark, Git, GitHub, Release, LICENSE, NOTICE,
system configuration changes or other projects, and none were performed.**
