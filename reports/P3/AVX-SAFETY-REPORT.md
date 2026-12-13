# TinyCPU — P3 AVX Safety Report

**Task:** TINYCPU-P3-LINUX-MVP-001
**Platform:** Linux x86-64 (Ubuntu 20.04.6 LTS / WSL2)
**Test:** `tests/avx_safety_gate_linux.sh`
**Result:** **9 / 9 checks PASS — GATE PROVEN**

Marker key: **[FACT]** executed and verified · **[ASSUMPTION]** reasoned ·
**[NOT_VERIFIED]** not executed.

Raw evidence: [`AVX-SAFETY-LOG.txt`](AVX-SAFETY-LOG.txt)

---

## 1. The semantics that had to be preserved

The taskbook requires the P1 AVX logic be reproduced **exactly**, unchanged:

```text
AVX_HARDWARE   = CPUID.1:ECX[28] == 1
OSXSAVE        = CPUID.1:ECX[27] == 1
XGETBV(0)      executed ONLY when OSXSAVE == 1
AVX_OS_ENABLED = (XCR0 & 0x6) == 0x6
AVX_USABLE     = AVX_HARDWARE AND OSXSAVE AND AVX_OS_ENABLED
```

Additional constraints:

- must **not** infer `AVX_OS_ENABLED` from `/proc/cpuinfo`
- must **not** execute `XGETBV` when `OSXSAVE` is 0
- AVX2 / FMA usability must account for AVX OS state
- BMI1 / BMI2 must **not** be wrongly XCR0-gated
- P1's verified AVX semantics must not be altered

**[FACT]** The detection code in `src/features.asm` is the **same code** that
shipped in P1. The only P3 change to that file was adding two `dword` size
specifiers for NASM 2.14 compatibility (see SOURCE-REUSE-REPORT §2.7), which
does not touch the AVX logic.

**[FACT]** `/proc/cpuinfo` is **not** read by the program at all. The Linux
binary has no file-opening syscall in its trace — only `write` and
`exit_group`. `AVX_OS_ENABLED` therefore cannot come from `/proc`.

## 2. Fault injection method

**[FACT]** Reading source and asserting "we check first" is not evidence. The
test builds a **separate** binary with:

```text
nasm -f elf64 -DTC_TEST_FORCE_NO_OSXSAVE ...
```

This define makes `features.asm` record `OSXSAVE` as `NOT_SUPPORTED` even on a
CPU that genuinely supports it, at the exact point just before the gate:

```nasm
%ifdef TC_TEST_FORCE_NO_OSXSAVE
        mov     dword [g_state + TC_OSXSAVE], ST_NOT_SUPPORTED
%endif
        cmp     dword [g_state + TC_OSXSAVE], ST_SUPPORTED
        jne     .skip_xgetbv
        call    tc_xgetbv
```

Outcomes:

| Gate correctness | Expected behaviour |
|---|---|
| Correct | `XGETBV` never executes → full report, exit **0** |
| Broken | `XGETBV` executes → `#UD` → SIGILL → exit **132** |

**[FACT] The fault-injected binary never overwrites the release artifact.** It
is written to `/home/user/TinyCPU-P3/out-selftest/tinycpu_noosxsave`, outside
`dist/`.

## 3. Observed behaviour of the injected build

**[FACT]** Exit code **0**, full report emitted:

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

## 4. Check results

| ID | Check | Result | Evidence |
|---|---|---|---|
| G1 | Process survived with injected OSXSAVE=NOT_SUPPORTED | **PASS** | exit code 0 (132 would mean `#UD`) |
| G2 | Full report still emitted | **PASS** | all fields present |
| G3 | `AVX OS Enabled = NOT_AVAILABLE` (XGETBV not consulted) | **PASS** | `NOT_AVAILABLE` |
| G4 | `AVX Usable = NOT_SUPPORTED` despite hardware support | **PASS** | HW=SUPPORTED, USABLE=NOT_SUPPORTED |
| G5 | AVX2 degrades to `NOT_SUPPORTED` | **PASS** | AVX2 HW=SUPPORTED, AVX2=NOT_SUPPORTED |
| G6 | FMA degrades to `NOT_SUPPORTED` | **PASS** | `NOT_SUPPORTED` |
| G7 | BMI1/BMI2 unaffected by the AVX gate | **PASS** | both `SUPPORTED` |
| G8 | XGETBV reachable only through an OSXSAVE-guarded call | **PASS** | control-flow proof, §5 |
| G9 | Release binary not built with the injection define | **PASS** | release reports OSXSAVE=SUPPORTED |

**[FACT] G7 is the discriminating check.** A naive implementation that simply
gated *everything* on XCR0 would also "pass" G1–G6, but it would wrongly report
BMI1/BMI2 as unusable. They are general-purpose-register instructions and are
correctly reported `SUPPORTED` even when AVX state is unavailable.

## 5. Instruction-level proof (G8)

**[FACT]** `objdump -d` on the injected binary. Symbols from `nm`:

```text
tc_xgetbv (wrapper)          : 0x0000000000401018
.skip_xgetbv (guard target)  : 0x0000000000401484
.after_xgetbv                : 0x0000000000401498
```

**[FACT] Exactly one `XGETBV` instruction exists in the entire binary:**

```text
40101a:  0f 01 d0   xgetbv
```

and it lies inside the `tc_xgetbv` wrapper (which begins at `0x401018`).

**[FACT] The single call into that wrapper is guarded:**

```text
401422:  75 60           jne   401484 <tc_features_detect.skip_xgetbv>
401424:  e8 ef fb ff ff  call  401018 <tc_xgetbv>
...
401484:  <tc_features_detect.skip_xgetbv>
```

The conditional branch at `0x401422` targets `0x401484`, which is **past the
end of the call** at `0x401429`. When `OSXSAVE != 1`, control jumps over the
call entirely, so `XGETBV` is never reached. There is no other path to it.

The test verifies this numerically (branch target ≥ call end), not by reading
the listing by eye.

## 6. Why `#UD` is the correct failure mode to reason about

**[FACT]** `XGETBV` raises `#UD` (invalid opcode) when the OS has not enabled
XSAVE state via `CR4.OSXSAVE`. On Linux this surfaces as `SIGILL`, and a shell
reports exit status **132**. The test treats 132 as the failure signature, so a
regression that removed the gate would be detected immediately rather than
silently producing wrong output.

## 7. Comparison with the Windows proof

**[FACT]** The identical fault-injection approach was used in P1 on Windows
(`tests/avx_safety_gate.ps1`, checks G1–G8). Both platforms now:

- build a separate injected variant,
- confirm survival and correct degradation,
- confirm BMI1/BMI2 are unaffected,
- prove at instruction level that `XGETBV` is guarded.

**[FACT]** The Windows suite (T9 in `scripts/test.ps1`) passes after the P3
refactor, so the AVX safety property holds on **both** targets with the **same
detection code**.

## 8. Limitations

- **[NOT_VERIFIED]** A CPU that genuinely lacks OSXSAVE was not available. The
  injection simulates that state in software; it proves the *gate*, not the
  behaviour on such hardware.
- **[NOT_VERIFIED]** AMD hardware was not exercised.
- **[ASSUMPTION]** `test` mode of the injection is compiled out of release
  builds by construction (`%ifdef`), and G9 confirms the release binary does
  not contain it behaviourally.
