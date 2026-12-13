# TinyCPU P6-B — Historical Coverage Audit (TUI 33 vs 34)

**Question posed by the brief:** P6-A reported 33 TUI checks while the P5.2 baseline was believed to be 34. Which check was deleted, merged or replaced? Is any behaviour now untested?

Markers: **FACT** · **INFERENCE** · **NOT_VERIFIED**.

---

## 1. Conclusion (read this first)

**[FACT] No check was ever deleted, merged or replaced. No coverage gap exists.**

**[FACT] "34" was never a real measurement.** Every stored TUI log in the repository — P4.1, P5, P5.2 and P6-A — records **exactly 33 checks**, with **identical check IDs**. The figure "34" appears only in *prose* written by the assistant across phases, and it was wrong from its first appearance.

**[INFERENCE]** The error originated when reporting P4.1 and was copied forward into P5, P5.2, P6.0 and P6-A summaries without ever being re-derived from the harness. This audit corrects the record.

---

## 2. Evidence

### 2.1 Every stored TUI log records 33 checks

| Log | Recorded summary line | Checks parsed |
|---|---|---|
| `reports/P4.1/WIN-TUI-VERIFY.txt` | `PASS: 33   FAIL: 0` | **33** |
| `reports/P5/TUI-WINDOWS.txt` | `PASS: 33   FAIL: 0` | **33** |
| `reports/P5.2/TUI-WINDOWS.txt` | `PASS: 33   FAIL: 0` | **33** |
| `reports/P6-A/TUI-WINDOWS.txt` | `PASS: 33   FAIL: 0` | **33** |
| `reports/P6-B/logs/TUI-WINDOWS.txt` | `PASS: 33   FAIL: 0` | **33** |

**[FACT]** The harness computes that line itself (`PASS: {n} FAIL: {m}` from its own `$results` collection), so it is a measurement, not a hand-written figure.

### 2.2 The check-ID sets are identical across four phases

**[FACT]** P4.1 IDs (33):

```
C0 P1 P2 P3 P4 P5 P6 P7 P8 K1 K2 K3 K4 K5 K6 K7 K8 K9 K10 K11 K12 K13 K14
R1 R2 Z1 Z2 Z3 Z4 Z5 E1 E2 E3
```

**[FACT]** P6-A IDs (33): **byte-for-byte the same sequence.**

**[FACT]** A set difference between the two lists is empty — nothing removed, nothing added.

### 2.3 The harness source also shows 33, not 34

**[FACT]** `tests/win_tui_verify.ps1` contains **17** literal `Ck` call sites:

```
C0 P1 P2 P3 K12 K13 K14 R1 R2 Z1 Z2 Z3 Z4 Z5 E1 E2 E3
```

**[FACT]** The remaining 16 checks are produced by two `foreach` loops:
- `foreach ($pt in $pageTests)` → the `P4…P8` page checks
- `foreach ($k in $kb)` → the `K1…K11` key checks

**[FACT]** 17 + 8 + 8 = **33**. There is no arithmetic under which this harness yields 34.

---

## 3. Where "34" came from

**[FACT]** Searching every report for the claim locates it in prose only:

| File | Line | Text |
|---|---|---|
| `reports/P4.1/P4.1-FINAL-REPORT.md` | 23, 114 | "34/34 checks PASS" |
| `reports/P5/P5-FINAL-REPORT.md` | 164, 354 | "34/34 PASS" |
| `reports/P5.2/P5.2-IMPLEMENTATION-REPORT.md` | 181 | "34/34 PASS" |
| `reports/P5.2/P5.2-TEST-RESULTS.md` | 15 | table row "34 / 34 / 0" |
| `reports/P6.0/P6-GAP-ANALYSIS.md` | 54, 84 | "34/34", "34 TUI" |
| `reports/P6.0/P6-MVP-SPEC.md` | 130, 151 | "34/34", "34 checks" |
| `reports/P6.0/P6-PRODUCT-STRATEGY.md` | 154 | "34 TUI checks" |

**[FACT]** In every one of those files the accompanying machine log says 33.

**[INFERENCE]** This is a reporting-integrity defect, not a test-coverage defect: the tests were always complete; the summaries miscounted them. It went unnoticed because the same number was copied forward rather than recomputed.

---

## 4. Is any behaviour now untested?

**[FACT] No.** The coverage below is the complete list of TUI behaviours and each has a live check:

| Behaviour | Check IDs |
|---|---|
| Harness start / TUI initialisation | `C0`, `P1` |
| Idle stability and idle CPU | `P2`, `P3` |
| All five pages render | `P4`–`P8` |
| Keyboard: arrows up/down/left/right | `K1`–`K4` |
| Keyboard: Tab / Shift+Tab | `K5`, `K6` |
| Keyboard: number jumps 1–5 | `K7` |
| Keyboard: Enter, R (redetect), F1, Esc | `K8`–`K11` |
| Resize: enlarge / shrink | `K12`, `K13` |
| Under-size terminal hint | `K14` |
| Rapid resize robustness | `R1`, `R2` |
| Console mode save/restore | `Z1`–`Z5` |
| Export: write, no-overwrite, refusal | `E1`–`E3` |

**[FACT]** Total distinct behaviours covered: 33 checks mapping onto 15 behaviour groups. Nothing listed in the P4.1-era reports about TUI behaviour is absent today.

---

## 5. Action taken

**[FACT]** **No test was modified.** The brief forbids editing existing tests merely to adjust a count, and there is nothing to adjust: the harness is correct at 33.

**[FACT]** This report is the correction of record. Future phases must derive the TUI figure from the harness summary line, never from prose.

---

## 6. Residual note

**[FACT] One real coverage observation, unrelated to the count:** the TUI has no Topology page. P6-B collects topology and exposes it via `--topology`, but per the brief the TUI Topology page belongs to a later phase. This is a **scope decision, not a coverage regression** — no TUI check was lost.

**[INFERENCE]** When the Topology page is added, the `pageTests` table should grow from 5 to 6 entries, which would raise the TUI count from 33 to 34 — the same number that was wrongly reported all along, now for a real reason.
