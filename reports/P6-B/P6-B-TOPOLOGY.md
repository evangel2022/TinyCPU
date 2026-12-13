# TinyCPU P6-B — CPU Topology

Markers: **FACT** · **INFERENCE** · **ASSUMPTION** · **NOT_VERIFIED**.

---

## 1. Enumeration strategy

**[FACT]** Order, as required:

```
if CPUID.0:EAX >= 0x1F and CPUID.1F:0.EBX != 0  ->  use leaf 0x1F
else if CPUID.0:EAX >= 0x0B and CPUID.0B:0.EBX != 0  ->  use leaf 0x0B (fallback)
else  ->  TCP_ST_NOT_AVAILABLE
```

**[FACT]** The presence test is `EBX != 0` at subleaf 0, which is the architectural "this hierarchy is implemented" signal. **[FACT]** Every query is additionally re-checked against `TC_MAX_BASIC` before being issued.

**[FACT] Both paths are exercised on real hardware**, not just by injection:

| Platform | Leaf used | Evidence |
|---|---|---|
| Native Windows 11 | **0x1F** | `Source leaf : CPUID leaf 0x1F (V2 extended topology)` |
| WSL2 Linux (same CPU) | **0x0B** | `Source leaf : CPUID leaf 0x0B (V1 fallback; 0x1F unavailable)` |

**[INFERENCE]** This is a genuinely lucky T2 scenario: the WSL2 hypervisor masks 0x1F (max basic 0x1c), so the fallback path was validated by the environment rather than only by the double.

---

## 2. Fields captured

**[FACT]** Per level (`struct tc_topo_row`, 44 bytes):

| Field | Source | Notes |
|---|---|---|
| `TT_LEVEL` | subleaf index | which subleaf produced this row |
| `TT_TYPE_RAW` | `ECX[15:8]` | exactly as returned |
| `TT_TYPE` | normalised | `TCL_SMT/CORE/MODULE/TILE/DIE/UNKNOWN` |
| `TT_LP_COUNT` | **`EBX[15:0]`** | logical processors at this level |
| `TT_SHIFT` | `EAX[4:0]` | shift for the previous-level field |
| `TT_APIC_ID` | `EDX` | this processor's x2APIC id |
| `TT_RAW_EAX/EBX/ECX/EDX` | raw | full evidence retained |
| `TT_FLAGS` | — | `TERMINATOR/REPEAT/CLAMPED/BADTYPE` |

**[FACT] A bug was found and fixed here:** an earlier revision read the LP count from `ECX[7:0]`, which is the **level number**, not the count. That is why the first working build reported "0 logical processors per core". The correct source is `EBX[15:0]`.

---

## 3. Termination and bounds

**[FACT]** Three independent stop conditions, all tested:

1. **All-zero subleaf** — EAX|EBX|ECX|EDX == 0 → `TTF_TERMINATOR`, `TPF_TERMINATED`.
2. **Zero width** — `EAX[4:0] == 0` also terminates (a hierarchy cannot advance with shift 0).
3. **Hard caps** — `TCP_MAX_TOPO_LEVELS` (16 subleafs) and `TCP_MAX_TOPO_ROWS` (16 rows) → `TPF_CLAMPED`.

**[FACT] Duplicate guard:** a level whose type **and** count repeat the previous level sets `TTF_REPEAT` and stops the walk. This is what prevents a broken or hostile CPUID from looping the same hierarchy forever.

**[FACT]** Injection T6 walks **20 distinct subleafs** and confirms rows never exceed 16 with the process still exiting 0.

---

## 4. Cannot-coerce rules

**[FACT]** A level type outside `{SMT, CORE, MODULE, TILE, DIE}` becomes `TCL_UNKNOWN` and sets `TTF_BADTYPE`. **It is never mapped to CORE or SMT.**

**[FACT]** Injection T5 feeds type `99` and confirms the row prints `UNKNOWN-TYPE`.

**[FACT]** Derived widths (`TP_SMT_LP`, `TP_CORE_LP`, `TP_SOCKET_LP`) are only filled from rows of the matching **recognised** type, so an unknown type cannot contribute to them.

---

## 5. What the numbers do NOT claim

**[FACT]** The report renders, whenever the hypervisor class is `ENVV_HYPERVISOR`:

```
!! Hypervisor present: these figures describe the GUEST as this process sees it, not the silicon.
```

**[FACT] The two platforms disagree on this very machine** — proving the caveat is not cosmetic:

| | Native Windows | WSL2 Linux |
|---|---|---|
| Leaf | 0x1F | 0x0B |
| LP per package | **20** | **32** |
| x2APIC id | `0x19` | `0x0d` |

**[INFERENCE]** Neither figure is "the CPU's topology". Both are what the respective hypervisor presents. The tool now says so.

**[FACT]** The tool still **never** infers a physical package count from a single APIC id, and never presents the visible logical-processor count as the complete machine topology.

---

## 6. Status distinction

**[FACT]** `Topology:` prints `NOT_AVAILABLE` / `NOT_CHECKED` / `UNKNOWN` as words when the state is not `DETECTED`. No numbers are printed in those cases — injection T3 and T8 confirm.

**[FACT]** An all-zero first subleaf produces `NOT_AVAILABLE`, not a zero-valued row.

---

## 7. NOT_VERIFIED

| # | Item | Why |
|---|---|---|
| N1 | AMD topology (0x8000001E, `0x8000001D`) | no AMD hardware |
| N2 | Bare-metal Linux | only WSL2 available |
| N3 | Windows guest VM (non-Hyper-V) | not available |
| N4 | Multi-socket systems | single-socket machine |
| N5 | Hybrid P/E core accuracy | leaf 0x1A present but **not decoded** in P6-B |
| N6 | Container-visible topology | containers not tested |
| N7 | Comparison against OS-reported counts | not implemented in P6-B (**planned for P6-C input list**) |

**[INFERENCE]** N5 matters: the 20-LP figure is consistent with 6P+8E, but P6-B does **not** decode leaf 0x1A, so the tool does not claim to identify P vs E cores.
