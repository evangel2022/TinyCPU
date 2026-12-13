# TinyCPU — P1 Test Report

**Task:** TINYCPU-P1-WINDOWS-MVP-001
**Date:** 2026-12-12
**Artifact under test:** `dist\tinycpu.exe`
**SHA256:** `4038D8EE08939F7B36378987F4AAEBAA70ADE4CD4FF85C514B01DAF492DAF234`
**Test command:** `pwsh -File scripts\test.ps1`
**Exit code:** 0

Marker key: **[FACT]** executed and verified · **[ASSUMPTION]** not verified ·
**[NOT_VERIFIED]** out of scope this stage.

Raw evidence:

- [`TEST-LOG.txt`](TEST-LOG.txt) — full console transcript
- [`TEST-RESULTS.json`](TEST-RESULTS.json) — machine-readable results
- [`RUNTIME-OUTPUT.txt`](RUNTIME-OUTPUT.txt) — exact program output

---

## 1. Results summary

**[FACT] 12 of 12 checks PASSED.**

| ID | Check | Result |
|---|---|---|
| T1 | Program executes and exits with code 0 | PASS |
| T2 | All required report lines present | PASS |
| T3 | All status values use the four permitted tokens | PASS |
| T4 | Identity fields match independent oracle | PASS |
| T5 | AVX gating identity holds | PASS |
| T5b | AVX state not fabricated when OSXSAVE unset | PASS |
| T6 | CPUID leaf-availability gating respected | PASS |
| T7 | Artifact is a valid PE32+ x64 console image | PASS |
| T8 | No C Runtime imports | PASS |
| T8b | No delay-loaded modules | PASS |
| T9 | AVX `XGETBV` safety gate proven by fault injection | PASS |
| T10 | Release binary not built with the fault-injection define | PASS |

**These are real executions.** The program was started as a process; every
value below was read from its actual stdout and from the actual bytes of the
PE file. No result was inferred from reading source code alone.

## 2. Captured program output

**[FACT]** Exact stdout of `dist\tinycpu.exe` (also in `RUNTIME-OUTPUT.txt`,
653 bytes, verified to contain zero NUL bytes):

```text
TinyCPU v0.1.0-dev
Platform: Windows x86-64

CPU Vendor: GenuineIntel
CPU Brand: Intel(R) Core(TM) i5-14600KF
Family: 0x00000006 (6)
Model: 0x000000b7 (183)
Stepping: 0x00000001 (1)

CPUID Max Leaf (Basic): 0x00000020 (32)
CPUID Max Leaf (Extended): 0x80000008 (2147483656)

Instruction Set:
MMX: SUPPORTED
SSE: SUPPORTED
SSE2: SUPPORTED
SSE3: SUPPORTED
SSSE3: SUPPORTED
SSE4.1: SUPPORTED
SSE4.2: SUPPORTED
AES-NI: SUPPORTED
POPCNT: SUPPORTED
AVX Hardware: SUPPORTED
OSXSAVE: SUPPORTED
AVX OS Enabled: SUPPORTED
AVX Usable: SUPPORTED
AVX2 Hardware: SUPPORTED
AVX2: SUPPORTED
FMA: SUPPORTED
BMI1: SUPPORTED
BMI2: SUPPORTED
```

**[FACT]** Exit code 0 in three separate execution modes:

| Mode | How | Exit code | Output clean |
|---|---|---|---|
| Console | real `conhost` window, `WriteConsoleW` (UTF-16) path | 0 | yes |
| Redirected file | `cmd /c ... > file` , `WriteFile` (UTF-8) path | 0 | yes, zero NUL bytes |
| PowerShell capture | `& $exe` pipe, `WriteFile` path | 0 | yes |

## 3. Identity decoding verification (T4)

**[FACT]** TinyCPU was compared against `tests\cpuid_oracle.py`, an
independently written reader of the same machine data. This catches decoding
bugs that a self-consistent but wrong implementation would hide — notably the
EBX/EDX/ECX byte order of the vendor string, the FMS bit slicing, and the
ordering of the brand-string leaves.

Oracle output:

```json
{
  "machine": "AMD64",
  "processor_identifier": "Intel64 Family 6 Model 183 Stepping 1, GenuineIntel",
  "processor_name_string": "Intel(R) Core(TM) i5-14600KF"
}
```

Comparison:

| Field | TinyCPU | Oracle | Match |
|---|---|---|---|
| CPU Vendor | `GenuineIntel` | contained in identifier | **[FACT] yes** |
| CPU Brand | `Intel(R) Core(TM) i5-14600KF` | `Intel(R) Core(TM) i5-14600KF` | **[FACT] yes** |
| Family | 6 | 6 | **[FACT] yes** |
| Model | 183 | 183 | **[FACT] yes** |
| Stepping | 1 | 1 | **[FACT] yes** |

Model 183 (0xB7) with base family 6 correctly triggers the extended-model
path (`(ext_model << 4) | base_model`), so this is not a trivially-passing
case. **[FACT]**

## 4. CPUID leaf availability gating (T6)

**[FACT]** The program reports `Max Basic Leaf = 0x20 (32)` and
`Max Extended Leaf = 0x80000008`. The test independently checked:

- `0x80000008 >= 0x80000004` → brand string **must** be present → it is. PASS
- `0x20 >= 7` → leaf-7 features may be queried → AVX2/BMI1/BMI2 answered. PASS

**[ASSUMPTION]** On this host every leaf the program needs is present, so the
*unavailable-leaf* branches (`NOT_AVAILABLE` paths in `cpu_info.asm` and
`features.asm`) were **not executed at runtime** on this machine. They were
reviewed by code inspection only, plus the fault-injection harness in §6 which
exercises the adjacent gating logic. Testing the true `NOT_AVAILABLE` paths
requires a CPU lacking those leaves, which was not available.

## 5. Feature detection verification

**[FACT]** All 14 mandatory features were detected and every one used a
permitted status token (T3, 16 status fields checked).

Source bits implemented, each explicitly annotated in `src/features.asm`:

| Feature | Source | Reported |
|---|---|---|
| MMX | CPUID.1:EDX[23] | `SUPPORTED` |
| SSE | CPUID.1:EDX[25] | `SUPPORTED` |
| SSE2 | CPUID.1:EDX[26] | `SUPPORTED` |
| SSE3 | CPUID.1:ECX[0] | `SUPPORTED` |
| SSSE3 | CPUID.1:ECX[9] | `SUPPORTED` |
| SSE4.1 | CPUID.1:ECX[19] | `SUPPORTED` |
| SSE4.2 | CPUID.1:ECX[20] | `SUPPORTED` |
| AES-NI | CPUID.1:ECX[25] | `SUPPORTED` |
| POPCNT | CPUID.1:ECX[23] | `SUPPORTED` |
| AVX (hardware) | CPUID.1:ECX[28] | `SUPPORTED` |
| AVX2 (hardware) | CPUID.7:0:EBX[5] | `SUPPORTED` |
| FMA | CPUID.1:ECX[12] | `SUPPORTED` |
| BMI1 | CPUID.7:0:EBX[3] | `SUPPORTED` |
| BMI2 | CPUID.7:0:EBX[8] | `SUPPORTED` |

**[ASSUMPTION]** These results match the expected capabilities of an Intel
Core i5-14600KF (Raptor Lake-S), but no second hardware reference tool was
available to independently confirm the individual feature *bits* on this
machine. The identity fields were independently confirmed (§3); the feature
bits are confirmed only by internal consistency (§6) and by conformance with
the documented CPU model.

## 6. AVX detection and XGETBV safety (T5, T5b, T9, T10)

### 6.1 Required logic, as implemented

```text
AVX_HARDWARE   = CPUID.1:ECX[28] == 1
OSXSAVE        = CPUID.1:ECX[27] == 1
XGETBV         exec  <- ONLY if OSXSAVE == 1
AVX_OS_ENABLED = (XCR0 & 0x6) == 0x6
AVX_USABLE     = AVX_HARDWARE AND OSXSAVE AND AVX_OS_ENABLED
```

**[FACT] The forbidden formula was not used.** `AVX_HARDWARE` is read from
ECX[28] alone and reported on its own line; OS enablement is an independent
value. The taskbook's forbidden identity `(ECX[28] & ~ECX[27]) == 1` appears
nowhere in the source.

**[FACT] T5** verified the identity holds on the live output:
`HW=SUPPORTED, OSXSAVE=SUPPORTED, OS_EN=SUPPORTED → USABLE=SUPPORTED`, which
matches the expected value computed independently by the test.

### 6.2 Fault-injection proof (T9) — the decisive evidence

**[FACT]** Source inspection is not evidence, so `tests\avx_safety_gate.ps1`
builds a **separate** binary with `-DTC_TEST_FORCE_NO_OSXSAVE`, which forces
the recorded OSXSAVE result to `NOT_SUPPORTED` on a CPU that genuinely supports
it. If the guard were wrong, `XGETBV` would execute and the process would die.
The injected variant instead produced:

```text
AVX Hardware: SUPPORTED
OSXSAVE: NOT_SUPPORTED
AVX OS Enabled: NOT_AVAILABLE
AVX Usable: NOT_SUPPORTED
AVX2 Hardware: SUPPORTED
AVX2: NOT_SUPPORTED
FMA: NOT_SUPPORTED
BMI1: SUPPORTED
BMI2: SUPPORTED
```

Exit code 0, full report emitted.

Checks G1–G8 all passed:

| ID | Check | Result |
|---|---|---|
| G1 | Process survived with injected OSXSAVE=NOT_SUPPORTED | PASS |
| G2 | Full report still emitted | PASS |
| G3 | `AVX OS Enabled = NOT_AVAILABLE` (XGETBV not consulted) | PASS |
| G4 | `AVX Usable = NOT_SUPPORTED` despite hardware support | PASS |
| G5 | AVX2 degrades to `NOT_SUPPORTED` | PASS |
| G6 | FMA degrades to `NOT_SUPPORTED` | PASS |
| G7 | BMI1/BMI2 unaffected (GPR features have no XCR0 gate) | PASS |
| G8 | XGETBV reachable only through an OSXSAVE-guarded call | PASS |

**[FACT] G8 — instruction-level proof.** The image was disassembled with
`ndisasm`, and symbol offsets were taken from the linker map. There is exactly
**one** `XGETBV` in the program, inside the wrapper:

```text
tc_xgetbv (wrapper)      : .text+0x18
  ... wrapper body ...
  .text+0x1a  xgetbv

call site and its guard:
  .text+0x5ab  cmp  dword [OSXSAVE], 1
  .text+0x5b2  jnz  0x614          <- skips the call entirely
  .text+0x5b4  call 0x18           <- reaches XGETBV only when OSXSAVE == 1
  .text+0x614  skip_xgetbv target  (sets NOT_AVAILABLE / NOT_SUPPORTED)
```

The single call to the wrapper sits immediately behind a conditional branch
that jumps past it. There is no other path to `XGETBV`. **[FACT]**

### 6.3 Release binary not contaminated (T10)

**[FACT]** The release artifact still reports `OSXSAVE: SUPPORTED` on this
OSXSAVE-capable host, which proves the fault-injection symbol did not leak into
`dist\tinycpu.exe`. The injected binary is quarantined at
`dist\selftest\tinycpu_noosxsave.exe` and is a test artifact only.

## 7. Behaviour under redirected output

**[FACT]** An early build emitted NUL-interleaved text when redirected (see
`BUILD-REPORT.md` §6.3). After the fix:

- `reports\P1\RUNTIME-OUTPUT.txt` is 653 bytes and contains **zero** NUL bytes.
- The file is valid UTF-8.
- Console mode still renders correctly through `WriteConsoleW`.

## 8. What was NOT verified

| Item | Why | Marker |
|---|---|---|
| `NOT_AVAILABLE` runtime paths for a CPU lacking leaf 1 / leaf 7 / brand-string leaves | Requires hardware without those leaves; unavailable | **[NOT_VERIFIED]** |
| Individual feature bits cross-checked by an independent CPUID tool | No `coreinfo` / CPU-Z / CPUID utility installed; installing one is out of scope | **[NOT_VERIFIED]** |
| AVX-512 | Explicitly out of v0.1.0 scope | **[NOT_VERIFIED]** |
| Behaviour on an AMD CPU, or on a CPU without AVX2/FMA | Different vendor/feature combinations untested | **[NOT_VERIFIED]** |
| Behaviour on Windows versions other than 11 build 26300 | Not exercised | **[NOT_VERIFIED]** |
| Linux build and runtime | Out of scope for P1 | **[NOT_VERIFIED]** |
| Conformance against a formal JSON schema | Text output only at this stage | **[NOT_VERIFIED]** |

## 9. Test assets used

| File | Role |
|---|---|
| `scripts\test.ps1` | one-click verification, drives all checks above |
| `scripts\peinfo.ps1` | read-only PE header and import-table parser |
| `tests\cpuid_oracle.py` | independent identity oracle — **test driver only, not a product dependency** |
| `tests\avx_safety_gate.ps1` | fault-injection build + disassembly proof of the XGETBV guard |

**[FACT]** Python is used only by the test driver. The product itself is pure
assembly: `dist\tinycpu.exe` imports neither the Python runtime nor the C
runtime (see `PE-IMPORT-REPORT.txt`).
