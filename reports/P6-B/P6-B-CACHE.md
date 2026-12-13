# TinyCPU P6-B — Cache Hierarchy

Markers: **FACT** · **INFERENCE** · **ASSUMPTION** · **NOT_VERIFIED**.

---

## 1. Enumeration

**[FACT]** Leaf `0x04`, subleafs walked from 0 upward, terminating when `EAX[4:0] == 0` (cache type 0) or when `TCP_MAX_CACHE_ROWS` (16) is reached. The leaf is only queried when `TC_MAX_BASIC >= 0x04`.

**[FACT]** Injection C7 sets `max=0x2` and confirms the leaf is never queried — the section reports `NOT_AVAILABLE`.

---

## 2. Fields captured per cache instance

**[FACT]** `struct tc_cache_row` (80 bytes):

| Field | CPUID source | Transformation |
|---|---|---|
| `TC_TYPE_RAW` | `EAX[4:0]` | raw |
| `TC_TYPE` | normalised | `TCC_DATA/INSTRUCTION/UNIFIED/UNKNOWN` |
| `TC_LEVEL` | `EAX[7:5]` | raw |
| `TC_SELF_INIT` | `EAX[8]` | raw |
| `TC_FULLY_ASSOC` | `EAX[9]` | raw |
| `TC_MAX_LP` | `EAX[25:14]` | raw (logical processors sharing) |
| `TC_LINE_SIZE` | `EBX[11:0]` | **+1 → bytes** |
| `TC_PARTITIONS` | `EBX[21:12]` | **+1** |
| `TC_WAYS` | `EBX[31:22]` | **+1** |
| `TC_SETS` | `ECX` | **+1**, held as 64-bit |
| `TC_SIZE_BYTES` | computed | 64-bit, may be 0 if not computable |
| `TC_RAW_*` | all four | full evidence retained |

**[FACT]** Every raw CPUID word is retained, so a reported size can always be re-derived from the log.

---

## 3. Size computation and overflow protection

**[FACT]** Formula, per the SDM:

```
size = (Ways+1) × (Partitions+1) × (LineSize+1) × (Sets+1)
```

**[FACT]** Implementation:

1. `ways × partitions` (both ≤ 2^10) — fits in 32 bits.
2. `× line size` (≤ 2^12) — product ≤ 2^32.
3. `× sets` (a genuine 64-bit value) via `MUL` → `RDX:RAX`.
4. **`RDX != 0` ⇒ overflow** → flagged `TCF_OVERFLOW`, size stored as 0 and printed `undefined`.
5. **`result > 1 GiB` ⇒ implausible** → flagged `TCF_IMPLAUSIBLE`, printed `undefined`.

**[FACT] Step 5 was added because the tests exposed a gap.** With `ways=1024, partitions=1024, line=4096, sets=2^32`, the product is `2^54` — which **fits** in 64 bits, so the overflow test alone passed it through, and the tool printed `18014398509481984B` as a confident measurement. A physically impossible size must never be presented as data, so a plausibility bound was added (`TCP_CACHE_MAX_PLAUSIBLE = 1 GiB`).

**[FACT]** Injection C8 now confirms the row renders `undefined`.

**[FACT] A second defect was found here:** loading `TC_WAYS` with a 64-bit `MOV` also read the adjacent `TC_SETS` dword, injecting a factor of 2^32. Every cache size was wrong by ~10^13 until the loads were changed to 32-bit (zero-extending) form.

---

## 4. Hardware verification

**[FACT] Raw CPUID captured from this machine** (probed directly, subleafs 0–4):

```
04:0  EAX=fc004121 EBX=02c0003f ECX=0000003f
04:1  EAX=fc004122 EBX=01c0003f ECX=0000003f
04:2  EAX=fc01c143 EBX=03c0003f ECX=000007ff
04:3  EAX=fc1fc163 EBX=02c0003f ECX=00007fff
04:4  all zero  (terminator)
```

**[FACT] Independent hand computation vs tool output:**

| Subleaf | ways | part | line | sets | computed | tool output | match |
|---|---|---|---|---|---|---|---|
| 0 (L1D) | 12 | 1 | 64 | 64 | **49152** | `49152B` | ✔ |
| 1 (L1I) | 8 | 1 | 64 | 64 | **32768** | `32768B` | ✔ |
| 2 (L2) | 16 | 1 | 64 | 2048 | **2097152** | `2097152B` | ✔ |
| 3 (L3) | 12 | 1 | 64 | 32768 | **25165824** | `25165824B` | ✔ |

**[FACT]** Identical values are produced by **both** the Windows and Linux binaries, from independent builds.

**[INFERENCE]** 48 KiB L1D / 32 KiB L1I are unusual but plausible for a 14th-gen Intel part with a large L1D; they are what the CPU reports, and the tool's job is to report that faithfully with the evidence attached.

---

## 5. Cannot-coerce and independence rules

**[FACT]** A non-zero type outside `{DATA, INSTRUCTION, UNIFIED}` becomes `TCC_UNKNOWN` and sets `TCF_BADTYPE`. Injection C5 feeds type `7` and confirms the row prints `UNKNOWN-CACHETYPE`. **It is never relabelled as a known type.**

**[FACT]** The absence of one level does **not** imply anything about others: each row is independent, and `CH_ROWS` simply reflects how many the CPU enumerated. A CPU exposing only L2 is reported with exactly one row.

---

## 6. Virtualization labelling

**[FACT]** When the hypervisor class is `ENVV_HYPERVISOR`, the cache block sets `CHF_VIRTUAL`, and the topology section carries the explicit guest caveat.

**[FACT]** On this machine the cache figures happen to agree between native Windows and WSL2. **[INFERENCE]** That is **not** guaranteed in general — a hypervisor may mask or alter cache leaves — which is why the flag exists rather than being assumed unnecessary.

**[FACT]** The tool does not claim these are silicon cache parameters; it reports what this execution environment exposes and labels it as such.

---

## 7. NOT_VERIFIED

| # | Item | Why |
|---|---|---|
| N1 | AMD cache path (`0x8000001D`) | absent here (all-zero); no AMD hardware. Only `0x04` is implemented. |
| N2 | CPUs with >4 cache levels | not available |
| N3 | Cache leaves altered by a hypervisor | this hypervisor passes them through; masking untested |
| N4 | Inclusive-of-lower-level semantics | `EDX` bit 1 is captured raw but **not interpreted** in P6-B |
| N5 | `EAX[13:10]` complex cache indexing | captured raw, not interpreted |

**[FACT]** P6-B deliberately interprets only the fields the SDM defines unambiguously for leaf 0x04 and leaves the AMD-specific and complex-indexing bits as raw evidence.
