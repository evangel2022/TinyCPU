# TinyCPU P6-A — Test Results

Markers: **FACT** executed · **INFERENCE** derived · **NOT_VERIFIED** not established.

---

## 1. Summary

| Suite | Checks | PASS | FAIL | Result |
|---|---|---|---|---|
| Windows P5.2 regression (`tests/p5_suite.ps1`) | 51 | **51** | **0** | **RESULT: PASS** |
| Windows P6-A suite (`tests/p6a_env_rule.ps1`) | 20 | **20** | **0** | **RESULT: PASS** |
| Windows TUI real-console (`tests/win_tui_verify.ps1`) | 33 | **33** | **0** | **RESULT: PASS** |
| Linux P5.2 regression (`tests/p5_suite.sh`) | 52 | **52** | **0** | **RESULT: PASS** |
| Windows AVX fault injection | 8 | **8** | **0** | **AVX SAFETY GATE PROVEN** |
| Linux AVX fault injection | 9 | **9** | **0** | **AVX SAFETY GATE PROVEN** |

**Total executed checks: 173, failures: 0.**

Logs: `reports/P6-A/P5-REGRESSION-WINDOWS.txt`, `P6A-TEST-WINDOWS.txt`, `TUI-WINDOWS.txt`, `P5-REGRESSION-LINUX.txt`.

---

## 2. P6-A suite detail (20 checks)

| ID | Kind | Check | Result |
|---|---|---|---|
| A1 | RUN | Classic CLI is still exactly 32 lines | **PASS** |
| A2 | RUN | Classic CLI is **byte-identical to the P5.2 binary** | **PASS** |
| A3 | RUN | Classic CLI contains no ANSI control bytes | **PASS** |
| B1 | RUN | `Execution Environment` line present | **PASS** |
| B2 | STATIC | Old string `"Windows 11 x64"` gone from the binary | **PASS** |
| B3 | STATIC | Old string `"Physical host (no hypervisor-detectable guest)"` gone | **PASS** |
| B4 | RUN | OS identity actually detected | **PASS** |
| C1 | RUN | Report states detected virtualization status | **PASS** |
| C2 | RUN | Report states detected OS identity (not a constant) | **PASS** |
| C3 | RUN | Report does not claim "physical host" | **PASS** |
| D1 | RUN | All 14 rows carry an L2 reason | **PASS** |
| D2 | RUN | No capability reports `UNSET` | **PASS** |
| E1 | **INJECT** | Injected bad-rule variant builds | **PASS** |
| E2 | **INJECT** | Unknown rule id **not** silently treated as `RULE_BIT_ONLY` | **PASS** |
| E3 | **INJECT** | Process survives the unknown rule (exit 0) | **PASS** |
| F1 | STATIC | `main.asm` no longer defines a hardcoded OS version string | **PASS** |
| F2 | STATIC | `main.asm` no longer asserts a physical host in code | **PASS** |
| F3 | STATIC | `linux_main.asm` no longer defines a hardcoded distro string | **PASS** |
| F4 | STATIC | `capability.asm` dispatches `RULE_BIT_ONLY` explicitly | **PASS** |
| F5 | STATIC | `capability.asm` explicitly rejects unknown rule ids | **PASS** |

---

## 3. Environment evidence (measured on this host)

**[FACT] Windows:**
```text
  OS (detected) : Windows 11 (build 26300)
  Kernel/build:  NT 10.0.26300
  Virtualisation: Hypervisor present (CPUID.1:ECX[31]=1)
```

**[FACT] Linux (WSL2):**
```text
  OS (detected) : Ubuntu 20.04.6 LTS
  Kernel/build:  6.18.58.1-microsoft-standard-WSL2
  Virtualisation: Hypervisor present (CPUID.1:ECX[31]=1)
```

**[FACT] These are queried at runtime.** The previous P5.2 constants were:
`"Windows 11 x64"`, `"Physical host (no hypervisor-detectable guest)"`,
`"Ubuntu 20.04.6 LTS / WSL2 kernel"`, `"Virtualized (WSL2 VM) - not bare metal"`.
**[FACT]** All four are now absent from the source and from the Windows binary (tests B2/B3/F1/F3).

**[INFERENCE] Note the significance of the Windows virtualization result:** P5.2 printed `Physical host (no hypervisor-detectable guest)` on a machine that P6-A detects as running under a hypervisor. The old constant was **false on the development machine itself**.

---

## 4. Compatibility evidence

**[FACT] Classic CLI:**
- Windows: **692 bytes, byte-identical to the P5.2 binary** (test A2, direct comparison of stdout)
- Linux: 32 lines, 649 bytes, differs from P5.2 on **one line only** — see below

**[FACT] The one deliberate Linux text change:**

| Line | P5.2 | P6-A |
|---|---|---|
| 3 | `Execution Environment: WSL2` | `Execution Environment: Linux` |

**[INFERENCE]** This is a *consequence* of the fix, not a regression: the old value asserted WSL without probing. The Windows equivalent (`Native Windows`) is unchanged, which is why the Windows CLI stays byte-identical. The detected detail (distro, kernel, hypervisor) is reported on the `--report` identity block and the TUI System page. **This deviation is disclosed for your approval.**

---

## 5. Dependency verification

**[FACT] Windows** (`dist/p6a/windows-x86_64/tinycpu.exe`, 27,648 B):
- Dependencies: **KERNEL32.dll only**
- `ntdll` **absent** from the import table (reached dynamically via `GetProcAddress`)
- Absent: `msvcrt`, `ucrtbase`, `libcmt`, `vcruntime`, `shell32`

**[FACT] Linux** (`dist/p6a/linux-x86_64/tinycpu`, 65,208 B):
- static ELF64 x86-64
- `PT_INTERP` count **0**
- no dynamic section
- undefined symbols **0**

---

## 6. Historical-artifact protection

**[FACT]** All P1–P5.2 artifacts verified byte-identical after P6-A:

| Artifact | Status |
|---|---|
| `dist/tinycpu.exe`, `dist/linux-x86_64/tinycpu` | unchanged |
| `dist/p4/*`, `dist/p4.1/*`, `dist/p5/*` | unchanged |
| `dist/p5.2/windows-x86_64/tinycpu.exe` | unchanged (`E4861938…`) |
| `dist/p5.2/linux-x86_64/tinycpu` | unchanged (`FB018210…`) |
| `reports/P5/*` (12 files), `reports/P5.2/*` | unchanged |
| `reports/P6.0/*` (3 files) | unchanged |

**[FACT] No historical evidence file was overwritten in P6-A.** New logs were written only to `reports/P6-A/`.

**[FACT] Exception, disclosed:** running the AVX fault-injection harnesses rewrites their own logs (`reports/P1/AVX-SAFETY-GATE.txt`, `reports/P3/AVX-SAFETY-REPORT-linux.txt`) and `dist/selftest/tinycpu_noosxsave.exe`. **[FACT]** Both logs still record `PROVEN` with 8/8 and 9/9 PASS and 0 FAIL, so their content integrity is intact. This is the same harness-self-writes behaviour previously disclosed in P5 and P5.2.

---

## 7. Tooling fixes required by P6-A

**[FACT]** Three harnesses needed the three new modules added to their build lists, otherwise the AVX gates could not link the injected variant:

| File | Change |
|---|---|
| `tests/avx_safety_gate.ps1` | module list + `environ_hv`, `win_environ` |
| `tests/avx_safety_gate_linux.sh` | module list + `environ_hv`, `linux_environ` (both assemble loop and link line) |
| `tests/p5_suite.sh` | propagates `TINYCPU_BUILD_ROOT="$WORK"` into the AVX gate call |

**[FACT]** The last one was a real latent bug: the suite invoked the gate without overriding `BUILD_ROOT`, so it built from a stale source tree. It went unnoticed in P5.2 because those sources happened to still compile.

---

## 8. NOT_VERIFIED items

| # | Item | Reason |
|---|---|---|
| N1 | Hypervisor-gate fault injection (`ECX[31]` forced 0; `0x40000000` corrupted) | not built in P6-A |
| N2 | `NOT_DETECTED` virtualization branch on real hardware | this host always reports a hypervisor |
| N3 | `HV_UNIDENTIFIED` branch (unprintable vendor) | not triggered |
| N4 | `UNKNOWN - implausible version` branch | code-read only |
| N5 | AMD host, bare-metal Linux, Windows guest VM, containers | no hardware available |
| N6 | Non-WSL2 Linux distributions | only Ubuntu 20.04 tested |
| N7 | `g_cap_unset_count` / `g_cap_rule_errors` values in `--report` output | asserted by tests, not printed |
