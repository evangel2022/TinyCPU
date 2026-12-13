# TinyCPU — FINAL DELIVERY REPORT

**Task:** `TINYCPU-FINAL-RELEASE-001`
**Project:** TinyCPU
**Author:** Lei Meng · **Email:** evangel2022@163.com
**License:** Apache License 2.0
**Date:** 2026-12-13
**Execution engine:** DeepSeek Harness only

---

## 1. FINAL VERDICT

# **PASS**

**[FACT]** All ten phases (A–J) were executed continuously and completed. The repository is published,
the license is integrated, the privacy defect is fixed and regression-tested, and the remote is verified.

| Phase | Outcome |
|---|---|
| A — Baseline audit | **complete** |
| B — Apache-2.0 licensing | **complete** |
| C — Windows TUI path privacy repair | **complete**, defect fixed and regression-tested |
| D — Leftover file handling | **complete**, quarantined not deleted |
| E — Documentation verification | **complete** |
| F — Release artifact integrity | **complete** |
| G — Final quality gate | **PASS** — 318 checks, 0 failures |
| H — Git initialization + remote | **complete** |
| I — Commit and push | **complete** |
| J — Post-push verification | **complete**, remote matches local |

**[FACT] No blocker was encountered.** The remote was empty before the first push; no force-push, no
history rewrite, and no destructive reconciliation was needed.

---

## 2. Files created, modified, excluded, or preserved

### 2.1 Created

| File | Purpose |
|---|---|
| `LICENSE` | canonical Apache License 2.0, 11,339 bytes |
| `.gitignore` | build/scratch/quarantine/transient-output exclusions |
| `tests/privacy_paths.ps1` | **new** privacy regression suite (17 checks) |
| `release/v0.1.0-dev/RELEASE-MANIFEST.md` | release artifact manifest |
| `reports/FINAL-RELEASE/BASELINE.md` | Phase A baseline record |
| `reports/FINAL-RELEASE/FINAL-QA-REPORT.md` | Phase G quality gate |
| `reports/FINAL-RELEASE/FINAL-DELIVERY-REPORT.md` | this report |
| `reports/FINAL-RELEASE/logs/**` | 11 test logs from this task |

### 2.2 Modified

| File | Change |
|---|---|
| `src/main.asm` | **the only product source change** — removed the hardcoded absolute export path |
| `README.md` | Apache-2.0 license section; new Windows hash; report link |
| `README.zh-CN.md` | Apache-2.0 license section; new Windows hash; report link |
| `docs/tutorial/en/01-download-and-first-launch.md` | new Windows hash |
| `docs/tutorial/zh-CN/01-download-and-first-launch.md` | new Windows hash |
| `docs/assets/tutorial/capture_tui.py` | removed private path from docstring |
| `release/v0.1.0-dev/windows-x86_64/tinycpu.exe` | **replaced** with the privacy-fixed rebuild |
| `tests/p6c_completion.ps1` | fixed test-isolation flaw (scratch dir cleanup) |
| `reports/RELEASE-PREP/LICENSE-DECISION-MEMO.md` | SUPERSEDED banner added (content preserved) |
| `reports/RELEASE-PREP/RELEASE-PREP-REPORT.md` | SUPERSEDED banner added (content preserved) |

### 2.3 Excluded from the commit

| Path | Reason |
|---|---|
| `build/` | build intermediates and scratch working area |
| `.quarantine/` | local copy of the four leftover root files |
| `*.obj`, `*.o`, `*.map`, `*.pdb` | compiled objects and link maps |
| `tinycpu-report.txt`, `report.txt`, `report.csv` | transient program output |

### 2.4 Preserved (deliberately untouched)

| Path | Status |
|---|---|
| `dist/**` — all 17 historical binaries | **byte-identical** |
| `reports/P1` … `reports/P6-D` | **untouched** |
| `src/cpuid.asm`, `src/cpuid_explore.asm`, `src/features.asm` | **byte-identical** |
| `scripts/` — all 4 build/test entry points | **never executed** |
| `.quarantine/2026-12-13-pre-release/` | byte-identical copies of the 4 root files |

---

## 3. Windows path privacy defect and fix

### 3.1 The defect

**[FACT]** `src/main.asm` carried a **second** export-target string:

```asm
s_export_path_win2 db "E:\\AI-Apps\\TinyCPU\\tinycpu-report.txt", 0
```

It was copied into `g_tui_state[TUI_EXPORT_PATH]`, a buffer used **both** to render the Export page
(`Target Path: …`) **and** as the actual export destination.

**Consequence:** the Windows TUI displayed a developer-specific absolute directory to every user. It
would also have been published verbatim in any screenshot.

### 3.2 The fix

**[FACT] Smallest safe change:** the absolute string was **deleted**, and the pointer now uses the
already-present relative `s_export_path_win` (`"tinycpu-report.txt"`) — exactly the string the Linux
build has always used.

**No hardcoded replacement path was introduced.** Linux behavior is unchanged.

### 3.3 Verification

| Check | Result |
|---|---|
| Windows TUI Export page | `Target Path:   tinycpu-report.txt` |
| Private paths in 200 captured TUI screen lines | **0** |
| `AI-Apps` / absolute host prefix in the binary | **absent** |
| `tinycpu-report.txt` still in the binary | **present** |
| TXT export | exit 0, 6,752 bytes |
| CSV export | exit 0, 2,280 bytes |
| Overwrite protection | exit 1 (still refuses) |
| Linux export behavior | **unchanged** |
| **Rebuilt Linux binary vs P6-D Linux binary** | **byte-identical** |

**[INFERENCE]** The byte-identical Linux rebuild is the strongest available evidence that the change is
strictly Windows-scoped — the shared source emits identical code on the other platform.

### 3.4 Other surfaces audited

**[FACT]** No leaks in TUI pages, `--cli`, `--report`, `--cpuid`, `--features`, `--topology`, exported
TXT, exported CSV, or error messages.

**[FACT]** Pre-existing documentation captures were already taken from the Linux build for this exact
reason; all 15 re-verified clean.

### 3.5 Regression test added

**[FACT] `tests/privacy_paths.ps1` — 17 checks (10 RUN + 7 STATIC)**, verified PASS. It fails the build
if the hardcoded path ever returns.

---

## 4. Build and test results

### 4.1 Builds

| Platform | Modules | Result | Size | SHA-256 |
|---|---|---|---|---|
| Windows | 21/21 | link 0 | 41,472 B | `BED48742D8098670BA1A9679AD6D4242F980D32B18A80F135C3CFCA6ABF82295` |
| Linux | 20/20 | link 0 | 95,816 B | `9BAAC2B9EC4317D068305D8E71642349B8CA4772C7270AEFD81095FC773EA04D` |

### 4.2 Tests — 318 checks, 318 PASS, 0 FAIL

| Suite | Checks | PASS | FAIL | Result |
|---|---|---|---|---|
| P5.2 regression (Windows) | 51 | 51 | 0 | PASS |
| P6-A env + rule integrity (Windows) | 20 | 20 | 0 | PASS |
| P6-B topology/cache/hv (Windows) | 42 | 42 | 0 | PASS |
| P6-B CPUID injection (Windows) | 22 | 22 | 0 | PASS |
| P6-C completion (Windows) | 63 | 63 | 0 | PASS |
| TUI real console (Windows) | 34 | 34 | 0 | PASS |
| AVX fault injection (Windows) | 8 | 8 | 0 | **PROVEN** |
| **Privacy path regression (new)** | 17 | 17 | 0 | PASS |
| P5.2 regression (Linux) | 52 | 52 | 0 | PASS |
| AVX fault injection (Linux) | 9 | 9 | 0 | **PROVEN** |
| **Total** | **318** | **318** | **0** | |

**[FACT] Every suite was executed during this task against the rebuilt binaries.** Nothing is carried
over or assumed.

### 4.3 A defect found in the test harness

**[FACT]** The first full regression run failed P6-C check **G4**. Root cause was **not** a product
defect: `tests/p6c_completion.ps1` cleaned its scratch directory with `Get-ChildItem -File |
Remove-Item`, which removes files but not subdirectories. A leftover `sub/nested.csv` from an earlier
run made the next export get *refused* (exit 1) instead of written (exit 0).

**[FACT] Fixed** (recursive cleanup, ordered before re-creation) and **proven repeatable**: P6-C then
passed **three consecutive times**, 63/63 each.

---

## 5. Historical binary hashes

**[FACT] All historical binaries are unchanged.**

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

### The two Windows binaries — explicit disclosure

**[FACT] There are now two Windows binaries, and this is intentional:**

| Binary | SHA-256 | Role |
|---|---|---|
| `release/v0.1.0-dev/windows-x86_64/tinycpu.exe` | `BED48742…2295` | **ships** — includes the privacy fix |
| `dist/p6d/windows-x86_64/tinycpu.exe` | `8BAD48B5…EED1` | **preserved** — P6-D record, unchanged |

**[FACT] Reason for the rebuild:** publishing the P6-D Windows binary would have published the private
path it displays. The historical binary is preserved untouched as evidence.

**[FACT] The Linux binary required no functional rebuild** and came out byte-identical.

**[FACT] Both READMEs and both Tutorial 1 files were updated** to the new Windows hash so no reader is
given a stale value.

---

## 6. Apache-2.0 integration

| Item | Result |
|---|---|
| `LICENSE` created with canonical text | ✅ 11,339 B, 13 structural elements verified |
| Appendix copyright filled | ✅ `Copyright 2026 Lei Meng` |
| Placeholders removed | ✅ no `[yyyy]`, no `[name of copyright owner]` |
| `README.md` license section | ✅ rewritten |
| `README.zh-CN.md` license section | ✅ rewritten |
| Top-of-README license row (both) | ✅ updated |
| Third-party notices explained (both) | ✅ |

### Dependency and bundled-asset audit

**[FACT] Zero third-party dependencies** — verified before writing the license:

* No `package.json`, `requirements.txt`, `Cargo.toml`, `go.mod`, `pom.xml`, `.csproj`, `vcpkg.json`,
  `conanfile.txt`.
* No vendored `.lib`, `.dll`, `.a`, `.so`, `.jar`, `.whl`.
* No pre-existing license headers.
* Windows binary imports **only** `KERNEL32.dll` (OS-provided).
* Linux binary is **statically linked**, 0 `PT_NEEDED`, 0 undefined symbols.

### Why no `NOTICE` file

**[FACT] No `NOTICE` was created.** Apache-2.0 §4(d) requires carrying forward attribution notices from
bundled third-party components. There are none, so a `NOTICE` would have been empty — and an empty or
misleading `NOTICE` was explicitly forbidden by the task. Both READMEs state this is deliberate, and
state explicitly that **TinyCPU adopting Apache-2.0 does not imply any dependency is Apache-2.0** — there
simply are none.

### Stale-license handling

**[FACT]** The previous task's reports describe a no-license state. Rather than rewriting their dated
findings (which would falsify a historical record), a **SUPERSEDED banner** was prepended to each,
pointing to this report. Their bodies are preserved unchanged.

---

## 7. Git initialization and remote configuration

| Step | Result |
|---|---|
| `.git` existed before | **no** |
| `git init -b main` | **done** — empty repository in `E:/AI-Apps/TinyCPU/.git` |
| Remote before | **none** |
| Remote added | `origin https://github.com/evangel2022/TinyCPU.git` |
| Discrepancy handling | none needed — no remote existed, nothing was overwritten |
| Commit identity (repo-local) | `Lei Meng <evangel2022@163.com>` |

### Pre-push remote inspection

**[FACT]** Verified read-only **twice** — once at baseline and again immediately before push:

| Check | Result |
|---|---|
| `git ls-remote` | **empty** (no refs) |
| API `/branches` | `[]` |
| API `/commits` | **HTTP 409 "Git Repository is empty"** |
| Visibility | private |
| Default branch | `main` |

**Conclusion:** no remote history existed, so a normal first push was safe. **No force-push was used and
none was needed.**

### Staging audit before commit

**[FACT]** 244 files staged. Audited with:

| Check | Result |
|---|---|
| `build/` staged entries | **0** |
| `.quarantine/` staged entries | **0** |
| Stray root artifacts (`a`, `E`, `out_win.txt`, `tinycpu-report.txt`) | **0** |
| Secrets (GitHub tokens, AWS keys, private keys, passwords, bearer tokens) | **0** |
| Binary blobs match working tree size | **yes** |

**[FACT] `git add -A` was never used blindly** — a dry-run list was reviewed first, then files were
grouped and inspected before commit.

---

## 8. Commit hash and branch

| Property | Value |
|---|---|
| Branch | **`main`** |
| Initial commit | **`cb08f6972c93c4863723faf79fb9fefd1d7f5a67`** |
| Subject | `Prepare TinyCPU bilingual documentation and Apache-2.0 release` |
| Files changed | **244** |
| Insertions | **45,220** |
| Author | `Lei Meng <evangel2022@163.com>` |
| Upstream | `origin/main` (tracking set) |

---

## 9. Push result and remote verification

**[FACT] Push succeeded on the first attempt**, no force, no rejection:

```
To https://github.com/evangel2022/TinyCPU.git
 * [new branch]      main -> main
branch 'main' set up to track 'origin/main'.
exit 0
```

### Post-push verification

| Check | Result |
|---|---|
| Repository URL | `https://github.com/evangel2022/TinyCPU` ✅ |
| Branch | `main` ✅ |
| Default branch | `main` ✅ |
| **Remote commit == local commit** | ✅ `cb08f6972c93c4863723faf79fb9fefd1d7f5a67` |
| **English `README.md` is the default page** | ✅ (root `README.md`, 22,250 B) |
| Chinese `README.zh-CN.md` accessible | ✅ (21,822 B) |
| `docs/tutorial/en/` present | ✅ 7 entries |
| `docs/tutorial/zh-CN/` present | ✅ 7 entries |
| `docs/assets/tutorial/` present | ✅ 15 entries |
| `LICENSE` visible | ✅ 11,339 B |
| **GitHub detects the license as Apache-2.0** | ✅ `spdx_id: Apache-2.0` |
| Author + email visible in README | ✅ `Lei Meng`, `evangel2022@163.com` |
| Commit author on remote | ✅ `Lei Meng <evangel2022@163.com>` |
| No GitHub Release created | ✅ (not authorized) |
| No version tag created | ✅ (not authorized) |

**[FACT] Repository remains private**, as it was before this task. Changing visibility was explicitly
outside the authorization and was not performed.

---

## 10. Remaining limitations and unresolved risks

### Product limitations (unchanged, disclosed in all documentation)

| # | Limitation | Marker |
|---|---|---|
| 1 | **AMD processors** — leaf `0x8000001D` / `0x8000001E` not implemented; cache reports `NOT_AVAILABLE` | **NOT_VERIFIED** |
| 2 | **Bare-metal Linux** — only WSL2 available | **NOT_VERIFIED** |
| 3 | **Multi-socket systems** | **NOT_VERIFIED** |
| 4 | **Hybrid P/E-core classification** — leaf `0x1A` not decoded | **NOT_VERIFIED** |
| 5 | **Container environments** | **NOT_VERIFIED** |
| 6 | **Windows 10 or earlier** | **NOT_VERIFIED** |
| 7 | Guest with hypervisor-present bit clear | **NOT_VERIFIED** (injection only) |
| 8 | Non-WSL2 Linux distributions | **NOT_VERIFIED** |

### Operational risks

| # | Risk | Severity | Mitigation |
|---|---|---|---|
| 1 | Release Windows binary differs from P6-D; two hashes exist | Low | Disclosed in README, Tutorials, and release manifest |
| 2 | Binaries are **not code-signed**; SmartScreen will warn | Low | Disclosed |
| 3 | `dist/selftest/tinycpu_noosxsave.exe` is a fault-injection fixture and is published | Low | Documented |
| 4 | **Repository is private** — not yet publicly discoverable | Medium | Owner decision; visibility change not authorized |
| 5 | Historical build logs under `reports/` contain workspace paths as evidence | Low | Consistent with the published audit corpus; no credentials or usernames beyond the project directory |
| 6 | No CI/CD configured | Low | Out of scope |
| 7 | `tests/cpuid_oracle.py` published though it has no runtime role | Negligible | It is a documented dev analysis tool |

### Explicitly NOT done (outside authorization)

* No GitHub Release created.
* No version tag created.
* Repository visibility **not** changed.
* No P6.1 ISA compatibility analysis.
* No benchmarking.
* No new product features beyond the release-critical privacy fix.
* No force-push, no history rewrite.

---

## 11. Phase-by-phase evidence index

| Phase | Evidence |
|---|---|
| A | [`BASELINE.md`](BASELINE.md) |
| B | `LICENSE`, README license sections (§6 above) |
| C | `tests/privacy_paths.ps1`, `logs/PRIVACY-PATHS-WINDOWS.txt` |
| D | `.quarantine/2026-12-13-pre-release/` (git-ignored) |
| E | link validation results (§ in QA report) |
| F | `release/v0.1.0-dev/RELEASE-MANIFEST.md` |
| G | [`FINAL-QA-REPORT.md`](FINAL-QA-REPORT.md), `logs/**` |
| H | `git` staging audit (§7 above) |
| I | commit `cb08f69` |
| J | remote verification (§9 above) |

---

**Delivered by Lei Meng · evangel2022@163.com**

*Task complete. Stopped after post-push verification as instructed.*
