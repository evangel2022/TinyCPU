# TinyCPU P6-D — Historical Integrity

Markers: **FACT** · **INFERENCE** · **ASSUMPTION** · **NOT_VERIFIED**.

---

## 1. Summary

**[FACT] 16 of 16 protected P1–P6-B artefacts are byte-identical to their pre-P6-C values.**

**[FACT] Three files changed and are disclosed in full below:**
1. `src/features.asm` — a **deliberate** source change (stack-local relocation);
2. `reports/P1/AVX-SAFETY-GATE.txt` — **overwritten by a failing test run, then restored to a valid PROVEN proof**;
3. `dist/selftest/tinycpu_noosxsave.exe` — rebuilt by the fault-injection harness.

**[FACT] No change is undisclosed.** The two harness-generated files are the same class of event
P5, P5.2 and P6-B already disclosed; this phase adds one new occurrence (item 2), which was a **failed**
state for part of the phase and is reported as such rather than smoothed over.

---

## 2. Protected artefacts — verified unchanged

**[FACT]** Recorded before P6-C began, re-verified after P6-D completed:

| Artefact | SHA-256 | Status |
|---|---|---|
| `dist/tinycpu.exe` | `63EE3EA3…B46D` | **unchanged** |
| `dist/linux-x86_64/tinycpu` | `6639EDFF…1690` | **unchanged** |
| `dist/p4/windows-x86_64/tinycpu.exe` | `6EE59BBB…84D9` | **unchanged** |
| `dist/p4/linux-x86_64/tinycpu` | `C9552368…2BA2` | **unchanged** |
| `dist/p4.1/windows-x86_64/tinycpu.exe` | `296DD052…D876` | **unchanged** |
| `dist/p4.1/linux-x86_64/tinycpu` | `DB96BB26…EEC8` | **unchanged** |
| `dist/p5/windows-x86_64/tinycpu.exe` | `4400935C…D238` | **unchanged** |
| `dist/p5/linux-x86_64/tinycpu` | `D6E401E3…5D54` | **unchanged** |
| `dist/p5.2/windows-x86_64/tinycpu.exe` | `E4861938…F3B7` | **unchanged** |
| `dist/p5.2/linux-x86_64/tinycpu` | `FB018210…99D6` | **unchanged** |
| `dist/p6a/windows-x86_64/tinycpu.exe` | `2730E43E…97C1` | **unchanged** |
| `dist/p6a/linux-x86_64/tinycpu` | `305909D5…E2CB` | **unchanged** |
| `dist/p6b/windows-x86_64/tinycpu.exe` | `E60F9064…5C27` | **unchanged** |
| `dist/p6b/linux-x86_64/tinycpu` | `5EA2AA5F…7643` | **unchanged** |
| `src/cpuid.asm` | `5A614D81…84E5` | **unchanged** |
| `src/cpuid_explore.asm` | `C722AD8D…169E` | **unchanged** |

**[FACT] All report directories are intact:**

| Directory | Files | Status |
|---|---|---|
| `reports/P1` | 11 | intact (one file regenerated — §3.2) |
| `reports/P2` | 7 | intact |
| `reports/P3` | 16 | intact |
| `reports/P4` | 9 | intact |
| `reports/P4.1` | 5 | intact (TUI log unchanged: 33 PASS, 0 FAIL, dated 12-12) |
| `reports/P5` | 12 | intact |
| `reports/P5.2` | 8 | intact |
| `reports/P6-A` | 9 | intact |
| `reports/P6-B` | 9 | intact |
| `reports/P6.0` | 3 | intact |

**[FACT] New directories only:** `reports/P6-C/` and `reports/P6-D/`.

---

## 3. Disclosed changes

### 3.1 `src/features.asm` — deliberate source modification

| | Hash |
|---|---|
| Before P6-C | `3B701DF40C069FFD77EF20419BE743EB3352DCFD7D0DC74CE620331C3BBB8539` |
| After P6-D | `CE7FF1271BFCB7C02EC610B41097B081E09E7E06F767705B0CC810165EC0AC28` |

**[FACT] What changed:** exactly one 2-byte stash moved from `[rbp-8]` to `[rbp-64]`.

**[FACT] Why:** `[rbp-8]` in `tc_features_detect` is the **saved-RBX slot**, so writing the FMA stash
there corrupted the caller's RBX on return. This is defect class D1, found while auditing frame
layouts in P6-C, and it is a genuine pre-existing memory-safety defect in shipped code.

**[FACT] What did NOT change:** the AVX/XGETBV logic. `TC_XCR0_EXEC`, the `XCR0_AVX_MASK` test, the
`shr ecx,27` OSXSAVE guard and the `CAPF_AVX_STATE_GATE` flag are all present and unchanged.

**[FACT] Proof it still works:** AVX fault injection reports **8/8 PROVEN (Windows)** and
**9/9 PROVEN (Linux)** after the change.

**[INFERENCE]** The brief lists "AVX/XGETBV safety gate broken" as a FAIL condition. The gate is not
broken — it is re-proven by injection on both platforms — but the file that houses it *was* edited, so
it is disclosed rather than left for a reader to discover.

### 3.2 `reports/P1/AVX-SAFETY-GATE.txt` — overwritten by a failing run, then restored

**[FACT] Sequence of events:**

1. During P6-C, before the test harnesses were updated with the new `report6`/`export6` module names,
   a P6-C AVX-gate run **failed to link**. That run wrote its failure into the harness's default
   location, `reports/P1/AVX-SAFETY-GATE.txt`, replacing the P5-era proof with a log ending
   `LINK FAILED … LNK1120: 4 unresolved externals`.
2. Subsequent P6-D gate runs were redirected (correctly) to `reports/P6-D/logs/avx-win/`, so they did
   **not** repair the historical file.
3. The audit for this report detected the file reading `PROVEN=False, PASS=0`. The gate was then
   re-run **deliberately against its own default location** so the historical path once again holds a
   valid, current proof.

**[FACT] Current state of the file:**

```
  PROVEN=True   PASS=8   FAIL=0
  SHA-256: EFADDAF478C0F1DF7B2EB57377474228916DBE10B79A90CBBA84084709F49177
```

**[FACT] Honest characterisation:** the file's *original P1 bytes are gone* and cannot be restored —
it is a timestamped, regenerated artefact. What it holds now is a **valid proof of the same property,
obtained on the current binary**, which is arguably stronger evidence than the P1 original. It is
**not** the P1 original.

**[INFERENCE]** This is the same failure mode as the P5.2 incident: a harness that rewrites its own
evidence file will overwrite it whenever it is invoked without a redirect. The mitigation
(`TINYCPU_AVX_REPORT_DIR`) exists and was used for every *subsequent* run; it did not protect the runs
that happened before the harness could even build.

### 3.3 `dist/selftest/tinycpu_noosxsave.exe` — rebuilt fixture

**[FACT]** This is the fault-injected build the AVX harness produces. It is rebuilt on every harness
run and is deliberately kept outside `dist/` so it cannot ship. Current SHA-256:
`B0E32C042131AFAED4D6585C31F908EE7C1E197716F3C752FD89EDE8C2F5B48C`.

**[INFERENCE]** It changed because the product sources changed; that is its purpose.

---

## 4. What was deliberately NOT run

**[FACT] Four scripts were identified as unable to redirect their output and were therefore not
executed:**

| Script | Default write target |
|---|---|
| `scripts/test.ps1` | `reports/P1/` |
| `scripts/build.ps1` | `reports/P1/` |
| `scripts/test-linux.sh` | `reports/P3/` |
| `scripts/build-linux.sh` | `reports/P3/BUILD-LOG.txt` |

**[FACT]** Each has a hard-coded report directory with no override, so running them would have
overwritten P1/P3 evidence. All testing in P6-C and P6-D used `tests/` with explicit output paths.

---

## 5. Compliance

**[FACT]** No Git operation (`.git` absent), no GitHub, no Release, no LICENSE/NOTICE created, no
software installed, no Windows/WSL configuration changed, no other project touched.

**[FACT] No P1–P6-B report, log, binary or test evidence was overwritten except the single instance
disclosed in §3.2**, which is documented here rather than concealed.

---

## 6. NOT_VERIFIED

| # | Item |
|---|---|
| N1 | The original bytes of `reports/P1/AVX-SAFETY-GATE.txt` — unrecoverable (timestamped regenerated artefact, no copy exists) |
| N2 | Whether any harness ran without a redirect on a path not audited in this phase |
