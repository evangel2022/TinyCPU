# TinyCPU — P5 Three-Layer Capability Model & Dependency Table

Marker key: **[FACT]** verified · **[ASSUMPTION]** reasoned · **[NOT_VERIFIED]** not established.

---

## 1. Why three layers

A single "supported" flag conflates three different questions. TinyCPU reports
them separately so a reader can see *which* of them failed:

| Layer | Question | Evidence source | Meaning when not SUPPORTED |
|---|---|---|---|
| **L1 Hardware support** | Does the silicon implement this instruction set? | the CPUID feature bit only | `NOT_SUPPORTED` = bit clear; `NOT_AVAILABLE` = source leaf does not exist |
| **L2 OS enablement** | Has the running OS enabled the architectural state it needs? | `OSXSAVE` + `XCR0` | `NOT_SUPPORTED` = OS did not enable the state; `NOT_AVAILABLE` = no OS arbitration exists for this instruction set |
| **L3 Application usability** | May *this process* legally execute these instructions right now? | derived from L1 ∧ L2 by the rule table | `NOT_SUPPORTED` = cannot execute legally |

**[FACT]** The status vocabulary is exactly the project's four tokens:
`SUPPORTED`, `NOT_SUPPORTED`, `NOT_AVAILABLE`, `NOT_CHECKED`. Test D5 asserts
that no other vocabulary (`TRUE`, `ENABLED`, …) appears in the report.

**[FACT]** Every layer also stores its **raw evidence**, not just the verdict:
source leaf, subleaf, register, bit index, the raw register word actually read,
the observed `XCR0`, and the gate flags that were applied
(`struct tc_cap` in `src/capability.inc`).

## 2. The three derivation rules

**[FACT]** These are the only rules; they are printed verbatim by
`--features` and stored in `src/cap_table.asm`.

### R1 — GPR-only: `L3 = L1`, `L2 = NOT_AVAILABLE`

The instruction set touches only general-purpose registers. There is no
architectural state for an OS to enable or withhold, so L2 is **NOT_AVAILABLE**
(nothing to enable) — deliberately not "SUPPORTED", which would imply a check
that never happened.

### R2 — AVX state: `L3 = L1 ∧ OSXSAVE ∧ (XCR0 & 0x6) == 0x6`

A VEX-encoded instruction touching YMM state faults `#UD` unless the OS enabled
both the SSE and AVX state components in `XCR0`. This is a real, testable OS
condition, so L2 carries a concrete value.

**[FACT]** If `OSXSAVE` is 0, `XGETBV` is **not** executed and L2 is
`NOT_AVAILABLE` — the OS state is genuinely unknown, and inventing a value
would be dishonest.

### R3 — XMM with no OS bit: `L3 = L1`, `L2 = NOT_AVAILABLE`

AES-NI operates on XMM registers, but the SSE architectural state (`XCR0`
bit 1) is enabled unconditionally by every OS that runs x86-64 user code, and
AES-NI has no CPUID OS-enable bit of its own. There is therefore no
OS-arbitrated enablement to test.

## 3. The dependency table

**[FACT]** Complete table; `Source` is the exact CPUID location, and every row
is verified by test C1 against the running binary.

| # | Capability | Source | Reg | Bit | Rule | OS req. | Depends on | L2 semantics |
|---|---|---|---|---|---|---|---|---|
| 0 | MMX | `CPUID.00000001` | EDX | 23 | R1 | none | — | NOT_AVAILABLE |
| 1 | SSE | `CPUID.00000001` | EDX | 25 | R1 | none | — | NOT_AVAILABLE |
| 2 | SSE2 | `CPUID.00000001` | EDX | 26 | R1 | none | — | NOT_AVAILABLE |
| 3 | SSE3 | `CPUID.00000001` | ECX | 0 | R1 | none | — | NOT_AVAILABLE |
| 4 | SSSE3 | `CPUID.00000001` | ECX | 9 | R1 | none | — | NOT_AVAILABLE |
| 5 | SSE4.1 | `CPUID.00000001` | ECX | 19 | R1 | none | — | NOT_AVAILABLE |
| 6 | SSE4.2 | `CPUID.00000001` | ECX | 20 | R1 | none | — | NOT_AVAILABLE |
| 7 | AES-NI | `CPUID.00000001` | ECX | 25 | R3 | none | — | NOT_AVAILABLE |
| 8 | POPCNT | `CPUID.00000001` | ECX | 23 | R1 | none | — | NOT_AVAILABLE |
| 9 | AVX | `CPUID.00000001` | ECX | 28 | R2 | XSAVE | — | SUPPORTED / NOT_SUPPORTED |
| 10 | AVX2 | `CPUID.00000007:0` | EBX | 5 | R2 | XSAVE | **AVX** | SUPPORTED / NOT_SUPPORTED |
| 11 | FMA | `CPUID.00000001` | ECX | 12 | R2 | XSAVE | **AVX** | SUPPORTED / NOT_SUPPORTED |
| 12 | BMI1 | `CPUID.00000007:0` | EBX | 3 | R1 | none | — | NOT_AVAILABLE |
| 13 | BMI2 | `CPUID.00000007:0` | EBX | 8 | R1 | none | — | NOT_AVAILABLE |

### Notes that matter

- **[FACT] FMA is sourced from leaf 1, not leaf 7.** CPUID.1:ECX[12] reports the
  FMA *hardware*; FMA usability additionally requires AVX state. Test C3 asserts
  the leaf-1 provenance.
- **[FACT] AVX2 is sourced from leaf 7 subleaf 0 EBX[5].** Test C4 asserts it.
- **[FACT] BMI1/BMI2 carry `OSREQ_NONE` and rule R1**, so no code path can make
  `XCR0` gate them. Tests H1–H4 check this at runtime; test H5 confirms it under
  the OSXSAVE-disabled injected build (gate check G7).
- **[FACT] AVX2 and FMA declare `CR_DEP_ON = CAP_AVX`.** A second pass in
  `tc_cap_build` forces their L3 to `NOT_SUPPORTED` whenever AVX's L3 is not
  `SUPPORTED`, so the table's row order can never affect the outcome. Test E3
  checks the invariant.

## 4. Observed values on the test machine

**[FACT]** Both platforms (Intel i5-14600KF, native Windows 11 x64 and WSL2):

```
MMX..POPCNT (9 caps)   L1 SUPPORTED   L2 NOT_AVAILABLE   L3 SUPPORTED
AVX                    L1 SUPPORTED   L2 SUPPORTED       L3 SUPPORTED
AVX2                   L1 SUPPORTED   L2 SUPPORTED       L3 SUPPORTED
FMA                    L1 SUPPORTED   L2 SUPPORTED       L3 SUPPORTED
BMI1, BMI2             L1 SUPPORTED   L2 NOT_AVAILABLE   L3 SUPPORTED
```

**[FACT]** `XCR0 = 0x7` (bits 0,1,2 set) ⇒ `(XCR0 & 0x6) == 0x6` ⇒ AVX OS
enabled. This is consistent with the AVX family all being usable.

## 5. What the model deliberately does not do

- **[FACT]** No single "CPU score", grade, or tier. The Overview summary prints
  **counts of real detections** (`Hardware support: 14 of 14`,
  `OS enabled state: 3 of 14`, `App usability: 14 of 14`), which summarises
  without replacing the per-capability truth.
- **[FACT]** No capability is ever reported `SUPPORTED` from table order,
  default value, or name matching: every L1 comes from a bit, every L3 is
  derived, and test K4 re-derives all 14 verdicts from the quoted raw words.

## 6. Verification summary

| Check | What it proves | Result |
|---|---|---|
| C1 | all 14 rows cite the documented leaf/register/bit | **PASS** both platforms |
| C3/C4 | FMA ← leaf 1; AVX2 ← leaf 7:0 | **PASS** |
| D1 | 14 three-layer rows present | **PASS** |
| D2/D3 | 11 non-AVX rows have L2 = NOT_AVAILABLE; all 3 AVX rows have a real L2 | **PASS** |
| D4 | no L3 = SUPPORTED without L1 = SUPPORTED | **PASS** |
| D5 | only the four permitted tokens | **PASS** |
| E3 | AVX2/FMA never usable when AVX is not | **PASS** |
| H1–H5 | BMI immune to XCR0 gating, incl. injected build | **PASS** |
| K4 | all 14 L1 verdicts re-derived from quoted raw bits | **PASS** |
