# TinyCPU P6-C — Test Results

Markers: **FACT** executed · **INFERENCE** derived · **NOT_VERIFIED** not established.

---

## 1. P6-C acceptance suite

**[FACT] 63 checks — 63 PASS, 0 FAIL — RESULT: PASS**
(53 **RUN** executed against the release binary, 10 **STATIC** source/artefact inspection.)

Log: `reports/P6-C/P6C-TEST-WINDOWS.txt`

| Group | Checks | Content |
|---|---|---|
| A — Deep report sections (C1) | 10 | all ten `#` sections present |
| B — Rule integrity surfaced (C1) | 6 | `g_cap_unset_count`, `g_cap_rule_errors`, verdict, real globals |
| C — Provenance legend (C1) | 7 | MEASURED/DERIVED/UNKNOWN/UNOBSERVABLE/NOT_VERIFIED, privileged note, guest note |
| D — L2_REASON coverage | 2 | 14/14 rows carry a reason, no `UNSET` |
| E — TXT export (C2) | 5 | creation, non-empty, all sections, refusal, byte-identical after refusal |
| F — CSV export (C2) | 10 | 7 sections, stable headers, `size_status`, MEASURED rows, 14 capability rows, refusal, byte-identical |
| G — Path and failure handling (C2) | 6 | bad dir, empty path, missing arg, nested path, CREATE_NEW, O_EXCL |
| H — TUI Topology page (C3) | 7 | page function, registration, count=6, dispatch, tab name, digit range, no CPUID |
| I — Legacy surfaces | 5 | 32-line CLI, byte-identical to P5.2, `--cpuid`/`--features`/`--topology` |

---

## 2. Evidence by kind — the distinction the brief requires

**[FACT]** The three kinds are never mixed:

| Kind | Count | What it proves |
|---|---|---|
| **RUN** | **53** | the shipped binary actually behaves this way on this machine |
| **STATIC** | **10** | a structural guarantee holds in source or in the artefact |
| **INJECT** | 0 in this suite | injection belongs to P6-B (22 checks) and the AVX gate (8/9 checks), which are run separately |

**[FACT] No check in the P6-C suite is an injection test**, because C1–C3 have no branch that hardware
cannot produce — they are presentation and filesystem behaviour, which real execution covers directly.

---

## 3. Key evidence quoted

**[FACT] Export result codes (all exercised):**

```
  new TXT file      -> exit 0, 6752 bytes
  existing TXT      -> exit 1 (refused), file SHA-256 unchanged
  bad directory     -> exit 2
  empty path        -> exit 2
  missing argument  -> exit 2
  nested user path  -> exit 0
  new CSV file      -> exit 0, 2282 bytes
  existing CSV      -> exit 1 (refused), file SHA-256 unchanged
```

**[FACT] Rule integrity surfaced:**

```
  Capabilities with unassigned L2_REASON : 0
  Unrecognised rule dispatch errors     : 0
  Integrity verdict                     : consistent
```

**[FACT] CSV status separation:** cache rows end with `MEASURED` for computed sizes; a row whose size
could not be computed leaves the numeric cell empty and prints `undefined` (exercised by the P6-B
injection case C8, which feeds an impossible geometry through the same code path).

**[FACT] TUI Topology page** is check **H-series** statically and **P8** on a real console; the full
TUI harness now runs **34 checks** (P4–P9 plus the unchanged key/resize/console/export groups), all
PASS, idle CPU 0.000–0.623 %.

---

## 4. Defects caught during P6-C

**[FACT] Nine defects were found by building and running, not by reading** (listed in
`P6-C-IMPLEMENTATION-REPORT.md` §6). The four most serious were memory-safety class:

| # | Defect | Symptom observed |
|---|---|---|
| D1 | locals placed in saved-register slots in seven functions | latent; surfaced while validating frame layouts |
| D3 | `terr_export` locals aliased Win64 outgoing-arg slots | export files were 0 bytes |
| D6 | CSV writer passed an index where `tc_cap_name` returns a pointer | access violation writing the capability table |
| D8 | Linux capture sink popped an unpushed register | TXT export segfaulted on Linux only |

**[INFERENCE]** D8 is instructive: the Windows export worked while the Linux one crashed, because
the two `tc_out_puts` implementations have different prologues. Testing only one platform would have
shipped the bug.

---

## 5. Regression after P6-C changes

**[FACT]** Every pre-existing suite was re-run on the P6-D release binaries:

| Suite | Result |
|---|---|
| P5.2 regression (Windows) | **PASS** (51) |
| P6-A env + rule integrity (Windows) | **PASS** (20) |
| P6-B topology/cache/hv (Windows) | **PASS** (42) |
| P6-B injection (Windows) | **PASS** (22) |
| P6-C completion (Windows) | **PASS** (63) |
| TUI real console (Windows) | **PASS** (34) |
| AVX fault injection (Windows) | **PROVEN** (8/8) |
| P5.2 regression (Linux) | **PASS** (52) |
| AVX fault injection (Linux) | **PROVEN** (9/9) |

Exact totals and logs are in `reports/P6-D/`.

---

## 6. NOT_VERIFIED

| # | Item |
|---|---|
| N1 | AMD hardware, bare-metal Linux, container environments |
| N2 | Filesystems that reject `O_EXCL` |
| N3 | Concurrent exports racing on one path |
| N4 | CSV imported into a real spreadsheet |
| N5 | Terminals narrower than the minimum width, and > 200 columns |
