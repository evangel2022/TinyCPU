# TinyCPU P6-A — Environment Detection

**Scope:** how OS identity and virtualization are now determined, what is measured vs inferred, and what is explicitly *not* claimed.

Markers: **FACT** · **INFERENCE** · **ASSUMPTION** · **NOT_VERIFIED**.

---

## 1. The three-state vocabulary (mandated)

**[FACT]** Defined in `src/environ.inc`:

| Code | Meaning |
|---|---|
| `ENVD_DETECTED` | a positive, specific observation was made |
| `ENVD_NOT_DETECTED` | the probe ran and found no signal |
| `ENVD_UNKNOWN` | the probe could not run, or returned something we refuse to interpret |

**[FACT] A "no hypervisor signal" result is reported as `NOT_DETECTED`, never as a physical-host claim.** A hypervisor is architecturally free to clear `CPUID.1:ECX[31]`; the two situations are indistinguishable from ring 3. The P5.2 string `"Physical host (no hypervisor-detectable guest)"` asserted the opposite and has been deleted.

**[FACT] Virtualization, containers, WSL and bare metal are separate classes**, not one boolean:

| Class | Code | Reported when |
|---|---|---|
| Hypervisor identified | `ENVV_HYPERVISOR` | bit set **and** signature printable |
| Hypervisor, unidentifiable | `ENVV_HV_UNIDENTIFIED` | bit set, signature unusable |
| No signal | `ENVV_NOT_DETECTED` | bit clear |
| Could not probe | `ENVV_UNKNOWN` | leaf 1 unreachable, or bound check failed |

---

## 2. Windows path

### 2.1 API selection — measured, with the reason recorded

**[FACT] `GetVersionExW` was tried first and rejected on evidence:**
- It **is** exported by KERNEL32 (verified: the probe resolved it and `kernel32.Lib` exports it).
- It **succeeded** when `dwOSVersionInfoSize` was exactly **276**.
- But an unmanifested binary is told **6.2** regardless of the real OS — this exact failure was reproduced by the shipped P6-A build in its first iteration, which printed
  `UNKNOWN - GetVersionExW returned 6.2 (manifest-versioned result)`.
- Passing 320 instead of 276 makes the call **fail outright** (`ERROR_INSUFFICIENT_BUFFER`) — also reproduced, and now documented in the source so nobody "rounds up" the constant again.

**[FACT] `RtlGetVersion` (ntdll) is used instead.** It requires `dwOSVersionInfoSize == 284` (the `EX` layout) and returns the true values. Verified independently via P/Invoke: `status=0x00000000 major=10 minor=0 build=26300`.

### 2.2 Dependency scope — KERNEL32 stays the only import

**[FACT]** Adding `ntdll.lib` to the link would break the "KERNEL32 only" invariant held since P1. Instead ntdll is reached dynamically:

```
GetModuleHandleW("ntdll.dll")  ->  GetProcAddress("RtlGetVersion")
```

Both are KERNEL32. **[FACT] Verified:** `link /dump /dependents` → `KERNEL32.dll` only; `ntdll` is **absent** from the import table.

**[FACT] A real bug found and fixed during this work:** the module first encoded the UTF-16 module name as `dw 'n',0,'t',0,...`, which NASM emits as **four separate WORDs**, not the intended WCHAR sequence. `GetModuleHandleW` therefore failed. The correct form is `db 'n',0,'t',0,...` (byte pairs). This is now commented in the source as a trap.

### 2.3 MEASURED vs INFERRED

| Value | Kind | Source |
|---|---|---|
| major / minor / build | **MEASURED** | `RtlGetVersion` |
| "Windows 11" vs "Windows 10" | **INFERRED** | major==10 and build ≥ 22000 |
| "Windows" (pre-10) | **INFERRED** | major != 10 |
| OS architecture | **NOT REPORTED** | would be a guess from process bitness |

**[FACT] Live output:** `Windows 11 (build 26300)` / `NT 10.0.26300`. The build number is always adjacent to the inferred name so the inference is verifiable.

**[FACT] Failure handling:**
- module/symbol unresolved → `NOT_DETECTED - RtlGetVersion unavailable`
- implausible values (major < 5, build < 1000) → `UNKNOWN - version values implausible`

**[FACT] A clobbering bug found and fixed:** the build number was held in `EDI`, then `lea rdi,[g_environ+ENV_OS_BUF]` overwrote it, so the printed build became a pointer value (`3497672394`). The three values now live on the stack (`[rbp-40/-44/-48]`); output is correct.

---

## 3. Linux path

**[FACT] Syscalls only:** `open`/`read`/`close` for `/etc/os-release`, `uname(2)` for the kernel release. No libc.

| Value | Kind | Source |
|---|---|---|
| Distribution name | **MEASURED** | `/etc/os-release` `PRETTY_NAME` |
| Distribution name (fallback) | **MEASURED** | `/etc/os-release` `NAME` |
| Kernel release | **MEASURED** | `uname().release` |
| "is bare metal" | **NEVER CLAIMED** | virtualization comes only from CPUID |

**[FACT] Live output:** `Ubuntu 20.04.6 LTS` / `6.18.58.1-microsoft-standard-WSL2`.

**[FACT] Explicit non-claims:**
- The string "Ubuntu" is never assumed — it is read.
- A **WSL kernel string is not a distribution identity**; it appears only on the Kernel/build line, and WSL-ness is reported by the CPUID probe.
- Missing/unreadable `/etc/os-release` → `NOT_DETECTED - /etc/os-release missing or unreadable`.

**[NOT_VERIFIED]** Only Ubuntu 20.04 (WSL2) was available. Behaviour on Fedora, Debian, Arch, Alpine (no `/etc/os-release` on very old systems) and on bare-metal Linux is **not tested**.

---

## 4. Virtualization probe — the safety gate

**[FACT] Ordered, each step gating the next:**

```
1. if CPUID.0:EAX < 1                     -> UNKNOWN (cannot even ask)
2. read CPUID.1; test ECX[31]
3. if bit == 0                            -> NOT_DETECTED   (not "bare metal")
4. read CPUID.0x40000000                  (legal only because bit == 1)
5. if EAX < 0x40000000                    -> UNKNOWN (leaves not shaped as required)
6. if EBX|ECX|EDX == 0                    -> HV_UNIDENTIFIED
7. if EBX not 4 printable ASCII chars     -> HV_UNIDENTIFIED
8. otherwise                              -> DETECTED, vendor 4CC recorded
```

**[FACT]** Step 4 is the analogue of the OSXSAVE gate: reading hypervisor leaves with the bit clear is undefined, so it is never done.

**[FACT] Measured on this host:**
- WSL2 Linux → `Hypervisor present (CPUID.1:ECX[31]=1)`
- Native Windows → `Hypervisor present (CPUID.1:ECX[31]=1)`

**[INFERENCE]** The Windows result is consistent with the P6.0 audit finding that this Windows install runs under a hypervisor — which is exactly why the old `"Physical host"` constant was a false claim on this very machine.

**[NOT_VERIFIED]** The `NOT_DETECTED` branch (bit clear) was **not** triggered on real hardware — this host always reports a hypervisor. It is covered by code reading only; see §5.

**[NOT_VERIFIED]** The `HV_UNIDENTIFIED` branch (unprintable vendor) was not triggered on real hardware.

---

## 5. Fault injection coverage for the new branches

**[FACT]** The task forbids declaring untriggered branches as passing. Two were genuinely triggered in P6-A:

| Branch | How it was triggered | Result |
|---|---|---|
| `NOT_DETECTED` (OS version) | first build used `GetVersionExW`, which returns 6.2 for an unmanifested binary | reproduced, then replaced |
| `UNKNOWN` (implausible values) | code path reviewed; not triggered at runtime | **NOT_VERIFIED** at runtime |

**[FACT]** No fault-injection harness was built for the hypervisor gate in P6-A (the task's test list asks for it; it is listed as a **gap** below). What **was** injected and proven is the **unknown-rule rejection** (§3 of the rule-integrity report), which is the other half of the task.

---

## 6. Known gaps in P6-A environment work

| # | Gap | Marker |
|---|---|---|
| G1 | Hypervisor-gate fault injection (force ECX[31]=0 / corrupt 0x40000000) not built | **NOT_VERIFIED** |
| G2 | `NOT_DETECTED` for hypervisor never observed on hardware | **NOT_VERIFIED** |
| G3 | AMD host untested; no AMD CPU available | **NOT_VERIFIED** |
| G4 | Non-WSL2 Linux distros untested | **NOT_VERIFIED** |
| G5 | Container detection (`/proc/1/cgroup`) designed in the plan but **not implemented** in P6-A | **MISSING** (deferred) |
| G6 | `ENV_CONT_STATE` field exists but is never set beyond `ENVC_NONE` | **FACT** (inert, reserved) |
