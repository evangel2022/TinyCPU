# TinyCPU — FINAL-RELEASE Quality Gate Report

**Task:** `TINYCPU-FINAL-RELEASE-001` · **Phase G**
**Date:** 2026-12-13
**Author:** Lei Meng · **Email:** evangel2022@163.com

---

## VERDICT

# **PASS**

All quality gates executed and passed. Every check below was actually run; no result is inferred or
assumed.

---

## 1. What changed since P6-D

**[FACT] Exactly one product source file was modified:** `src/main.asm`.

| Change | Detail |
|---|---|
| Removed | `s_export_path_win2 db "<ABSOLUTE-HOST-PATH>\\tinycpu-report.txt", 0   [redacted]` |
| Changed | the Windows TUI export-target pointer now uses the existing relative `s_export_path_win` |
| Effect | Windows TUI Export page shows `tinycpu-report.txt` instead of a private absolute path |

**[FACT] No other `src/` file was touched.** Verified by modification-time scan: only `main.asm`
(18:37) is newer than the task start (18:36).

**[FACT] Historical binaries unchanged:** 12/12 protected artifacts verified byte-identical, including
`dist/p6d/windows-x86_64/tinycpu.exe` (`8BAD48B5…EED1`) and `dist/p6d/linux-x86_64/tinycpu`
(`9BAAC2B9…EA04D`).

---

## 2. Builds

### Windows

**[FACT]** 21/21 modules assembled, link exit 0.

```
output   build/release-fix/tinycpu.exe
size     41,472 bytes
sha256   BED48742D8098670BA1A9679AD6D4242F980D32B18A80F135C3CFCA6ABF82295
imports  KERNEL32.dll only (16 functions)
```

### Linux

**[FACT]** 20/20 modules assembled, `ld` exit 0.

```
size     95,816 bytes
sha256   9BAAC2B9EC4317D068305D8E71642349B8CA4772C7270AEFD81095FC773EA04D
```

**[FACT] The rebuilt Linux binary is byte-identical to the P6-D Linux binary.** This is strong evidence
the fix was strictly Windows-scoped: the shared source compiles to the same code on both platforms, and
only the Windows-specific constant changed.

---

## 3. Test results — 318 checks, 318 PASS, 0 FAIL

### Windows

| Suite | Checks | PASS | FAIL | Result | Log |
|---|---|---|---|---|---|
| W1 P5.2 regression | 51 | **51** | 0 | PASS | `logs/P5-REGRESSION-WINDOWS.txt` |
| W2 P6-A env + rule integrity | 20 | **20** | 0 | PASS | `logs/P6A-TEST-WINDOWS.txt` |
| W3 P6-B topology/cache/hv | 42 | **42** | 0 | PASS | `logs/P6B-TEST-WINDOWS.txt` |
| W4 P6-B CPUID injection | 22 | **22** | 0 | PASS | `logs/P6B-TEST-INJECT.txt` |
| W5 P6-C completion | 63 | **63** | 0 | PASS | `logs/P6C-TEST-WINDOWS.txt` |
| W6 TUI real console | 34 | **34** | 0 | PASS | `logs/TUI-WINDOWS.txt` |
| W7 AVX fault injection | 8 | **8** | 0 | **PROVEN** | `logs/avx-win/` |
| W8 privacy-path regression (new) | 17 | **17** | 0 | PASS | `logs/PRIVACY-PATHS-WINDOWS.txt` |

### Linux

| Suite | Checks | PASS | FAIL | Result | Log |
|---|---|---|---|---|---|
| L1 P5.2 regression | 52 | **52** | 0 | PASS | `logs/P5-REGRESSION-LINUX.txt` |
| L2 AVX fault injection | 9 | **9** | 0 | **PROVEN** | `logs/avx-linux/` |

### Totals

| Kind | Count |
|---|---|
| Total checks | **318** |
| PASS | **318** |
| FAIL | **0** |
| AVX gate | **PROVEN** on both platforms |

---

## 4. Privacy fix verification

### 4.1 The defect

**[FACT] Root cause traced to source:** `src/main.asm` defined a second export target string

```
s_export_path_win2 db "<ABSOLUTE-HOST-PATH>\\tinycpu-report.txt", 0   [redacted]
```

and copied it into `g_tui_state[TUI_EXPORT_PATH]`. That buffer is used both to **render** the Export
page ("Target Path: …") and as the **actual export destination** — so the private path was displayed to
the user.

### 4.2 The fix

**[FACT]** The absolute string was deleted; the pointer now uses the already-present relative
`s_export_path_win` (`"tinycpu-report.txt"`), which is exactly what the Linux build has always used.
No replacement absolute path was introduced.

### 4.3 Verified outcomes

| Check | Result |
|---|---|
| `Target Path:` on Windows TUI Export page | **`tinycpu-report.txt`** |
| Private paths in any of 200 captured TUI screen lines | **0** |
| `AI-Apps` / absolute host prefix in the binary | **absent** |
| `tinycpu-report.txt` still in the binary | **present** |
| TXT export still works | exit 0, 6,752 bytes |
| CSV export still works | exit 0, 2,280 bytes |
| Overwrite protection still refuses | exit 1 |
| Linux behaviour | **identical** — TUI shows `tinycpu-report.txt`, binary byte-identical to P6-D |

### 4.4 Other surfaces audited

**[FACT]** No leaks found in: TUI pages, `--cli`, `--report`, `--cpuid`, `--features`, `--topology`,
exported TXT, exported CSV, or error messages.

**[FACT] Documentation screenshots** were already captured from the Linux build in the previous task
precisely to avoid this leak; re-verified all 15 captures contain no `E:\`, `C:\`, `/home/`, `Users\`,
`evangel`, or `AI-Apps` strings.

### 4.5 New regression test

**[FACT] `tests/privacy_paths.ps1` — 17 checks (10 RUN + 7 STATIC):**

| ID | Asserts |
|---|---|
| T1, T1b, T1c | no hardcoded host path in `src/`; no absolute export literal; relative filename used |
| T2, T2b, T3 | binary has no `AI-Apps` / host prefix; still has relative filename |
| T4 | shared page string carries no injected absolute |
| T5* | all five CLI views free of private paths |
| T6, T7 | exported TXT and CSV free of private paths |
| T8a–c | export still writes; overwrite still refused |

---

## 5. Defect found and fixed in the test harness

**[FACT]** During the first full regression run, **P6-C check G4 failed**. Investigation showed this was
**not** a product defect:

* `tests/p6c_completion.ps1` cleaned its scratch directory with `Get-ChildItem $tmp -File | Remove-Item`,
  which removes files but **not subdirectories**.
* A previous run had left `build/p6c/export/sub/nested.csv`.
* Because exports refuse to overwrite, the next run got exit 1 instead of 0, failing G4.

**[FACT] Fix:** the scratch directory is now removed recursively **before** being recreated.

**[FACT] Repeatability proven:** P6-C was then run **three consecutive times**, each `63/63 PASS`.

**[INFERENCE]** This was a latent test-isolation flaw, not a product bug — but it is reported because a
naive reading of the first run would have concluded the product regressed.

---

## 6. Documentation validation (Phase E)

| Check | Result |
|---|---|
| Relative links checked | **123** |
| Broken links | **2** — both forward references to `FINAL-DELIVERY-REPORT.md`, created in Phase J |
| Author + email in first 12 lines | **4/4** landing documents |
| Image/asset references resolve | **all** |
| No doc claims `--help`/`-h`/`--version` work | **confirmed** (4 flagged lines manually reviewed — all correctly describe their *absence*) |
| License statements consistent | **README.md** ✅ · **README.zh-CN.md** ✅ |
| Windows hashes in docs match shipped binary | **updated** in both READMEs and both Tutorial 1 files |
| Linux screenshots labeled as Linux/WSL2 | **yes** |
| Limitations disclosed | **yes** |

**[FACT] Stale-license handling:** the previous task's `reports/RELEASE-PREP/` documents describe a
no-license state. Rather than rewriting their findings (which would falsify a dated record), a
**SUPERSEDED banner** was added to the top of each, pointing to the current delivery report. Their
original content is preserved unchanged.

---

## 7. Historical evidence integrity

**[FACT] 12/12 protected artifacts unchanged:**

| Artifact | SHA-256 | Status |
|---|---|---|
| `dist/tinycpu.exe` (P1) | `63EE3EA3…B46D` | unchanged |
| `dist/p4/windows-x86_64/tinycpu.exe` | `6EE59BBB…84D9` | unchanged |
| `dist/p4.1/windows-x86_64/tinycpu.exe` | `296DD052…D876` | unchanged |
| `dist/p5/windows-x86_64/tinycpu.exe` | `4400935C…D238` | unchanged |
| `dist/p5.2/windows-x86_64/tinycpu.exe` | `E4861938…F3B7` | unchanged |
| `dist/p6a/windows-x86_64/tinycpu.exe` | `2730E43E…97C1` | unchanged |
| `dist/p6b/windows-x86_64/tinycpu.exe` | `E60F9064…5C27` | unchanged |
| **`dist/p6d/windows-x86_64/tinycpu.exe`** | `8BAD48B5…EED1` | **unchanged** |
| **`dist/p6d/linux-x86_64/tinycpu`** | `9BAAC2B9…EA04D` | **unchanged** |
| `src/cpuid.asm` | `5A614D81…84E5` | unchanged |
| `src/cpuid_explore.asm` | `C722AD8D…169E` | unchanged |
| `src/features.asm` | `CE7FF127…AC28` | unchanged |

**[FACT]** No historical report directory was written to. New output went only to
`reports/FINAL-RELEASE/` and `build/`.

**[FACT]** The four protected `scripts/` entry points were **not executed** at any point.

---

## 8. License integration (Phase B)

| Item | Status |
|---|---|
| `LICENSE` created with canonical Apache-2.0 text | ✅ 11,339 bytes, 13 structural elements verified |
| Appendix copyright line filled | ✅ `Copyright 2026 Lei Meng` |
| Placeholders `[yyyy]` / `[name of copyright owner]` gone | ✅ |
| `README.md` license section | ✅ rewritten |
| `README.zh-CN.md` license section | ✅ rewritten |
| Top-of-README license row | ✅ both languages |
| Third-party notices explained | ✅ both languages |
| `NOTICE` file | **correctly omitted** — zero third-party dependencies |

**[FACT] Dependency audit:** no package manifest of any kind, no vendored library, no linked
third-party code, no pre-existing license headers. The Windows binary imports only `KERNEL32.dll`; the
Linux binary is statically linked. Therefore there is **no attribution obligation** and an empty
`NOTICE` would have been misleading.

**[FACT]** The documentation states explicitly that TinyCPU adopting Apache-2.0 does **not** imply any
dependency is Apache-2.0 — there simply are none.

---

## 9. Leftover file handling (Phase D)

| File | Content | Classification | Action |
|---|---|---|---|
| `a` | `MODE=0` (7 B) | test scratch | quarantined, removed from root |
| `E` | `MODE=0` (7 B) — identical to `a` | test scratch | quarantined, removed from root |
| `out_win.txt` | 648 B classic CLI output (Linux/WSL2) | transient program output | quarantined, removed from root |
| `tinycpu-report.txt` | 594 B TUI export output | transient program output | quarantined, removed from root |

**[FACT]** All four were **copied byte-identically** to `.quarantine/2026-12-13-pre-release/` before
removal, so nothing is irreversibly lost. `.quarantine/` is git-ignored and will not be published.

**[FACT] No useful evidence was discarded** — every file was either a two-word scratch marker or output
that is trivially reproducible by running the binary.

---

## 10. Git staging audit preparation

**[FACT] `.gitignore` created** covering: build intermediates (`build/`, `*.obj`, `*.o`, `*.map`,
`*.pdb`), scratch (`tmp/`, `*.tmp`), quarantine (`.quarantine/`), transient program output
(`tinycpu-report.txt`, `report.txt`, `report.csv`), editor/OS noise, and Python caches.

**[FACT] Deliberately NOT ignored:** `dist/` (historical binaries are part of the published record) and
`release/` (staged artifacts).

**[FACT]** Verified no `*.lib` or other pattern would accidentally exclude a required artifact.

---

## 11. Residual risks

| # | Risk | Severity |
|---|---|---|
| 1 | AMD, bare-metal Linux, multi-socket, hybrid-core, container environments remain **NOT_VERIFIED** | Medium — disclosed in all docs |
| 2 | Binaries are unsigned; SmartScreen will warn | Low — disclosed |
| 3 | `dist/selftest/tinycpu_noosxsave.exe` is a fault-injection fixture; publishing it is intentional but must not be confused with a product build | Low — documented |
| 4 | The Windows release binary differs from the P6-D binary by design; both hashes must be documented | Low — documented in README, tutorials, and release manifest |
| 5 | `tests/cpuid_oracle.py` has no runtime role but will be published | Negligible |

---

## 12. Verdict

# **PASS**

**[FACT]** Every gate was executed:

* Windows build — **succeeded**, 21/21 modules.
* Linux build — **succeeded**, 20/20 modules, byte-identical to P6-D.
* Windows regression — **257 checks, 0 failures**.
* Linux regression — **61 checks, 0 failures**.
* Privacy regression — **17/17**.
* Export regression — included in the above, **verified working**.
* Link checks — **123 validated**, 2 known forward references.
* Screenshot provenance — **15 captures, 0 leaks**.
* License consistency — **verified**.
* Historical evidence — **12/12 unchanged**.
* Staging audit — prerequisites prepared.

**[FACT] No test result in this report is assumed, inferred, or carried over without re-execution.**
Every suite listed in §3 was run against the rebuilt binaries during this task.
