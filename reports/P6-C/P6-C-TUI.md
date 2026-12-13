# TinyCPU P6-C — TUI Topology Page

Markers: **FACT** · **INFERENCE** · **NOT_VERIFIED**.

---

## 1. What was added

**[FACT]** A sixth page, placed between **System** and **Export**:

```
 Overview1  Features2  CPUID3  System4  Topology5  Export6
```

**[FACT] The page renders, verbatim on a real console (Windows, this machine):**

```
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
  Sources: CPUID leaves 0x1F/0x0B, 0x04, 0x40000000. See --report for
  full evidence, and --topology for the same data as plain text.
```

**[FACT] The same page on Linux (WSL2)** shows `Source leaf CPUID 0x0B (V1 fallback)`,
`Logical per pkg 32` and `shared_by 31` — correctly different, because the guest topology differs.

---

## 2. Navigation

| Input | Effect |
|---|---|
| `1`–`6` | jump directly to a page |
| `Left` / `Shift+Tab` | previous page (wraps) |
| `Right` / `Tab` | next page (wraps) |
| `Up` / `Down` | move the selection within the page |
| `F1` | help overlay |
| `Esc` | back to Overview |
| `Q` | quit, restoring the console |

**[FACT]** The digit range was extended from `'1'..'5'` to `'1'..'6'` in **both** terminal backends
(`win_term.asm`, `linux_term.asm`), and `TUI_KEY_6` was inserted so the `TUI_KEY_1..TUI_KEY_6` codes
stay **contiguous** — the backends map a digit with `sub eax,'1'; add eax,TUI_KEY_1`, which silently
breaks if a gap is introduced.

**[FACT] Tab bar:** `page_names` and `page_digits` gained a sixth entry; the bar renders
`Topology5` with its shortcut number, matching the existing idiom.

---

## 3. Resize and small terminals

**[FACT]** The page inherits the shared framework's resize handling: the existing Z-series checks
(enlarge, shrink, under-size warning, rapid resize) all pass alongside the new page.

**[INFERENCE]** On a terminal narrower than `TUI_MIN_COLS` the framework shows its under-size hint
instead of the page, so the page never renders into an undersized buffer.

---

## 4. Idle CPU and console restore

| Property | Result | Evidence |
|---|---|---|
| Idle CPU (single core) | **0.000 % – 0.623 %** across runs, threshold 1 % | P6-D TUI log |
| Console restored on quit | PASS (all Z checks) | same |
| No busy loop | PASS (idle screen unchanged after 5 s) | same |
| Export still works from its page | PASS (E1–E3) | same |

**[FACT] One transient measurement exceeded the threshold once (2.179 %)** during a run while other
test processes were active; an immediate clean re-run measured **0.623 %** and then **0.000 %**. The
page does no polling beyond the framework's existing input wait, which is why the steady state is
zero.

---

## 5. What the page does NOT do

**[FACT] The page performs no CPUID.** It only reads `g_topology`, which the startup pipeline filled.
This is asserted statically (test H7) and is what allows the P6-B injection harness to test the
collectors without any TUI involvement.

**[FACT] The page makes no decisions about status.** A non-`DETECTED` collector state prints the word
(`NOT_AVAILABLE` / `UNKNOWN`); it never prints zeros as if they were measurements.

**[FACT] The page is guest-safe.** Under a hypervisor it prints the caveat banner before any number,
and every topology row carries `scope=guest` in the CSV equivalent.

---

## 6. Regression of the other pages

**[FACT]** All pre-existing pages were re-verified on a real console after the change:

| Page | Check |
|---|---|
| Overview | P4 PASS |
| Features | P5 PASS |
| CPUID | P6 PASS |
| System | P7 PASS |
| **Topology** | **P8 PASS (new)** |
| Export | P9 PASS (moved to key 6) |

**[FACT]** The TUI harness now drives **six** pages instead of five. Its page-table check IDs shifted
(P8 is now Topology, P9 is Export); the total check count moved from 33 to **34** — the number that
was incorrectly reported through P4.1–P6-A, now true for a real reason (see
`reports/P6-B/P6-B-HISTORICAL-COVERAGE-AUDIT.md`).

---

## 7. NOT_VERIFIED

| # | Item |
|---|---|
| N1 | Very large terminals (> 200 columns) — layout was verified at 100×30 and 110×40 |
| N2 | Linux TUI under a non-WSL2 terminal emulator |
| N3 | Topology page content on a CPU with more than 16 levels or more than 16 cache entries (capped by the collectors) |
