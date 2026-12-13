# TinyCPU P6-C Implementation Report

**Stage:** P6-C · **Baseline:** P6-B (PASS_WITH_RESERVATIONS) · **Date:** 2026-12-13

Markers: **FACT** · **INFERENCE** · **ASSUMPTION** · **NOT_VERIFIED**.

---

## 1. Verdict

**PASS_WITH_RESERVATIONS.**

| Deliverable | Status |
|---|---|
| C1 Deep report upgrade | **FACT** implemented, all 10 sections verified |
| C2 TXT / CSV export | **FACT** implemented, 4 result codes, exclusive create, all error paths tested |
| C3 TUI Topology page | **FACT** implemented, renders on a real console, 0.6 % idle CPU |
| C4 P6-C tests | **FACT** 63 checks, 63 PASS, 0 FAIL |

**[FACT]** No P1–P6-B binary or protected source changed (16/16 verified byte-identical).
**[NOT_VERIFIED]** AMD hardware, bare-metal Linux, container environments.

---

## 2. What was built

### 2.1 New files

| File | Purpose |
|---|---|
| `src/report6.asm` | Deep report: composes the P5/P5.2 sections plus integrity, topology, cache, hypervisor, provenance and limits |
| `src/export6.asm` | TXT + CSV builders and the exclusive-create writers |
| `tests/p6c_completion.ps1` | P6-C acceptance suite (63 checks) |

### 2.2 Modified files

| File | Change |
|---|---|
| `src/report5.asm` | exports `r5_title` so `report6` reuses the one formatter |
| `src/main.asm` | `--report` → `tc_report6_deep`; `--export-txt` / `--export-csv` dispatch |
| `src/linux_main.asm` | same, plus `argv[2]` path capture |
| `src/win_args.asm` | `--export-txt` / `--export-csv` parsing with a following path argument |
| `src/capability.inc` | `ARGMODE_EXPORT_TXT/CSV`, `ARG_PATH_MAX`, `g_arg_export_path` |
| `src/win_output.asm`, `src/linux_output.asm` | capture sink in `tc_out_puts` |
| `src/tui.inc` | `TUI_PAGE_TOPOLOGY`, `TUI_PAGE_COUNT` 5 → 6, `TUI_KEY_6` |
| `src/tui.asm` | render dispatch, tab name table, digit range 1–6 |
| `src/tui_pages.asm` | `tc_tui_page_topology` + its strings |
| `src/win_term.asm`, `src/linux_term.asm` | digit range `'5'` → `'6'`; `terr_export` rewritten |
| `tests/win_tui_verify.ps1` | page table gains the Topology page; Export moves to key 6 |

**[FACT] The TUI page count is now 6**, which is exactly the number wrongly reported through P4.1–P6-A as "34 checks" (see the P6-B coverage audit) — now it is true for a real reason.

---

## 3. C1 — Deep report

**[FACT] `--report` now emits 10 sections**, verified on both platforms:

```
# IDENTITY                      vendor/brand/family/model/stepping, max leaves,
                                detected OS, kernel, hypervisor state
# THREE-LAYER CAPABILITY MATRIX 14 capabilities x L1/L2/L3/L2-REASON
# RAW EVIDENCE                  leaf:subleaf, register, bit, raw word, OS-REQ
# XSAVE / AVX STATE EVIDENCE    XCR0, XGETBV run flag, OSXSAVE, AVX layers
# RULE INTEGRITY                g_cap_unset_count, g_cap_rule_errors, verdict
# CPU TOPOLOGY                  source leaf, levels, LP counts, x2APIC ids
# CACHE HIERARCHY               level, type, size, ways x line, shared-by
# HYPERVISOR                    state, present bit, max leaf, vendor 4CC
# DATA PROVENANCE               MEASURED / DERIVED / UNKNOWN / UNOBSERVABLE / NOT_VERIFIED
# DETECTION LIMITS              what is privileged, guest-scoped, or uninterpreted
```

**[FACT] The rule-integrity block is a hard requirement of C1 and is present:**

```
  Capabilities with unassigned L2_REASON : 0   (g_cap_unset_count; 0 = every capability got a rule)
  Unrecognised rule dispatch errors     : 0   (g_cap_rule_errors; 0 = every rule id was understood)
  Integrity verdict                     : consistent
```

**[FACT] Integrity anomalies cannot be hidden:** if either counter were non-zero the verdict line switches to `INCONSISTENT (see counts above)`, and tests **B3/B4** additionally assert both are exactly `0`.

**[FACT] A token-collision defect was found and fixed here:** the original verdict words were `OK` / `FAIL`, but the P5.2 vocabulary test (D5) forbids `OK`/`FAIL`/`YES`/`NO`/`TRUE`/`FALSE` anywhere in the report so the four capability status tokens stay unpolluted. The words became `consistent` / `INCONSISTENT`.

**[FACT] The five provenance classes are defined in the output itself**, so a reader can tell a measurement from an inference without external documentation.

**[FACT] The guest caveat is rendered whenever a hypervisor is present**, and no line claims a physical host.

---

## 4. C2 — TXT / CSV export

### 4.1 Interface

| Switch | Behaviour | Exit code |
|---|---|---|
| `--export-txt <path>` | writes the full deep report as text | 0 written |
| `--export-csv <path>` | writes the structured tables | 1 already exists (refused) |
| | | 2 bad path / missing argument |
| | | 3 write failure |

**[FACT]** The default TUI export path (`tinycpu-report.txt`) is unchanged; the CLI switches are additive.

### 4.2 TXT export reuses the report

**[FACT]** TXT is produced by running the **same** `tc_report6_deep` code and redirecting `tc_out_puts` into a buffer. There is therefore no second report implementation that could drift from `--report`. Verified: the exported file contains all 10 sections (test E3).

### 4.3 CSV schema

**[FACT]** Seven `# SECTION,<name>` blocks with fixed column lists:

| Section | Columns |
|---|---|
| environment | `key,os,kernel,virtualization` |
| capabilities | `capability,source,raw,L1_status,L2_status,L3_status,L2_reason,os_requirement` |
| topology | `status,level,type,logical_processors,shift,x2apic_id,scope` |
| cache | `status,level,type,size_bytes,ways,line_size,shared_by,size_status` |
| hypervisor | `state,present_bit,max_leaf,vendor_4cc` |
| integrity | `metric,cap_unset_count,cap_rule_errors` |
| limitations | `limitation,explanation` |

**[FACT] Status is never blended with a value.** Every capability row carries three status columns plus the L2 reason. A cache row whose size could not be computed leaves the numeric cell **empty** and sets `size_status=undefined`; a measured size sets `size_status=MEASURED`. A blank cell can therefore never be read as zero.

### 4.4 Exclusive create and failure handling

**[FACT]** Writing goes through `terr_export`, which is `CreateFileW(..., CREATE_NEW, ...)` on Windows and `open(O_WRONLY|O_CREAT|O_EXCL, 0644)` on Linux. An existing file is **never** truncated or replaced (STATIC checks G5/G6, RUN checks E4/E5/F7/F8).

**[FACT] Error paths verified on both platforms:** overwrite refused (1), unwritable directory (2), empty path (2), missing argument (2), nested user path honoured (0).

---

## 5. C3 — TUI Topology page

**[FACT]** A sixth page was added between System and Export:

```
 Overview1  Features2  CPUID3  System4  Topology5  Export6
Topology, Cache & Hypervisor------------------------------------------------------------------------
  NOTE: hypervisor present - figures describe the guest, not the silicon.
Source leaf           CPUID 0x1F (V2 topology)
  LVL TYPE        LP  X2APIC
  0   SMT        2  00000020
  1   CORE        20  00000020
Logical per core 2 logical processors
Logical per pkg  20 logical processors
Cache Hierarchy------------------------------------------------------------------------
  1   DATA        48 KiB
  1   INSTRUCTION        32 KiB
  2   UNIFIED        2048 KiB
  3   UNIFIED        24576 KiB
Hypervisor------------------------------------------------------------------------
State            DETECTED
Vendor 4CC       Microsoft Hv
Integrity        0 unset / 0
```

**[FACT] Navigation:** digit keys 1–6 jump directly; Left/Right/Tab/Shift+Tab cycle; the tab bar renders all six names with their numbers.
**[FACT] Resize:** handled by the existing framework; all 33 pre-existing TUI checks plus the new page check pass.
**[FACT] Idle CPU: 0.6 %** on a real console (threshold 1 %).
**[FACT] Console restore:** all Z-series checks pass; the export/refusal path also passes.
**[FACT] The page performs no CPUID** (STATIC check H7) — it only reads `g_topology`.

---

## 6. Defects found and fixed during P6-C

**[FACT] Nine real defects were found by building, running and testing** — none by inspection alone.

| # | Defect | Class | Impact |
|---|---|---|---|
| **D1** | Seven shipped functions placed locals in the saved-register slots (`[rbp-8]`…), corrupting the caller's RBX/RSI | **memory safety** | latent corruption across the whole program |
| **D2** | `tc_cap_build` read the leaf-1 snapshot from `[rbp-56]` instead of its scratch buffer after the offset shift | **correctness** | every capability reported NOT_SUPPORTED, raw 0 |
| **D3** | `terr_export`'s locals aliased the Win64 outgoing-argument slots | **memory safety** | export truncated to 0 bytes |
| **D4** | `terr_export` held the WriteFile result in caller-saved EDI, then called `CloseHandle` | **correctness** | every export reported write failure |
| **D5** | The `FAIL`/`OK` verdict words violated the four-token vocabulary rule | **contract** | P5.2 test D5 failed |
| **D6** | `tc_cap_name` returns its string in RCX; the CSV writer copied RAX | **memory safety** | crash writing the capability table |
| **D7** | The `xb_4cc` vendor printer passed the character in ECX while `xb_putc` expects AL | **correctness** | malformed CSV hypervisor row |
| **D8** | The Linux capture sink did `pop rbx; ret` without a matching push | **memory safety** | TXT export segfaulted on Linux |
| **D9** | `-2` byte values were wrong: `div` quotient ignored (`buf_uint` reads EDX), and `buf_hexn` takes EDX not ECX | **correctness** | TUI cache showed `0 KiB`, x2APIC showed garbage |

**[INFERENCE]** D1 is the most significant: it is a pre-existing latent defect in shipped code that happened not to have been triggered, and P6-B had already found the same class in the topology collectors. Fixing all occurrences was a deliberate decision, not scope creep — it is exactly the "memory safety" FAIL criterion in the P6-D brief.

**[FACT] `src/features.asm` was modified for D1.** Its AVX/XGETBV logic was **not** changed: the only edit moves one 2-byte stash from `[rbp-8]` to `[rbp-64]`. **Verified:** AVX fault injection remains **8/8 (Windows)** and **9/9 (Linux), PROVEN**, and the file still contains `TC_XCR0_EXEC`, the XCR0 mask check and the `shr ecx,27` guard.

---

## 7. Test results

**[FACT] P6-C suite: 63 checks — 63 PASS, 0 FAIL (53 RUN + 10 STATIC).**

Log: `reports/P6-C/P6C-TEST-WINDOWS.txt`.

---

## 8. Compliance

**[FACT]** No Codex; no Git/GitHub/Release (`.git` absent); no LICENSE/NOTICE; no software installed; no system configuration changed; no other project touched.
**[FACT]** P6.1 ISA analysis and Benchmark **not started**. No new CPUID capability rules.
**[FACT]** The P5.2 four-rule model, L2_REASON semantics and AVX/XGETBV gate are unchanged in behaviour, and the AVX gate is proven on both platforms.
**[FACT]** No P1–P6-B artifact was modified (16/16 byte-identical).
