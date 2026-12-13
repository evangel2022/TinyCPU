# TinyCPU — P3 Test Report (Linux)

**Task:** TINYCPU-P3-LINUX-MVP-001
**Artifact:** `dist/linux-x86_64/tinycpu`
**SHA256:** `6639EDFFC191DC8CFAE1E15A8B563B8D26B8EEA5E5D5AD716057A25734A11690`
**Test command:** `bash scripts/test-linux.sh` (inside Ubuntu-20.04 WSL2)
**Exit code:** 0

Marker key: **[FACT]** executed and verified · **[ASSUMPTION]** reasoned ·
**[NOT_VERIFIED]** not executed.

Raw evidence: [`TEST-LOG.txt`](TEST-LOG.txt) · [`RUNTIME-OUTPUT.txt`](RUNTIME-OUTPUT.txt)

---

## 1. Results

**[FACT] 12 of 12 checks PASSED** (T1, T2, T3, T4, T5, T6, T7, T8, T9, T10,
T10b, T11).

| ID | Check | Result |
|---|---|---|
| T1 | Executable starts and exits with code 0 | PASS |
| T2 | All required report lines present | PASS |
| T3 | All status values use the four permitted tokens | PASS |
| T4 | Identity fields match the `/proc/cpuinfo` oracle | PASS |
| T5 | AVX gating identity holds | PASS |
| T6 | Environment labelled WSL2 (not claimed as bare metal) | PASS |
| T7 | ELF64 x86-64, statically linked, entry == `_start` | PASS |
| T8 | No dynamic interpreter (`PT_INTERP`) | PASS |
| T9 | No `DT_NEEDED` shared library | PASS |
| T10 | No undefined (libc) symbols | PASS |
| T10b | Output/exit via Linux syscalls only | PASS |
| T11 | Write failure yields a non-zero exit status | PASS |

**These are real executions.** The program was started as a process; values were
read from its actual stdout, from the actual ELF bytes, and from a live
`strace`. Nothing here is inferred from reading source code.

## 2. Captured runtime output

**[FACT]** Exact stdout (also `RUNTIME-OUTPUT.txt`):

```text
TinyCPU v0.1.0-dev
Platform: Linux x86-64
Execution Environment: WSL2

CPU Vendor: GenuineIntel
CPU Brand: Intel(R) Core(TM) i5-14600KF
Family: 0x00000006 (6)
Model: 0x000000b7 (183)
Stepping: 0x00000001 (1)

CPUID Max Leaf (Basic): 0x0000001c (28)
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

**[FACT] Exit code 0.** The required format from §7 of the taskbook is produced,
including `Platform: Linux x86-64` and `Execution Environment: WSL2`.

## 3. CPUID verification against `index /proc/cpuinfo` (T4)

**[FACT]** TinyCPU's CPUID output was compared against the kernel's own view of
the same processor:

| Field | TinyCPU | `/proc/cpuinfo` | Match |
|---|---|---|---|
| Vendor | `GenuineIntel` | `GenuineIntel` | **[FACT] yes** |
| Brand | `Intel(R) Core(TM) i5-14600KF` | `Intel(R) Core(TM) i5-14600KF` | **[FACT] yes** |
| Family | 6 | 6 | **[FACT] yes** |
| Model | 183 | 183 | **[FACT] yes** |
| Stepping | 1 | 1 | **[FACT] yes** |

**[FACT] Cross-platform consistency.** These values match the Windows P1 build
exactly, and the same detection code (compiled by a different assembler to a
different object format) produced them. That is meaningful evidence that the
shared core is genuinely portable rather than accidentally similar.

### 3.1 An interesting, correctly-handled difference

**[FACT] Max basic leaf differs between platforms on this host:**

| Platform | Max basic CPUID leaf |
|---|---|
| Windows (P1) | `0x00000020` (32) |
| Linux (P3) | `0x0000001c` (28) |

**[ASSUMPTION]** This is expected and correct, not a bug: the WSL2 hypervisor
presents a masked CPUID view to the Linux VM, which differs from what Windows
sees natively. TinyCPU reports what the *current execution environment*
presents — which is exactly why the output carries an explicit environment
label rather than claiming bare-metal results.

**[NOT_VERIFIED]** The precise mask set applied by the WSL2 hypervisor.

## 4. Feature detection

**[FACT]** All 14 mandatory features reported, all with permitted status tokens
(T3 checked 18 status fields). Each detection source is documented in
`src/features.asm`:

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

**[FACT]** Every result slot is pre-initialised to `NOT_CHECKED` before
detection, so no field can default to "supported".

**[NOT_VERIFIED]** The `NOT_AVAILABLE` branches (missing leaf 1 / leaf 7 /
brand-string leaves) were not executed, because this CPU has every leaf the
program needs. They were reviewed by inspection only.

## 5. Write-failure handling (T11)

**[FACT]** With stdout redirected to `/dev/full` (every write returns `ENOSPC`):

```text
$ ./tinycpu > /dev/full
$ echo $?
1
```

The program exits **1**, not 0. The error is therefore observable by a caller
even though the report could not be delivered.

## 6. Taskbook §6 acceptance mapping

### A. ELF acceptance

| Criterion | Status |
|---|---|
| File format is ELF64 | **[FACT] PASS** |
| Machine is AMD x86-64 | **[FACT] PASS** |
| Entry point is `_start` | **[FACT] PASS** (numerically verified) |
| Runs on Ubuntu-20.04 WSL2 | **[FACT] PASS** |
| Program exits normally | **[FACT] PASS** (code 0) |
| No dynamic interpreter | **[FACT] PASS** |
| No dynamic library dependency | **[FACT] PASS** |

### B. No-libc acceptance

| Criterion | Status |
|---|---|
| No libc | **[FACT] PASS** (no dynamic section, no undefined symbols) |
| No glibc | **[FACT] PASS** |
| No C Runtime | **[FACT] PASS** |
| No dynamic linker | **[FACT] PASS** (no `PT_INTERP`) |
| Output/exit via syscalls only | **[FACT] PASS** (strace: `write`, `exit_group`) |
| Checked the final ELF, not just source | **[FACT] PASS** |

### C. CPUID acceptance

| Criterion | Status |
|---|---|
| Vendor ID correct | **[FACT] PASS** |
| Brand String correct | **[FACT] PASS** |
| Family/Model/Stepping correct | **[FACT] PASS** |
| CPUID max leaf detection correct | **[FACT] PASS** |
| All specified instruction sets have explicit status | **[FACT] PASS** |
| Unsupported leaves are not misread as success | **[ASSUMPTION] correct by construction** — not runtime-exercised on this CPU |

### D. AVX safety acceptance

**[FACT] PASS** — see [`AVX-SAFETY-REPORT.md`](AVX-SAFETY-REPORT.md): separate
fault-injected build, 9/9 checks, control-flow proof.

### E. Windows regression

**[FACT] PASS** — see [`WINDOWS-REGRESSION-REPORT.md`](WINDOWS-REGRESSION-REPORT.md).

## 7. What was NOT verified

| Item | Marker |
|---|---|
| `NOT_AVAILABLE` runtime paths on a CPU lacking leaves | **[NOT_VERIFIED]** |
| `EINTR` retry path (forced mid-write signal) | **[NOT_VERIFIED]** |
| Behaviour with stdout closed at startup | **[NOT_VERIFIED]** |
| `SIGPIPE` reader-dies-early scenario | **[NOT_VERIFIED]** |
| Execution on bare-metal Linux or other distributions | **[NOT_VERIFIED]** |
| Execution on AMD CPUs / CPUs without AVX2 | **[NOT_VERIFIED]** |
| JSON output | **[NOT_VERIFIED]** — explicitly out of P3 scope |
| AVX-512, cache topology, frequency analysis | **[NOT_VERIFIED]** — explicitly out of P3 scope |
