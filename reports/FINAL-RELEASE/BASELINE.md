# TinyCPU — FINAL-RELEASE Baseline Audit

**Task:** `TINYCPU-FINAL-RELEASE-001` · **Phase A**
**Date:** 2026-12-13 18:36 +08:00
**Working directory:** `E:\AI-Apps\TinyCPU`
**Author:** Lei Meng · **Email:** evangel2022@163.com

Markers: **FACT** · **INFERENCE** · **ASSUMPTION** · **NOT_VERIFIED**

This document records the state **before any modification** was made in this task.

---

## 1. Project structure at baseline

**[FACT]** Top-level entries:

| Type | Name | Note |
|---|---|---|
| dir | `build/` | build intermediates (not published) |
| dir | `dist/` | historical release binaries P1→P6-D |
| dir | `docs/` | bilingual tutorials + assets (from RELEASE-PREP-001) |
| dir | `release/` | staging copies of P6-D binaries |
| dir | `reports/` | P1→P6-D evidence + P6-C/P6-D/RELEASE-PREP reports |
| dir | `scripts/` | original build/test scripts (write to protected report dirs) |
| dir | `src/` | 34 NASM source files |
| dir | `tests/` | test harnesses |
| file | `README.md` | English, 20,857 bytes |
| file | `README.zh-CN.md` | Chinese, 20,471 bytes |
| file | `a` | **leftover**, 7 bytes, `MODE=0` |
| file | `E` | **leftover**, 7 bytes, `MODE=0` |
| file | `out_win.txt` | **leftover**, 648 bytes, classic CLI output |
| file | `tinycpu-report.txt` | **leftover**, 594 bytes, TUI export output |

**[FACT]** No `LICENSE`, no `NOTICE`, no `.gitignore`, no `.git`.

---

## 2. Git status at baseline

**[FACT]**

| Property | Value |
|---|---|
| `.git` present | **no** |
| Repository initialized | **no** |
| Branch | none |
| Remotes | none |
| Tags | none |
| Untracked / modified files | N/A — no repository exists |

**[FACT] There were no tracked files and therefore no uncommitted user changes that could be lost.**

**[FACT]** Tooling available:

| Tool | Version / path |
|---|---|
| git | 2.56.0.windows.3 at `E:\Program Files\Git\cmd\git.exe` |
| gh | `C:\Program Files\GitHub CLI\gh.exe`, authenticated as **evangel2022** (scopes: `gist`, `read:org`, `repo`, `workflow`) |
| git user.name | `evangel2022` |
| git user.email | `evangel2022@163.com` |

---

## 3. Remote repository state

**[FACT]** Inspected read-only with `git ls-remote` and the GitHub API. **Nothing was modified.**

| Property | Value |
|---|---|
| URL | `https://github.com/evangel2022/TinyCPU.git` |
| Exists | **yes** |
| Visibility | **private** |
| Default branch | `main` |
| Branches (`/branches`) | **`[]` — none** |
| Commits (`/commits`) | **HTTP 409 "Git Repository is empty"** |
| Size | `0` |
| License (API) | `null` |
| Description | "Pure x86-64 assembly CPU information and instruction-set detection utility." |
| `git ls-remote` output | **empty** (no refs) |

**INFERENCE:** the remote is an **empty, freshly created repository**. There is no remote history to
reconcile, so a normal first push is safe and **no force-push will be needed**.

**FACT:** push permission is `admin: true, maintain: true, push: true` for the authenticated account.

---

## 4. Existing documentation (from task TINYCPU-RELEASE-PREP-001)

**[FACT]** Complete and previously validated:

| Item | State |
|---|---|
| `README.md` | English, 15 required sections |
| `README.zh-CN.md` | full Chinese equivalent |
| `docs/tutorial/en/` | 7 files (landing + 6 tutorials) |
| `docs/tutorial/zh-CN/` | 7 files (landing + 6 tutorials) |
| `docs/assets/tutorial/` | 15 real captures + `capture_tui.py` |
| `release/v0.1.0-dev/` | staged copies of the two P6-D binaries |
| `reports/RELEASE-PREP/` | 3 files (report, memo, manifest) |

**[FACT]** At baseline the READMEs stated the license was **not yet selected** — that statement is the
subject of Phase B of this task.

---

## 5. P6-D binary hashes at baseline

**[FACT]** Both matched their expected reference values **before** any work in this task:

| Platform | Path | Size | SHA-256 | Status |
|---|---|---|---|---|
| Windows | `dist/p6d/windows-x86_64/tinycpu.exe` | 41,472 B | `8BAD48B56745F793F4E8838A5FE59855FC099589691A3C17B51E1F4E68CEEED1` | **MATCH** |
| Linux | `dist/p6d/linux-x86_64/tinycpu` | 95,816 B | `9BAAC2B9EC4317D068305D8E71642349B8CA4772C7270AEFD81095FC773EA04D` | **MATCH** |

**[FACT]** Release staging copies were byte-identical to their `dist/p6d/` sources.

---

## 6. Historical evidence inventory

**[FACT]** All historical report directories present and intact:

| Directory | Files |
|---|---|
| `reports/P1` | 11 |
| `reports/P2` | 7 |
| `reports/P3` | 16 |
| `reports/P4` | 9 |
| `reports/P4.1` | 5 |
| `reports/P5` | 12 |
| `reports/P5.2` | 8 |
| `reports/P6-A` | 9 |
| `reports/P6-B` | 9 |
| `reports/P6.0` | 3 |
| `reports/P6-C` | 7 |
| `reports/P6-D` | 5 |

**[FACT]** Newest-file timestamps: all P1–P6-D directories predate this task's start (18:36). The most
recent are `reports/P6-C` (16:56) and `reports/P6-D` (16:57), both from the P6-D work.

**[FACT] Historical binaries present (17 files under `dist/`),** including P1, P4, P4.1, P5, P5.2, P6-A,
P6-B, P6-D for both platforms plus `dist/selftest/tinycpu_noosxsave.exe`.

---

## 7. Build and test commands

**[FACT] Windows build:**

```
nasm -f win64 -I src/ -o build/<m>.obj src/<m>.asm      (21 modules)
link /nologo /subsystem:console /machine:x64 /entry:tc_entry /nodefaultlib
     /DEBUG:NONE /OPT:REF /OPT:ICF /out:tinycpu.exe <objs> kernel32.Lib
```

**[FACT] Linux build** (must run on native ext4, never `/mnt/e`):

```
nasm -f elf64 -I src/ -o obj/<m>.o src/<m>.asm          (20 modules)
ld -m elf_x86_64 -static -nostdlib --build-id=none -e _start -o tinycpu obj/*.o
```

**[FACT] Test suites available:**

| Suite | Script |
|---|---|
| P5.2 regression | `tests/p5_suite.ps1`, `tests/p5_suite.sh` |
| P6-A env/rule | `tests/p6a_env_rule.ps1` |
| P6-B topology | `tests/p6b_topology.ps1` |
| P6-B injection | `tests/p6b_inject.ps1` |
| P6-C completion | `tests/p6c_completion.ps1` |
| TUI real console | `tests/win_tui_verify.ps1` |
| AVX fault injection | `tests/avx_safety_gate.ps1`, `tests/avx_safety_gate_linux.sh` |

**[FACT] Prior results (P6-D):** 301 checks, 301 PASS, 0 FAIL across both platforms.

---

## 8. Known issues at baseline

| # | Issue | Class |
|---|---|---|
| 1 | **Windows TUI Export page renders `E:\AI-Apps\TinyCPU\tinycpu-report.txt`** — a private absolute path, both displayed and used as the export target | **FACT** — from `src/main.asm` `s_export_path_win2` |
| 2 | Four leftover files at repo root (`a`, `E`, `out_win.txt`, `tinycpu-report.txt`) | **FACT** — test artefacts |
| 3 | No license | **FACT** — addressed by this task |
| 4 | No `.gitignore` | **FACT** |
| 5 | No Git repository | **FACT** |
| 6 | P6-C test harness lacked isolation for its nested-path export case (left a stale `sub/nested.csv`) | **FACT** — latent flake, fixed in Phase G |
| 7 | `tests/cpuid_oracle.py` exists but has no runtime role | **FACT** — dev-only analysis tool |
| 8 | Scripts in `scripts/` write to protected `reports/P1`/`reports/P3` with no override | **FACT** — must not be run |

---

## 9. Safety determinations before modification

**[FACT] Confirmed safe to proceed:**

* No uncommitted user changes can be lost — there is no repository.
* The remote is empty, so no remote history can be overwritten.
* Historical evidence will be preserved; no report directory is targeted for modification.
* The P6-D binaries will not be modified in place; a rebuild (if needed) goes to a separate path.

**[FACT] Guard rails applied for the rest of this task:**

* Never run `scripts/test.ps1`, `scripts/build.ps1`, `scripts/test-linux.sh`,
  `scripts/build-linux.sh` — they overwrite `reports/P1`/`reports/P3` with no output override.
* Always pass explicit output paths (`-OutFile`, `TINYCPU_OUT`, `TINYCPU_AVX_REPORT_DIR`,
  `TINYCPU_BUILD_ROOT`).
* Build the Phase C fix into `build/release-fix/`, leaving `dist/p6d/` untouched.
* Never `git add -A` before reviewing the full staged list.
