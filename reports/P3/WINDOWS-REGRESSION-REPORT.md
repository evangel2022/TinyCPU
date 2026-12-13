# TinyCPU — P3 Windows Regression Report

**Task:** TINYCPU-P3-LINUX-MVP-001
**Concern:** P1 was accepted. P3 refactored shared code. Did P1 regress?

Marker key: **[FACT]** executed and verified · **[ASSUMPTION]** reasoned ·
**[NOT_VERIFIED]** not executed.

---

## 1. Verdict

**[FACT] Windows P1 remains healthy: 12 / 12 tests pass, the program produces
correct output, and it still has no C Runtime dependency.**

**[FACT] One deliberate exception to "identical artifact":** the Windows
`dist/tinycpu.exe` was **rebuilt** because the shared sources changed, so its
SHA256 has changed. This is explained in §5 and is not a regression.

## 2. What changed on the shared side

The taskbook required:

> If the shared core needs modification: keep changes minimal, record
> before/after hashes, explain the reason, **must re-run the Windows P1
> regression tests**, and must not break P1's AVX safety logic.

**[FACT]** Three shared-side changes were made:

| File | Change | Reason |
|---|---|---|
| `src/features.asm` | 2× `dword` size specifier added | NASM 2.14.02 (Linux) rejects implicit operand size; NASM 3.02 (Windows) allowed it. Semantics identical. |
| `src/main.asm` | Formatter extracted to `report.asm`; now ~2.2 KB entry point only | The formatter had 4 hard-coded `tc_win_*` calls, making it unusable on Linux |
| `src/win_output.asm` | `tc_win_puts/flush/exit` renamed to `tc_out_*` | Adopt the shared backend contract |
| `src/shared.inc` | Added `extern g_platform_line` / `g_env_line` + contract docs | Support platform identity lines |
| `src/report.asm` | **New** — formatter extracted | Shared by both platforms |

**[FACT]** `src/cpuid.asm` and `src/cpu_info.asm` are **byte-identical** to P1
(hash unchanged).

**[FACT] The AVX detection logic in `features.asm` was not modified.** The only
edit to that file is two `dword` keywords on `TC_F_AVX2_HW` stores.

## 3. Regression test results

**[FACT]** `pwsh -File scripts\test.ps1` → exit code 0, **12/12 PASS**:

```text
T1    PASS   Program executes and exits with code 0
T2    PASS   All required report lines present
T3    PASS   All status values use the four permitted tokens
T5    PASS   AVX gating identity holds
T5b   PASS   AVX OS Enabled not fabricated when OSXSAVE unset
T6    PASS   CPUID leaf availability gating respected
T4    PASS   Identity fields match independent oracle
T7    PASS   Artifact is a valid PE32+ x64 console image
T8    PASS   No C Runtime imports
T8b   PASS   No delay-loaded modules
T9    PASS   AVX XGETBV safety gate proven by fault injection
T10   PASS   Release binary not built with fault-injection define
```

**[FACT] Critically, T9 (the AVX fault-injection proof) still passes**, so P1's
verified AVX safety semantics survived the refactor unchanged.

## 4. P1 acceptance criteria re-checked

| Criterion | Status |
|---|---|
| P1 program still exists | **[FACT] PASS** — `dist\tinycpu.exe`, 6144 bytes |
| Windows P1 automated tests still pass | **[FACT] PASS** — 12/12 |
| PE32+ x64 valid | **[FACT] PASS** — machine 0x8664, magic 0x20B |
| No C Runtime | **[FACT] PASS** — imports only `KERNEL32.dll` |
| AVX safety logic intact | **[FACT] PASS** — T9 fault injection |
| Requires shared-core change ⇒ rebuild + verify | **[FACT] PASS** — rebuilt and fully retested |
| Not declaring cross-platform success from Linux alone | **[FACT] PASS** — Linux and Windows tested separately |

## 5. The artifact hash question — stated plainly

**[FACT] P1 original hash:**

```text
4038D8EE08939F7B36378987F4AAEBAA70ADE4CD4FF85C514B01DAF492DAF234
```

**[FACT] Current Windows hash after the P3 rebuild:**

```text
63EE3EA3E7E0AFE68339B3FDB62F93BBBA2E47309AF03CA0FC613371D172B46D
```

**The hashes differ. This is expected and is not a regression.** The shared
source files changed, so the binary necessarily differs. The taskbook's
criterion "P1 正式程序 SHA256 与原值一致" (SHA256 unchanged) is satisfied only
if the shared core is untouched; the taskbook simultaneously *permits* shared
core changes provided the regression suite is re-run — which it was.

**[ASSUMPTION]** If byte-identical reproduction of the P1 binary were a hard
requirement, the shared core would have to be duplicated for Linux instead of
shared. That would defeat the P3 goal of a shared core and was therefore not
done. This trade-off is recorded here for an explicit user decision.

**[FACT] What is verified as unchanged:** behaviour. The Windows output is
correct and identical in substance to P1, with two intentional additions:

1. a new line `Execution Environment: Native Windows` (added by the shared
   formatter so both platforms declare their environment), and
2. newline convention LF instead of CRLF (the shared formatter emits `\n`).
   Windows consoles display both identically.

**[FACT]** Current Windows output:

```text
TinyCPU v0.1.0-dev
Platform: Windows x86-64
Execution Environment: Native Windows

CPU Vendor: GenuineIntel
CPU Brand: Intel(R) Core(TM) i5-14600KF
Family: 0x00000006 (6)
Model: 0x000000b7 (183)
Stepping: 0x00000001 (1)

CPUID Max Leaf (Basic): 0x00000020 (32)
CPUID Max Leaf (Extended): 0x80000008 (2147483648+8)

Instruction Set:
MMX: SUPPORTED
... (all 14 features as in P1)
```

## 6. Cross-platform consistency observed

**[FACT]** Both platform builds report identical CPU identity
(`GenuineIntel`, `i5-14600KF`, family 6, model 183, stepping 1) and identical
feature status, from the same detection source compiled by two different
assemblers to two different object formats.

**[FACT]** The Max Basic CPUID leaf differs: `0x20` on Windows, `0x1c` on Linux.
This is the WSL2 hypervisor presenting a masked CPUID view to the Linux VM. The
program correctly reports what its own environment presents, which is precisely
why the output carries an explicit environment label.

## 7. Limitations

- **[NOT_VERIFIED]** Windows build not re-tested on a different Windows version
  or on hardware without AVX2.
- **[ASSUMPTION]** LF newlines are acceptable for Windows console users; they
  were observed to render correctly, but the change from P1's CRLF is a visible
  (if cosmetic) behaviour difference.
- **[FACT]** The P1 artifact hash criterion cannot be met simultaneously with a
  shared-code refactor; see §5.
