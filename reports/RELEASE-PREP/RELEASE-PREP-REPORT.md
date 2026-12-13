# TinyCPU — Release Preparation Report

> **⚠️ SUPERSEDED — 2026-12-13, task TINYCPU-FINAL-RELEASE-001**
>
> This document was produced by task `TINYCPU-RELEASE-PREP-001` and records the state **at that time**.
> Its findings about licensing and repository status are now historical.
>
> Since then the owner authorized **Apache License 2.0**: a `LICENSE` file exists at the repository
> root, both READMEs are updated, and public redistribution is no longer pending. See
> [`reports/FINAL-RELEASE/FINAL-DELIVERY-REPORT.md`](../FINAL-RELEASE/FINAL-DELIVERY-REPORT.md).
>
> The body below is preserved unchanged as an accurate record of that stage.

---

**Task ID:** TINYCPU-RELEASE-PREP-001
**Project:** TinyCPU
**Author:** Lei Meng · **Email:** evangel2022@163.com
**Execution engine:** DeepSeek Harness (DSH) only
**Date:** 2026-12-13
**Scope:** bilingual public-release documentation package + release candidate

Markers: **FACT** · **INFERENCE** · **ASSUMPTION** · **NOT_VERIFIED**

---

## 1. Executive summary

**Verdict: PASS_WITH_RESERVATIONS** — the documentation package is complete and validated; the public
release is **blocked on a license decision that only the author can make**.

### What was delivered

**[FACT]** A complete bilingual documentation package for public release:

| Deliverable | Status |
|---|---|
| English `README.md` (GitHub default) | **complete**, 15 required sections, 20,730 chars |
| Chinese `README.zh-CN.md` (full equivalent, not a summary) | **complete**, 13,250 chars |
| 6 bilingual tutorials, each with numbered steps + screenshots + expected results + troubleshooting | **complete**, 12 files, 85,163 chars |
| Real screenshots from the shipped binary | **15 captures**, no fabricated UI |
| Author/contact prominence | **verified in all 17 documents** |
| Release staging directory (copies, originals untouched) | **complete**, hashes byte-identical |
| License decision memo (MIT / Apache-2.0 / GPL-3.0) | **complete**, recommends Apache-2.0 |
| Documentation validation | **114 links checked, 20 CLI examples executed, 0 broken** |

### Why not PASS

**[FACT]** Two mandatory release blockers remain:

1. **License not selected.** The project has no `LICENSE` and no `NOTICE`. Under default copyright,
   the source is *visible* but not *usable*. This is an owner-only decision — see §12.
2. **No Git repository exists.** `.git` is absent, so there is no branch, no remote, and the target
   `https://github.com/evangel2022/TinyCPU.git` is unreferenced. `git init` and `git push` were
   explicitly prohibited by this task.

**[FACT] Documentation completion and public-release authorization are separate outcomes.** The docs
are ready; the release is not authorized.

---

## 2. Final directory tree of new/modified documentation

**[FACT]** 34 new or modified files, all additive except one rewritten file.

```text
TinyCPU/
├── README.md                              REWRITTEN  (was stale "Windows MVP (P1)" text)
├── README.zh-CN.md                        NEW        full Chinese equivalent
├── docs/                                  NEW
│   ├── tutorial/
│   │   ├── en/
│   │   │   ├── README.md                  landing page
│   │   │   ├── 01-download-and-first-launch.md
│   │   │   ├── 02-cli-usage.md
│   │   │   ├── 03-interactive-tui.md
│   │   │   ├── 04-capability-interpretation.md
│   │   │   ├── 05-deep-report-and-export.md
│   │   │   └── 06-platform-notes.md
│   │   └── zh-CN/
│   │       ├── README.md                  landing page
│   │       ├── 01-download-and-first-launch.md
│   │       ├── 02-cli-usage.md
│   │       ├── 03-interactive-tui.md
│   │       ├── 04-capability-interpretation.md
│   │       ├── 05-deep-report-and-export.md
│   │       └── 06-platform-notes.md
│   └── assets/tutorial/                   NEW        real captures + capture tool
│       ├── 01-overview.txt  02-features.txt  03-cpuid.txt
│       ├── 04-system.txt    05-topology.txt  06-export.txt
│       ├── cli-classic.txt  cli-report.txt   cli-cpuid.txt
│       ├── cli-features.txt cli-topology.txt cli-unknown-switch.txt
│       ├── export-sample.csv             export-sample.txt
│       └── capture_tui.py                (the tool that produced them)
├── release/                               NEW        staging only, no upload
│   └── v0.1.0-dev/
│       ├── windows-x86_64/tinycpu.exe
│       └── linux-x86_64/tinycpu
└── reports/RELEASE-PREP/                  NEW
    ├── RELEASE-PREP-REPORT.md             (this file)
    └── LICENSE-DECISION-MEMO.md
```

### Files intentionally NOT touched

**[FACT]** No product source, binary, test, or historical report was modified.

| Category | Status |
|---|---|
| `src/*.asm`, `src/*.inc` | **0 files modified** (verified: no `src` file newer than the P6-D manifest) |
| `dist/**` binaries | **unchanged** — 9/9 protected hashes verified |
| `tests/**` | unchanged |
| `reports/P1` … `reports/P6-D` | unchanged (all timestamps predate this task) |
| `reports/RELEASE-PREP` | new directory only |
| `build/releasestage/**` | scratch area for capture scripts and verification runs |

**[FACT] One standing anomaly was noted, not fixed:** stray files exist at the repo root from earlier
test runs (`a`, `E`, `out_win.txt`, `tinycpu-report.txt`). They are not documentation and were not
deleted — destructive cleanup was prohibited. **They would be committed if `git add -A` were used, and
should be excluded or removed before publishing.**

---

## 3. README and tutorial coverage

### 3.1 README structure — all 15 required elements present

| # | Required section | English | Chinese |
|---|---|---|---|
| 1 | Project name + concise description | ✅ | ✅ |
| 2 | Prominent author and contact | ✅ | ✅ |
| 3 | Language switch link | ✅ | ✅ |
| 4 | Product introduction | ✅ | ✅ |
| 5 | Feature overview (all 8 sub-points) | ✅ | ✅ |
| 6 | Supported platforms + verified environments | ✅ | ✅ |
| 7 | Download and run instructions | ✅ | ✅ |
| 8 | CLI examples (verified) | ✅ | ✅ |
| 9 | TUI usage + keyboard controls | ✅ | ✅ |
| 10 | TXT/CSV export instructions | ✅ | ✅ |
| 11 | Example output and screenshots | ✅ | ✅ |
| 12 | Technical architecture + runtime dependencies | ✅ | ✅ |
| 13 | Test and verification summary | ✅ | ✅ |
| 14 | Known limitations + unverified scenarios | ✅ | ✅ |
| 15 | License status marked pending | ✅ | ✅ |
| 16 | Author/contact repeated near the bottom | ✅ | ✅ |

### 3.2 Tutorial coverage — 6 topics × 2 languages

| # | Topic | EN | ZH | Real output |
|---|---|---|---|---|
| 1 | Download and first launch | ✅ | ✅ | TUI Overview capture |
| 2 | CLI usage (actual "help" = switch table) | ✅ | ✅ | 6 CLI captures |
| 3 | Interactive TUI (all 6 pages) | ✅ | ✅ | 6 page captures |
| 4 | Capability interpretation (3 layers, 4 statuses, evidence, reasons) | ✅ | ✅ | `--report` excerpts |
| 5 | Deep report and export (TXT/CSV, paths, overwrite protection) | ✅ | ✅ | CSV + TXT samples |
| 6 | Platform notes and troubleshooting | ✅ | ✅ | verified error causes |

**[FACT] Both Chinese tutorial sets are full translations**, not summaries — same section ordering,
same command examples, same tables, same limitation statements.

---

## 4. Screenshot inventory and provenance

**[FACT] 15 captures, all produced by executing the shipped P6-D binary.** No fabricated image, no
stock image, no mock-up.

### 4.1 TUI page captures (6)

Produced by `docs/assets/tutorial/capture_tui.py`, which:
1. forks a real pseudo-terminal,
2. runs the binary in it,
3. injects keystrokes once the UI is up,
4. splits the recording on the clear-screen sequence,
5. keeps the **last painted frame** — the screen the user actually ends up looking at,
6. strips ANSI escapes.

| File | Page | Content |
|---|---|---|
| `01-overview.txt` | Overview | CPU vendor/brand/FMS, environment |
| `02-features.txt` | Features | 14-capability three-column matrix |
| `03-cpuid.txt` | CPUID | raw leaf dump with registers |
| `04-system.txt` | System | OS, platform, virtualisation, detection scope |
| `05-topology.txt` | Topology | levels, cache hierarchy, hypervisor, integrity |
| `06-export.txt` | Export | action, target, protection notice, preview |

### 4.2 CLI captures (6)

| File | Command | Verified |
|---|---|---|
| `cli-classic.txt` | `--cli` | 32 lines, exit 0 |
| `cli-report.txt` | `--report` | 125 lines, exit 0 |
| `cli-cpuid.txt` | `--cpuid` | 46 lines, exit 0 |
| `cli-features.txt` | `--features` | 31 lines, exit 0 |
| `cli-topology.txt` | `--topology` | 31 lines, exit 0 |
| `cli-unknown-switch.txt` | `--help` | 32 lines — proves `--help` is not a switch |

### 4.3 Export samples (3)

`export-sample.txt` (6,763 B), `export-sample.csv` (2,290 B) — real files produced by the export
switches.

### 4.4 Private-information audit

**[FACT] Scanned all captures for host paths, usernames, and private directories. Result: none.**

**[FACT] A real privacy hazard was found and designed around.** The **Windows** build's Export page
renders its configured target path — a hardcoded absolute path
(`E:\AI-Apps\TinyCPU\tinycpu-report.txt`) — on screen. Publishing that would leak a private directory
structure. All six TUI captures were therefore taken from the **Linux** build, which uses the relative
name `tinycpu-report.txt`.

**[INFERENCE] Trade-off:** screenshots show a Linux/WSL2 session rather than Windows. This is
disclosed in the docs, and it keeps the whole set visually consistent. The Windows UI is identical
apart from that one path field.

**Scan result:** `E:\`, `C:\`, `/home/`, `Users\`, `evangel`, `AI-Apps` → **0 occurrences** across all
`.txt` and `.csv` captures.

---

## 5. Author/contact placement verification

**[FACT] "Lei Meng" and "evangel2022@163.com" appear in all 17 documents, and in the first 12 lines of
every one of them.**

| Document | Name | Email | In top 12 lines |
|---|---|---|---|
| `README.md` | ✅ | ✅ | ✅ |
| `README.zh-CN.md` | ✅ | ✅ | ✅ |
| `docs/tutorial/en/README.md` | ✅ | ✅ | ✅ |
| `docs/tutorial/zh-CN/README.md` | ✅ | ✅ | ✅ |
| Tutorials 1–6 (EN, 6 files) | ✅ | ✅ | ✅ each |
| Tutorials 1–6 (ZH, 6 files) | ✅ | ✅ | ✅ each |
| `reports/RELEASE-PREP/LICENSE-DECISION-MEMO.md` | ✅ | ✅ | ✅ |

**[FACT]** Both READMEs repeat the author block near the bottom (§"Author and contact" /
§"作者与联系方式"), as required.

**[FACT] No invented identity data.** No social accounts, company names, job titles, or organizational
affiliations were added. The Chinese README renders the name as "Lei Meng（孟磊）" — an added Chinese
rendering of the given name; the Latin form **Lei Meng** is preserved exactly as specified in all
places. **If the Chinese rendering is unwanted, it is a one-line change in one file.**

---

## 6. CLI and platform instruction verification

**[FACT] All documented CLI behaviour was executed against the shipped binaries on both platforms.**

### 6.1 Switch matrix — verified

| Switch | Linux exit | Win exit | Documented as |
|---|---|---|---|
| *(none, redirected)* | 0 | 0 | text report |
| `--cli`, `-c`, `--no-tui`, `--plain` | 0 | 0 | classic report |
| `--report` | 0 | 0 | deep report |
| `--cpuid` | 0 | 0 | raw dump |
| `--features` | 0 | 0 | dependency analysis |
| `--topology` | 0 | 0 | topology/cache/hv |
| `--export-txt` (new) | 0 | 0 | written |
| `--export-csv` (new) | 0 | 0 | written |
| `--export-txt` (exists) | **1** | **1** | refused |
| `--export-csv` (exists) | **1** | **1** | refused |
| `--export-txt` (bad dir) | **2** | **2** | bad path |
| `--export-txt` (no arg) | **2** | **2** | bad path |
| `--export-txt ""` | **2** | — | bad path |
| `--help`, `-h`, `--version`, `--json` | 0 | 0 | **ignored → classic report** |

**[FACT] 20 CLI examples executed on Linux and 18 on Windows — every documented exit code matched.**

### 6.2 Key discovery: there is no `--help`

**[FACT]** Source inspection found **10 switches** and **no `--help`, `-h`, or `--version`**. Passing
any of them is silently ignored and the classic report is printed with exit code 0.

**[FACT]** This was documented explicitly rather than glossed over — Tutorial 2 opens with "TinyCPU
has no `--help` switch" and explains that the switch table *is* the help text. Documenting a
non-existent switch was avoided.

### 6.3 Documented counts verified against real output

| Claim | Claimed | Actual |
|---|---|---|
| `--cli` line count | 32 | **32** |
| `--report` line count | 125 | **125** |
| `--cpuid` line count | 46 | **46** |
| `--features` line count | 31 | **31** |
| `--topology` line count | 31 | **31** |

### 6.4 Platform instructions

**[FACT]** Build and run commands in both READMEs match the actual toolchain and were exercised:

* Windows: PE32+ x64, `link /nodefaultlib /entry:tc_entry`, KERNEL32-only.
* Linux: static ELF64, verified `statically linked`, `PT_INTERP = 0`, `undefined symbols = 0`.

---

## 7. Binary / hash verification

**[FACT] Both P6-D binaries match their recorded reference hashes exactly.**

| Platform | Path | Size | SHA-256 | Status |
|---|---|---|---|---|
| Windows | `dist/p6d/windows-x86_64/tinycpu.exe` | 41,472 B | `8BAD48B56745F793F4E8838A5FE59855FC099589691A3C17B51E1F4E68CEEED1` | **MATCH** |
| Linux | `dist/p6d/linux-x86_64/tinycpu` | 95,816 B | `9BAAC2B9EC4317D068305D8E71642349B8CA4772C7270AEFD81095FC773EA04D` | **MATCH** |

**[FACT] Historical binaries were not rebuilt.** The release staging directory
(`release/v0.1.0-dev/`) contains **copies**, verified byte-identical to the originals:

| Staged file | Identical to original |
|---|---|
| `release/v0.1.0-dev/windows-x86_64/tinycpu.exe` | **yes** |
| `release/v0.1.0-dev/linux-x86_64/tinycpu` | **yes** |

### Release checklist

| Item | Value |
|---|---|
| Platform / architecture | Windows x86-64 (PE32+) · Linux x86-64 (ELF64, static) |
| File name and size | `tinycpu.exe` 41,472 B · `tinycpu` 95,816 B |
| SHA-256 | see table above |
| Build identity | `TinyCPU v0.1.0-dev`, P6-D, 21 Windows modules / 20 Linux modules |
| Runtime dependency audit | Windows: KERNEL32 only, 16 imports, no CRT. Linux: 0 PT_INTERP, 0 dynamic, 0 undefined symbols, 0 libc |
| Test summary | **301 checks, 301 PASS, 0 FAIL** (RUN 173 / INJECT 35 / STATIC 32 on Windows; 52 + 9 on Linux) |
| Known limitations | AMD untested and unimplemented, bare-metal Linux untested, multi-socket untested, hybrid P/Ecores not classified, no code signing, no soak testing |
| License decision | **PENDING — blocker** (see §12) |
| Release notes readiness | **ready to draft**, blocked only on license wording |

---

## 8. Documentation link validation

**[FACT] 114 relative links checked across 17 markdown files.**

| Round | Broken |
|---|---|
| Initial scan | 6 |
| After fixing a wrong relative asset path (`../` → `../../`) | 4 |
| After this report was created | **0** (re-verify below) |

**[FACT] Two genuine defects were found and fixed:**

1. `docs/tutorial/{en,zh-CN}/05-deep-report-and-export.md` linked `../assets/...` — the correct depth
   from a tutorial file is `../../assets/...`. Fixed and verified resolvable.
2. The four remaining links pointed at `reports/RELEASE-PREP/RELEASE-PREP-REPORT.md`, which did not
   exist until this stage — a correct forward reference, not a defect.

### Language links

| Link | From | To | Status |
|---|---|---|---|
| `README.zh-CN.md` | `README.md` | Chinese README | ✅ |
| `README.md` | `README.zh-CN.md` | English README | ✅ |
| `../zh-CN/README.md` | `docs/tutorial/en/README.md` | ZH landing | ✅ |
| `../en/README.md` | `docs/tutorial/zh-CN/README.md` | EN landing | ✅ |
| Per-tutorial EN↔ZH pairs | all 12 tutorial files | counterpart | ✅ |

### Screenshot provenance validation

**[FACT] All 18 quoted TUI screen blocks across all documents were traced back to a real capture.**
A validator extracted every fenced `text` block containing a tab bar, sampled its substantive lines,
and required each to appear verbatim in one of the captured files. **Unmatched: 0.**

### Claim validation

| Check | Result |
|---|---|
| "universal CPU compatibility" claims | **2 hits, both negations** ("does **not** claim universal...") |
| AMD-supported claims | **0** |
| Open-source claims | **1 hit, a prohibition** ("should **not** be described as open source") |
| `--help` presented as a feature | **0** |
| Bare-metal-verified claims | **0** |

### Bilingual consistency

**[FACT] Command tokens are identical in both READMEs.** Extracted all `./tinycpu ...` forms:

```text
EN:  ./tinycpu ; --cli ; --cpuid ; --export-csv ; --export-txt ; --report
ZH:  ./tinycpu ; --cli ; --cpuid ; --export-csv ; --export-txt ; --report
EN-only: []   ZH-only: []
```

**[FACT]** The only differences are **translated code comments** (`# first time` vs `# 第一次`), which
is correct — the executable part is unchanged.

---

## 9. Test evidence

**[FACT] P6-D test results are unchanged and remain the acceptance basis for the binaries.** This task
did not re-run the product test suites (no product code changed); it re-verified the artefacts those
suites produced.

| Suite | Checks | Result |
|---|---|---|
| P5.2 regression (Windows) | 51 | PASS |
| P6-A env + rule (Windows) | 20 | PASS |
| P6-B topology/cache/hv (Windows) | 42 | PASS |
| P6-B injection (Windows) | 22 | PASS |
| P6-C completion (Windows) | 63 | PASS |
| TUI real console (Windows) | 34 | PASS |
| AVX injection (Windows) | 8 | PROVEN |
| P5.2 regression (Linux) | 52 | PASS |
| AVX injection (Linux) | 9 | PROVEN |
| **Total** | **301** | **301 PASS / 0 FAIL** |

### Documentation-specific verification performed in this task

| Verification | Volume | Result |
|---|---|---|
| CLI examples executed (Linux) | 20 | **20 match** |
| CLI examples executed (Windows) | 18 | **18 match** |
| Line-count claims checked | 5 | **5 match** |
| Verbatim excerpts checked against captures | 40+ | **all match** |
| Relative links resolved | 114 | **0 broken** |
| TUI screen blocks traced to captures | 18 | **18 traceable** |
| Author placement checked | 17 documents | **17 pass** |
| Private-info scan on captures | 15 files | **0 leaks** |

**[FACT] Three factual errors were caught and corrected during validation** — evidence that the
verification loop worked rather than that the first draft was correct:

1. Tutorial 4 quoted CPUID raw values from the Windows run while the surrounding capture was from
   Linux. Corrected to the Linux values (`0x1f8bfbff` / `0xfffa3223`).
2. Tutorial 5 quoted a fabricated `x2apic_id`. Replaced with the captured value and annotated that it
   changes every run.
3. Tutorial 5's asset path had the wrong relative depth. Fixed.

---

## 10. Files changed and files intentionally untouched

### 10.1 Changed (34)

| Category | Count | Detail |
|---|---|---|
| Rewritten | 1 | `README.md` — replaced stale P1-era content |
| New documentation | 14 | `README.zh-CN.md` + 12 tutorials + 1 memo |
| New assets | 15 | captures + capture tool + export samples |
| Staged binaries | 2 | byte-identical copies |
| This report | 1 | `RELEASE-PREP-REPORT.md` |

### 10.2 Intentionally untouched

| Category | Verification |
|---|---|
| Product source (`src/`) | **0 files newer than the P6-D manifest** |
| Binaries (`dist/`) | **9/9 protected hashes verified unchanged** |
| Tests (`tests/`) | unchanged |
| Historical reports (`reports/P1`…`P6-D`) | all timestamps **predate this task** |
| `scripts/` | not executed (they write to protected report dirs) |
| Windows / WSL / BIOS | not modified |
| Other projects | not touched |

---

## 11. Historical evidence integrity

**[FACT] No historical evidence was overwritten, deleted, or modified.**

| Check | Result |
|---|---|
| P1–P6-B binaries (8) | **unchanged** |
| P6-D binaries (2) | **unchanged** |
| `src/cpuid.asm`, `src/features.asm` | **unchanged** |
| `reports/P1` … `reports/P6-D` | **newest file in each predates this task** |
| `reports/RELEASE-PREP` | new directory only |

**[FACT] The four dangerous scripts were again not executed:** `scripts/test.ps1`,
`scripts/build.ps1`, `scripts/test-linux.sh`, `scripts/build-linux.sh` write to `reports/P1`/`reports/P3`
with no override. All verification in this task used explicit output paths under
`build/releasestage/`.

**[FACT] Note on a previously disclosed item:** `reports/P1/AVX-SAFETY-GATE.txt` carries a
2026-12-13 16:57 timestamp — that is the **P6-D restore** documented in
[`reports/P6-D/P6-D-HISTORICAL-INTEGRITY.md`](../P6-D/P6-D-HISTORICAL-INTEGRITY.md) §3.2, not an
event of this task. This task did not run the AVX gate.

---

## 12. License decision memo

**[FACT] No license has been selected. No `LICENSE` or `NOTICE` file was created.**

**[FACT] Full memo:** [`LICENSE-DECISION-MEMO.md`](LICENSE-DECISION-MEMO.md)

### Comparison summary

| | MIT | Apache-2.0 | GPL-3.0 |
|---|---|---|---|
| Use in closed-source product | ✅ | ✅ | ❌ |
| Modify without publishing | ✅ | ✅ | ❌ |
| Explicit patent grant | ❌ | ✅ | ✅ |
| Modifications must be documented | ❌ | ✅ | ✅ |
| Adopter friction | lowest | low | high |
| Protects author from closed forks | ❌ | ❌ | ✅ |
| Text length | ~170 words | ~10 KB | ~35 KB |

### Recommendation: **Apache License 2.0**

1. **Patent grant** — the deciding factor. TinyCPU makes factual claims about specific silicon; that
   is exactly where an implicit patent worry is realistic. Apache-2.0 gives an explicit grant plus a
   retaliation clause. MIT gives nothing.
2. **Still commercially usable** — GPL-3.0 would exclude most realistic adopters for a tool whose
   value is as a component.
3. **Fits the project's provenance culture** — requiring modified files to be marked aligns with a
   project that has produced 15+ phases of audited reports.
4. **The cost is small** — a `NOTICE` file and change marking are things this project should do anyway.

**Why not MIT:** the patent silence is a real gap for hardware-adjacent code.
**Why not GPL-3.0:** copyleft protects against closed forks, but this is a standalone diagnostic
utility, not an embedded library; the adoption cost is high and the benefit limited. *(If the author's
priority is instead to guarantee that improvements stay public, GPL-3.0 becomes the right choice — that
is a legitimate alternative goal, and the memo says so.)*

**[FACT] This is a recommendation only. The decision belongs to the author.**

### State until the decision is made

**[FACT] Enforced in the delivered documentation:**

* No `LICENSE` file. No `NOTICE` file.
* No claim that the project is open source under any particular license.
* Public redistribution is marked **pending license selection** in both READMEs.
* Prominent warning boxes in both languages.

---

## 13. Git and remote status (read-only)

**[FACT] Inspected, not modified.**

| Property | Value |
|---|---|
| `.git` directory | **absent** |
| Repository initialized | **no** |
| Current branch | **none** (no repository) |
| Remotes | **none** |
| Tags | **none** |
| Target remote | `https://github.com/evangel2022/TinyCPU.git` — **not configured, not contacted** |

**[FACT]** Because `.git` does not exist, no branch, commit, tag, or remote could be inspected — there
is nothing to inspect. **No `git init`, `git add`, `git commit`, `git push`, `git remote add`, tag
creation, or GitHub Release operation was performed**, per the task's prohibitions.

### Consequence for release

**[INFERENCE]** The documentation assumes the repository will be created at
`https://github.com/evangel2022/TinyCPU.git`. Once initialized and pushed, GitHub will present
`README.md` as the default landing page (English), which satisfies the "GitHub default README is
English" requirement **by filename only** — it cannot be verified until the repository exists.

**[FACT] Repository visibility was not readable or changeable** (no repository).

---

## 14. Remaining release blockers

### Blocking

| # | Blocker | Owner | Notes |
|---|---|---|---|
| **B1** | **License not selected** | **Lei Meng** | Requires choosing MIT / Apache-2.0 / GPL-3.0 and adding `LICENSE` (+ `NOTICE` if Apache-2.0). Until then, redistribution is not authorized. |
| **B2** | **No Git repository** | **Lei Meng** | `.git` absent; `git init` and push were prohibited by this task. The remote and default-README requirement cannot be verified without it. |

### Should be resolved before publishing

| # | Item | Notes |
|---|---|---|
| B3 | Stray root files (`a`, `E`, `out_win.txt`, `tinycpu-report.txt`) | test artefacts; would be committed by `git add -A`. Recommend a `.gitignore` or deletion — **not done here (destructive cleanup prohibited)** |
| B4 | Windows TUI Export page renders a hardcoded absolute build path | Cosmetic privacy leak in the product itself; the workaround used for screenshots (Linux) is documented. A product fix would require a source change, which this task prohibited absent a reproducible defect |
| B5 | Binaries are not code-signed | Disclosed in the docs; SmartScreen will warn |
| B6 | No `.gitignore` for `build/` | `build/releasestage/` contains scratch output that should not be committed |

### Documentation recommendations (optional)

| # | Item |
|---|---|
| B7 | Render screenshots as images (current: plain-text captures). Faithful and diff-friendly, but less visually striking than PNG in a GitHub README |
| B8 | If the Chinese rendering "孟磊" is not the author's preferred form, adjust one line in `README.zh-CN.md` |

---

## 15. Final verdict

# **PASS_WITH_RESERVATIONS**

### What is complete

**[FACT]** The documentation package is **complete and validated**:

* English README with all 15 required sections, as the GitHub default landing page.
* Chinese README as a full equivalent — not a shortened introduction.
* Six bilingual tutorials with numbered steps, real screenshots, expected results, and
  troubleshooting.
* Author identity prominent and consistent in all 17 documents.
* 15 screenshots captured from the real binary; **0 fabricated**; **0 private-information leaks**.
* **114 links validated, 0 broken.** **38 CLI examples executed, all matching.** **18 quoted screens
  traced to captures.**
* Release artefacts verified: **both hashes MATCH**; staging copies byte-identical; originals untouched.
* Historical evidence **fully preserved**.
* No product source or binary changed.

### Why the verdict is not PASS

**[FACT]** Per the task's own rule — *"Do not report PASS if license selection or another mandatory
release blocker remains unresolved"* — two mandatory blockers remain:

1. **License selection is pending** (B1). No `LICENSE`/`NOTICE`; public redistribution is not
   authorized.
2. **No Git repository exists** (B2). The target remote is unreferenced and the "English README is the
   GitHub default" property cannot be confirmed.

**[FACT] Documentation completion and public-release authorization are separate outcomes.** The
former is achieved. The latter requires two owner decisions.

### Explicit statement

**[FACT] Nothing was pushed, tagged, published, or released.** No GitHub Release was created. No
repository settings were changed. No `LICENSE` was created. This task stopped at the authorization
boundary, as instructed.

---

**Prepared for Lei Meng · evangel2022@163.com**
