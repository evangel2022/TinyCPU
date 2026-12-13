# TinyCPU — P3 Source Reuse Report

**Task:** TINYCPU-P3-LINUX-MVP-001
**Date:** 2026-12-12
**Scope:** read-only review of the P1 sources performed **before** any P3 change

Marker key: **[FACT]** executed and verified · **[ASSUMPTION]** reasoned but not proven · **[NOT_VERIFIED]** out of scope.

---

## 1. Pre-change file hashes (the baseline)

**[FACT]** Captured before any P3 edit:

| File | Size | SHA256 (pre-P3) |
|---|---|---|
| `src/shared.inc` | 3526 | `98C26363B1ECC5478FB602EE9146E24606D2DB718DCECA5517157989EC05D887` |
| `src/cpuid.asm` | 2380 | `5A614D818C6DA766D964A16277F66E5E86E60F405763156F2E67C82F3F0F84E5` |
| `src/cpu_info.asm` | 8777 | `0170A5FC9F1F1E0167461791DD6CEAC4379DFBF68859772778F209C74D6859AB` |
| `src/features.asm` | 13124 | `6310F19FAC4DDAC1B82344476C164903F4EEB8A3F144D2C7A2482C925889D06E` |
| `src/win_output.asm` | 7886 | `FAC788370D2EE06A76C7BB021C794112102605645719254027AB7E894597CF76` |
| `src/main.asm` | 18193 | `A65088669C6D92D8464D8EE1F3CA7B835E3C0C8A18341712B80D7AB754F0FB7A` |

## 2. Review findings, item by item

### 2.1 CPUID calling convention — [FACT]

`tc_cpuid` reads its arguments from **ECX** (leaf), **EDX** (subleaf) and **R8**
(out pointer). That is the Microsoft x64 register order. All call sites inside
`cpu_info.asm` and `features.asm` set exactly those registers:

```text
mov  ecx, 1 / 7 / 0x80000000 / 0x80000002
xor  edx, edx
lea  r8, [g_cpuid_regs]
call tc_cpuid
```

**[FACT] Conclusion:** `tc_cpuid` is internally consistent. It is never called
from outside the shared core, so the Microsoft convention is a private
implementation detail and needs no change for Linux.

### 2.2 Register save/restore — [FACT]

Audited every push/pop in the shared core:

| Module | Saves | Restores | Verdict |
|---|---|---|---|
| `cpuid.asm` | `rbx` | `rbx` | correct for both ABIs |
| `cpu_info.asm` | `rbp` (frame) | `leave` | self-contained |
| `features.asm` | `rbp`,`rbx`,`rsi`,`rdi` | all four | correct |

**[FACT]** `features.asm` uses RBX/RSI/RDI and saves all three. This matters
because on **System V** RBX/RBP/R12–R15 are callee-saved, while RSI/RDI are
caller-saved. Saving RSI/RDI as well is strictly *more* conservative than
required — it is safe under either ABI.

**[FACT] Conclusion:** the shared core is ABI-safe as written; no changes needed.

### 2.3 Stack alignment — [FACT]

- No `movaps`/`movdqa`/`movntdq` or any 16-byte-aligned stack store appears
  anywhere in `cpuid.asm`, `cpu_info.asm` or `features.asm`.
- `tc_cpuid` pushes RBX internally and never assumes alignment.
- Therefore the detection core is safe at **any** stack alignment.

**[FACT] Conclusion:** no alignment constraint is imposed on the Linux entry
point. `linux_main.asm` still realigns defensively (`and rsp, -16`).

### 2.4 Data structures and memory layout — [FACT]

`shared.inc` defines one flat `tc_state` block (`TC_STATE_SIZE = 200` bytes),
one 16-byte `tc_cpuid_regs` scratch struct, and explicit byte offsets for every
field. All state lives in `.bss` and is zero-filled by the loader on both
platforms.

**[FACT] Conclusion:** the layout is platform-neutral. No pointer width, no
alignment, and no OS-specific field appears in it. Reusable **unchanged**.

### 2.5 Shared-core dependency on Windows APIs — [FACT]

Grepped `cpuid.asm`, `cpu_info.asm`, `features.asm` for `GetStdHandle`,
`WriteFile`, `WriteConsoleW`, `ExitProcess`, `GetConsoleScreenBufferInfo`,
`extern`:

```text
cpu_info.asm  -> extern tc_cpuid            (internal)
features.asm  -> extern tc_cpuid, tc_xgetbv (internal)
cpuid.asm     -> (no externs)
```

**[FACT] Conclusion: zero Windows API dependencies.** The shared core is
genuinely portable. Window-API mentions appear only in **comments** describing
the COFF target, not in code.

### 2.6 Output module ↔ detection module coupling — [FACT]

This was the real coupling problem. `main.asm` (18193 bytes) mixed three
unrelated responsibilities:

1. the PE entry point (`and rsp, -16` + the detection pipeline),
2. the **entire report formatter** (line buffer, decimal/hex formatting,
   all label strings),
3. four direct calls to `tc_win_init` / `tc_win_puts` / `tc_win_flush` /
   `tc_win_exit`.

**[FACT]** The formatter therefore could not be used on Linux without dragging
Win32 calls along. This is why P3 refactored rather than copied.

**[FACT] Refactor applied:**

| Change | Detail |
|---|---|
| New `src/report.asm` | The whole formatter, extracted verbatim in logic, with **zero** OS calls |
| New backend contract | `tc_out_puts`, `tc_out_flush`, `tc_out_exit` |
| `src/main.asm` reduced | 18193 → ~2.2 KB: entry point + platform identity only |
| `win_output.asm` | renamed `tc_win_puts/flush/exit` → `tc_out_puts/flush/exit` |

### 2.7 NASM 3.02 vs 2.14.02 compatibility — [FACT] (one real issue found)

The Windows build uses **NASM 3.02**; Ubuntu 20.04 has **NASM 2.14.02**.

**[FACT]** Linux assembly failed on first attempt:

```text
features.asm:310: error: operation size not specified
features.asm:321: error: operation size not specified
```

**[FACT] Cause:** NASM 3.x infers the operand size of `mov [mem], immediate`
from the context; **NASM 2.14.02 requires an explicit size specifier**. The two
offending lines were:

```nasm
mov     [g_state + TC_F_AVX2_HW], ST_SUPPORTED
mov     [g_state + TC_F_AVX2_HW], ST_NOT_SUPPORTED
```

**[FACT] Fix:** added `dword` to both. Semantics are **identical** — these write
the same 32-bit value to the same offset. The change is strictly a portability
fix and was verified to keep the Windows build passing all 12 P1 tests.

**[FACT]** A full audit of all `src/*.asm` for the same pattern found **only
these two** cases; every other memory-immediate instruction already carried an
explicit `dword`/`word`.

Other constructs checked and found compatible: `%ifdef`/`%ifndef`, `%define`,
`local labels` (`.loop`), `bits 64`, `default rel`, `alignb`, `resb`/`resq`,
`section .text/.data/.bss`. No NASM-3-only mnemonic (e.g. `navail`) is used.

### 2.8 AVX / OSXSAVE / XGETBV execution path — [FACT]

`features.asm` implements, in this exact order:

```nasm
; R1: max basic leaf >= 1 before querying leaf 1
; R2: max basic leaf >= 7 before querying leaf 7
cmp  dword [g_state + TC_OSXSAVE], ST_SUPPORTED   ; R3 gate
jne  .skip_xgetbv
call tc_xgetbv                                     ; only reachable from here
...
.skip_xgetbv:
```

**[FACT]** The `XGETBV` instruction exists in exactly one place
(`tc_xgetbv`), and its only caller is guarded. This is unchanged by P3 and
proven independently on **both** platforms by fault injection (see
`AVX-SAFETY-REPORT.md`).

**[FACT] Conclusion:** the AVX semantics required by the P3 taskbook are
preserved exactly. No change was made to this logic.

## 3. Reuse decision

| Module | Decision | Rationale |
|---|---|---|
| `src/shared.inc` | **Reused, extended** | Added `extern g_platform_line` / `g_env_line` and documented the backend contract. Layout untouched. |
| `src/cpuid.asm` | **Reused unchanged** | No OS dependency; internal convention only. |
| `src/cpu_info.asm` | **Reused unchanged** | No OS dependency; self-contained frames. |
| `src/features.asm` | **Reused, 2-line fix** | Only `dword` size specifiers added for NASM 2.14 portability. AVX logic untouched. |
| `src/main.asm` | **Split** | Formatter moved to `report.asm`; `main.asm` is now the Windows entry point only. |
| `src/win_output.asm` | **Renamed to contract** | `tc_win_*` → `tc_out_*`. Still Windows-only; never staged for Linux. |
| `src/report.asm` | **New (extracted)** | Platform-neutral formatter shared by both builds. |
| `src/linux_output.asm` | **New** | `sys_write`/`sys_exit` backend. |
| `src/linux_main.asm` | **New** | `_start` entry point. |

## 4. Platform separation guarantee — [FACT]

Verified from the artifacts, not from intent:

- The Linux build stages only `shared.inc, cpuid, cpu_info, features, report,
  linux_output, linux_main`. `win_output.asm` and `main.asm` are **never
  copied** into the Linux build tree.
- `nm` on the Linux ELF shows **no** `tc_win_*` symbol and **no** KERNEL32
  reference. Only `tc_out_puts/flush/exit` are present.
- The Windows build links only `cpuid, cpu_info, features, report, win_output,
  main` and imports only `KERNEL32.dll`.

## 5. Hash record of what changed

| File | Pre-P3 SHA256 | Post-P3 SHA256 | Change |
|---|---|---|---|
| `shared.inc` | `98C26363…5D887` | `71202FD6…` (see SHA256SUMS) | +externs, +contract doc |
| `features.asm` | `6310F19F…06E` | `A3F9C3FF…` (see SHA256SUMS) | 2× `dword` specifier |
| `main.asm` | `A6508866…B7A` | rewritten | formatter extracted |
| `win_output.asm` | `FAC78837…F76` | renamed | `tc_win_*` → `tc_out_*` |
| `cpuid.asm` | `5A614D81…84E5` | **unchanged** | none |
| `cpu_info.asm` | `0170A5FC…59AB` | **unchanged** | none |

Authoritative post-change hashes are in `reports/P3/SHA256SUMS.txt`.
