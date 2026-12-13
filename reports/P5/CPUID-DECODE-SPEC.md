# TinyCPU — P5 CPUID Decode Specification

**Purpose.** Every CPUID leaf and bit this build decodes, with its normative
source and rationale. Anything not listed here is **not decoded**, and the
product says so explicitly rather than implying completeness.

Marker key: **[FACT]** verified · **[ASSUMPTION]** reasoned · **[NOT_VERIFIED]** not established.

---

## 1. Normative sources

| Ref | Document |
|---|---|
| **[SDM]** | Intel 64 and IA-32 Architectures Software Developer's Manual — Vol. 2A (instruction set, `CPUID`) and Vol. 1 Ch. 13 (`XSAVE`, XCR0) |
| **[AMD]** | AMD64 Architecture Programmer's Manual Vol. 3, Appendix E (`CPUID`) |

**[FACT]** For every bit used below, Intel and AMD define the same position,
register and meaning. Where a bit is vendor-specific it is *not* used.

## 2. Query discipline

**[FACT]** Two hard rules are enforced structurally in `src/cpuid_explore.asm`
and asserted by test A2 on both platforms:

1. **Basic leaf range** — a leaf is queried only if `leaf <= CPUID.0:EAX`
   (the declared maximum basic leaf).
2. **Extended leaf range** — extended leaves are enumerated only if
   `CPUID.0x80000000` is reachable at all, and then only while
   `leaf <= CPUID.0x80000000:EAX`.

**[FACT]** Subleaf discipline: leaf 7 is queried at subleaf 0 and 1; a leaf that
returns all zeros is recorded `CXF_ZEROED` ("unimplemented") and not expanded
further. The row table is bounded at `CX_MAX_ROWS = 64`; enumeration stops
rather than overflowing.

**[FACT]** Test A2 re-parses the deep dump and independently re-checks every
emitted leaf against the declared maximum: **0 violations on both platforms**.

## 3. Leaf 1 — `CPUID.00000001` (subleaf 0)

The compatibility leaf. **Only these bits are decoded:**

### 3.1 EDX (feature flags)

| Bit | Name | Used for | Source |
|---|---|---|---|
| 23 | MMX | capability `MMX` | [SDM] Vol.2A `CPUID` EDX[23] |
| 25 | SSE | capability `SSE` | [SDM] EDX[25] |
| 26 | SSE2 | capability `SSE2` | [SDM] EDX[26] |

### 3.2 ECX (feature flags)

| Bit | Name | Used for | Source |
|---|---|---|---|
| 0 | SSE3 | `SSE3` | [SDM] ECX[0] |
| 9 | SSSE3 | `SSSE3` | [SDM] ECX[9] |
| 12 | FMA | `FMA` (hardware) | [SDM] ECX[12] |
| 19 | SSE4.1 | `SSE4.1` | [SDM] ECX[19] |
| 20 | SSE4.2 | `SSE4.2` | [SDM] ECX[20] |
| 23 | POPCNT | `POPCNT` | [SDM] ECX[23] |
| 25 | AES-NI | `AES-NI` | [SDM] ECX[25] |
| 27 | OSXSAVE | AVX OS-enablement gate | [SDM] ECX[27] |
| 28 | AVX | `AVX` (hardware) | [SDM] ECX[28] |

**[FACT]** CPUID.1 EAX is decoded for family/model/stepping by the existing
`cpu_info.asm` (unchanged since P1), following [SDM] Vol.2A `CPUID`
(EAX[3:0] stepping, EAX[7:4] model, EAX[11:8] family, EAX[19:16] extended model,
EAX[27:20] extended family).

## 4. Leaf 7 subleaf 0 — `CPUID.00000007:0`

Structured extended feature flags. **Only EBX is decoded:**

| Bit | Name | Used for | Source |
|---|---|---|---|
| 3 | BMI1 | `BMI1` | [SDM] EBX[3] |
| 5 | AVX2 | `AVX2` (hardware) | [SDM] EBX[5] |
| 8 | BMI2 | `BMI2` | [SDM] EBX[8] |

**[FACT]** Leaf 7 subleaf 1 is enumerated and displayed but no bit is decoded
from it, because no capability in this build depends on it.

## 5. Leaf 0 and 0x80000000 — maximum leaf enumeration

| Leaf | Register | Meaning | Source |
|---|---|---|---|
| `0x00000000` | EAX | maximum basic leaf | [SDM] |
| `0x00000000` | EBX/EDX/ECX | vendor string ("GenuineIntel"/"AuthenticAMD") | [SDM] |
| `0x80000000` | EAX | maximum extended leaf | [SDM] |

**[FACT]** Test A5 confirms `CPUID.0:EAX` in the dump equals the value the
independent identity query used — the two cannot disagree.

## 6. XCR0 — the XSAVE control register

**[FACT]** `XCR0` is read with `XGETBV` **only** when `CPUID.1:ECX[27]`
(OSXSAVE) is 1. Executing `XGETBV` without OSXSAVE raises `#UD` and would kill
the process; this gate is the subject of the P4/P5 fault-injection proof.

| Bit | Meaning | Source |
|---|---|---|
| 1 | SSE/XMM state enabled by the OS | [SDM] Vol.1 13.3 |
| 2 | AVX/YMM state enabled by the OS | [SDM] Vol.1 13.3 |

`AVX_OS_ENABLED = (XCR0 & 0x6) == 0x6` — **both** components must be enabled;
enabling YMM without SSE is architecturally invalid.

## 7. Deliberately NOT decoded

**[FACT]** The following are outside P5 scope and are never read for a verdict:

- cache and TLB descriptors (leaf 4, 0x8000001D, 0x80000005/06)
- processor frequency / TSC ratio (leaf 0x15, 0x16, 0x06)
- any AVX-512 state or feature bit (leaf 7 subleaves 0 ECX/EDX, 0xD higher bits)
- thermal / power / monitoring leaves
- performance-monitoring leaves

**[FACT]** The TUI System page and the deep report both state this list, so a
reader is never left to assume a silent full-coverage dump.

## 8. Decoded-bit display in the Explorer

**[FACT]** For the selected row the Explorer annotates the bits this build
understands, by name and bit index (e.g. `AVX(28) OSXSAVE(27)`). Bits outside
the table above appear only in the raw register word and are not named — an
honest statement of coverage rather than a misleading explanation.

## 9. Traceability chain

**[FACT]** Every displayed verdict can be re-derived by hand:

```
cpuid_explore.asm   → raw EAX/EBX/ECX/EDX per (leaf, subleaf)  → --cpuid dump
cap_table.asm       → (name, leaf, subleaf, register, bit, rule) → --report header
capability.asm      → copies the rule + the actual raw register  → --report evidence
                    → derives L1/L2/L3                          → matrix + L3 column
```

**[FACT]** Test K4 closes the loop: it takes the raw word quoted in the
`--report` evidence table, extracts the documented bit, and checks it against
the reported L1 verdict — **14/14 rows re-derived on both platforms**.
