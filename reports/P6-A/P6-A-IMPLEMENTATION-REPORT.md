# TinyCPU P6-A — Implementation Report

**Stage:** P6-A · **Baseline:** P5.2 (PASS) · **Date:** 2026-12-12
**Scope:** Environment identity detection + rule integrity. Nothing else.

Markers: **FACT** executed/verified · **INFERENCE** derived · **ASSUMPTION** reasoned · **NOT_VERIFIED** not established.

---

## 1. What P6-A fixes

| # | Defect found in P6.0 audit | Severity | P6-A result |
|---|---|---|---|
| **D1** | OS version hardcoded (`"Windows 11 x64"`, `"Ubuntu 20.04.6 LTS"`) | **HIGH** | **[FACT] Fixed** — detected at runtime |
| **D2** | Virtualization hardcoded (`"Physical host (no hypervisor-detectable guest)"`) | **HIGH** | **[FACT] Fixed** — CPUID probe, three-state vocabulary |
| **D3** | `L2R_UNSET` could survive silently | MEDIUM | **[FACT] Fixed** — integrity sweep + test |
| **D4** | Unknown rule id fell through to `RULE_BIT_ONLY` | MEDIUM | **[FACT] Fixed** — explicit dispatch + rejection, proven by injection |

**[FACT] D2 was the most serious:** on any Windows guest VM the product asserted a physical host. That is a false factual claim in a tool whose stated purpose is to give the evidence for every judgement.

---

## 2. Environment identification

### 2.1 Windows

**[FACT] Measured output on this host:**

```text
  OS (detected) : Windows 11 (build 26300)
  Kernel/build:  NT 10.0.26300
  Virtualisation: Hypervisor present (CPUID.1:ECX[31]=1)
```

**[FACT] API choice — measured, not assumed.** `GetVersionExW` (KERNEL32) returns **6.2** for this binary, because it is deliberately CRT-free and carries no embedded manifest ("version lying"). This was confirmed by direct experiment before choosing. `RtlGetVersion` (ntdll) returns the true `10.0.26300`, so that is what the module uses.

**[FACT] Dependency scope preserved:** `ntdll.dll` is **not** in the import table — it is resolved with `GetModuleHandleW` + `GetProcAddress` (both KERNEL32). Verified: dependencies = `KERNEL32.dll` only; `ntdll` reported **absent** from imports.

**[FACT] MEASURED vs INFERRED is explicit in the design:**
- major/minor/build — **MEASURED** from `RtlGetVersion`
- "Windows 11" vs "Windows 10" — **INFERRED**, since both report 10.0 and differ only by build ≥ 22000. The build number is printed beside the name so the inference is checkable.
- **Not done:** no architecture inference from process bitness.

**[FACT] Failure handling:** unreachable `RtlGetVersion` → `NOT_DETECTED`; implausible values (major < 5 or build < 1000) → `UNKNOWN` rather than printed.

### 2.2 Linux

**[FACT] Measured output on this host:**

```text
  OS (detected) : Ubuntu 20.04.6 LTS
  Kernel/build:  6.18.58.1-microsoft-standard-WSL2
  Virtualisation: Hypervisor present (CPUID.1:ECX[31]=1)
```

**[FACT]** Distribution identity comes from `/etc/os-release` `PRETTY_NAME` (falling back to `NAME`), read with `open`/`read`/`close` syscalls — **no libc**. Kernel release comes from `uname(2)`.
**[FACT]** If `/etc/os-release` is missing or unreadable → `NOT_DETECTED`; the string "Ubuntu" is never assumed.
**[FACT]** A WSL kernel string is **not** treated as a distribution identity; it appears on the Kernel/build line only.
**[FACT]** Running on Linux never implies bare metal — virtualization comes only from CPUID.

### 2.3 Virtualization — the three-state contract

**[FACT] Ordered safety gate** (same discipline as the OSXSAVE/XGETBV gate):
1. leaf 1 read only if declared max basic ≥ 1
2. `CPUID.1:ECX[31]` (hypervisor-present) tested
3. **leaf `0x40000000` read only when that bit is 1**
4. returned `0x40000000:EAX` sanity-checked (must be ≥ 0x40000000)
5. EBX/ECX/EDX must not be all-zero and EBX must be four printable ASCII chars

| Result | Meaning | Marker |
|---|---|---|
| `DETECTED` | hypervisor bit set and signature usable | **FACT** |
| `NOT_DETECTED` | bit clear — **"no signal", NOT "bare metal"** | **FACT** |
| `UNKNOWN` | probe could not run, or signature unusable | **FACT** |

**[FACT] The old string is gone from both the binary and the code.** Verified statically: `"Physical host"` no longer appears in `main.asm` code (only in the comment explaining its removal) and no longer appears in the Windows binary.

**[FACT] Observable on this host:** WSL2 correctly reports `Hypervisor present`. Windows host also reports `Hypervisor present` — consistent with the P6.0 audit finding that this Windows install runs under a hypervisor.

---

## 3. Rule integrity

### 3.1 `L2R_UNSET` sweep

**[FACT]** `tc_cap_build` now performs a final pass over all `CAP_COUNT` records counting any whose `CAP_L2_REASON` is still `L2R_UNSET`, storing the count in `g_cap_unset_count`. A healthy run leaves it **0**; a capability added without a rule branch leaves it non-zero and the tests fail.

**[FACT] Evidence:** test **D2** asserts no capability row reports `UNSET`; 14/14 rows carry a concrete reason.

### 3.2 Unknown rule rejection

**[FACT] The P5.2 defect:** the dispatch chain ended with a bare `jmp .rule_bit_only`, so *any* unrecognised rule id silently became the most permissive verdict in the model ("no OS gate").

**[FACT] P6-A:** dispatch compares **all four** rules explicitly; a fifth outward branch to `.rule_unknown` refuses to derive, sets `CAPF_RULE_UNKNOWN`, raises `g_cap_rule_errors`, and **deliberately leaves `L2_REASON = L2R_UNSET`** so the integrity sweep also fails.

**[FACT] Proven by fault injection, not inspection.** A variant was compiled with the MMX row's rule id replaced by `777`:
- **E1** the injected build compiles
- **E2** the MMX row does **not** read as `NO_OS_GATE` — the unknown rule is not mistaken for `RULE_BIT_ONLY`
- **E3** the process survives with exit code 0 (refusal is clean, not a crash)

**[FACT] The four P5.2 rule semantics are untouched:** `RULE_AVX_STATE`, `RULE_MMX_OSSTATE`, `RULE_XMM_OSSTATE`, `RULE_BIT_ONLY` are unchanged, and `features.asm` was not modified.

---

## 4. Compatibility

| Requirement | Result | Marker |
|---|---|---|
| Windows x64 / Linux x86-64, NASM | preserved | **FACT** |
| No CRT / libc dependency | KERNEL32 only; static ELF64, 0 INTERP, 0 undef | **FACT** |
| **Classic 32-line CLI** | **Windows byte-identical to P5.2 (692 B)** | **FACT** |
| Four capability status tokens | unchanged | **FACT** |
| P5.2 `L2_REASON` semantics | unchanged | **FACT** |
| AVX/XGETBV safety gate | unchanged; fault injection 8/8 + 9/9 PROVEN | **FACT** |
| P5.2 historical reports/binaries | untouched (see §6) | **FACT** |

**[FACT] One deliberate CLI text change on Linux only.** Line 3 was `Execution Environment: WSL2` and is now `Execution Environment: Linux`. This is required by the task: the old value asserted WSL without probing. The Windows line (`Native Windows`) is unchanged and the Windows CLI is byte-identical to P5.2. **This deviation is disclosed rather than hidden.**

---

## 5. Files changed

**New (4):**

| File | Purpose |
|---|---|
| `src/environ.inc` | three-state vocabulary, `struct tc_environ`, virtualization classes |
| `src/environ_hv.asm` | shared CPUID hypervisor probe with safety gate |
| `src/win_environ.asm` | Windows version via `RtlGetVersion` (dynamic, KERNEL32-only) |
| `src/linux_environ.asm` | `/etc/os-release` + `uname(2)` via syscalls |

**Modified (6):**

| File | Change |
|---|---|
| `src/main.asm` | env globals point into `g_environ`; hardcoded strings deleted; calls detectors |
| `src/linux_main.asm` | same, plus `linux_environ` call in all three detection paths |
| `src/capability.asm` | explicit rule dispatch, unknown-rule rejection, UNSET sweep |
| `src/capability.inc` | `CAPF_RULE_UNKNOWN`, integrity globals |
| `src/report5.asm` | `--report` now prints detected OS / kernel / virtualization |
| `tests/p5_suite.sh`, `tests/avx_safety_gate*.{ps1,sh}` | module lists + build-root propagation |

**New test:** `tests/p6a_env_rule.ps1` (20 checks).

---

## 6. History preservation

**[FACT] All P1–P5.2 artifacts verified byte-identical** — see `P6-A-TEST-RESULTS.md` §6 for the full hash table. No P5.2 binary, report or evidence file was modified.

**[NOT_VERIFIED]** No new historical-evidence overwrite occurred in P6-A; the only files written outside `dist/p6a` and `reports/P6-A` are the six modified sources and four modified tests listed in §5.
