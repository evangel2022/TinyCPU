# TinyCPU P6 MVP Specification

**Stage:** P6.0 planning output (not an implementation authorisation)
**Baseline:** P5.2 PASS · **Date:** 2026-12-12

Markers: **FACT** verified · **INFERENCE** derived · **ASSUMPTION** reasoned · **NOT_VERIFIED** not established.

---

## 1. Scope decision (from the audit)

**[FACT]** The audit found one **HIGH-severity** defect and one **HIGH-value** gap:

- **HIGH defect:** OS/virtualization identity is a **hardcoded compile-time string** (`main.asm:97-98`, `linux_main.asm:94-95`). On a Windows guest it asserts *"Physical host (no hypervisor-detectable guest)"* — false. On non-Ubuntu Linux it asserts *"Ubuntu 20.04.6 LTS"* — false.
- **HIGH gap:** no CPU topology. Leaf `0x0B`/`0x1F`/`0x04` are dumped at **subleaf 0 only**, never walked.

**[INFERENCE]** Shipping new report surface (CSV, topology) on top of a tool that misstates the OS would multiply misinformation. Therefore:

> **P6 MVP fixes the false claim first, then adds shareable evidence. Benchmark and application-ISA analysis are deferred.**

### 1.1 MVP includes / excludes

| In P6 MVP | Out of P6 MVP |
|---|---|
| ① Real environment identification | ⑤ Application ISA compatibility analysis → **P6.1** |
| ② CPU topology with VM caveats | ⑥ Lightweight benchmark → **P6.2+ or never** |
| ③ Export TXT **+ CSV**, atomic | JSON (permanently excluded) |
| ④ Rule-integrity self-assertion | New capability detection beyond topology |
| ⑤ Consolidated deep report | Charts / animation / GUI |

---

## 2. Feature priority matrix

| ID | Feature | User value | Risk | Depends on | Priority |
|---|---|---|---|---|---|
| **F1** | Environment identification (OS version, virtualization, container hint) | **HIGH — removes a false claim** | MED | — | **P0** |
| **F2** | Rule-integrity assertions (`L2R_UNSET`, rule completeness) | MED — prevents silent wrong verdicts | LOW | — | **P0** |
| **F3** | CPU topology (packages/cores/threads/cache) + VM caveat | **HIGH** | MED-HIGH | F1 (needs env label) | **P0** |
| **F4** | CSV export + selectable path, atomic | HIGH — shareable evidence | LOW | — | **P1** |
| **F5** | Consolidated deep report with Evidence + Limitations footer | HIGH | LOW | F1, F3 | **P1** |
| **F6** | TUI Topology page | MED | LOW | F3 | **P1** |
| **F7** | Application ISA compatibility | HIGH | MED | — | **P6.1** |
| **F8** | Benchmark | LOW (as scored metric) | **HIGH** | — | **DEFER** |

**[INFERENCE] Ordering rationale:** F1 before F3 because topology numbers are only interpretable alongside a correct environment label; F2 first of all because it is cheap and protects every existing verdict.

---

## 3. Technical architecture

### 3.1 Layering (unchanged discipline)

```
 TUI pages  /  CLI views  /  Export            tui_pages.asm, report5.asm, report6.asm(new)
            |                                  (presentation — no platform calls)
 Shared intelligence core                      capability.asm, cap_table.asm
            |                                  (existing 4-rule model — UNTOUCHED)
 New detection modules (shared, no platform)   topo.asm(new), environ.asm(new)
            |
 CPUID safety layer                            cpuid.asm, cpuid_explore.asm
            |
 Platform backends                             win_*.asm / linux_*.asm
```

**[FACT] Constraint honoured:** the presentation layer continues to make **zero** platform calls; all platform access goes through the existing backend contract.

### 3.2 F1 — Environment identification

| Platform | Mechanism | New dependency | Marker |
|---|---|---|---|
| Windows | `RtlGetVersion` (ntdll) **or** `GetVersionExW` (KERNEL32) | KERNEL32 only if `GetVersionExW` chosen — **must verify the manifested-version caveat** | **INFERENCE** |
| Windows virtualization | CPUID hypervisor-present bit `CPUID.1:ECX[31]`, plus hypervisor vendor leaf `0x40000000` EBX/ECX/EDX (`VMwareVMware`, `Microsoft Hv`, `KVMKVMKVM`, `VBoxVBoxVBox`) | **none — CPUID only** | **INFERENCE** |
| Linux OS version | read `/etc/os-release` (`PRETTY_NAME`) | `open/read/close` syscalls only | **INFERENCE** |
| Linux virtualization | CPUID `0x40000000` (same as above); optionally `/proc/1/cgroup` for container hint | syscalls only | **INFERENCE** |

**[INFERENCE] Design rule:** CPUID leaf `0x40000000` may only be read when `CPUID.0x40000000:EAX` is ≥ `0x40000000` **and** `CPUID.1:ECX[31] == 1`. This is a **new safety gate of the same class as the OSXSAVE gate** and must be tested by fault injection.

**[FACT] If `0x40000000` indicates a hypervisor, every topology number must be rendered as "virtual topology".**

**[INFERENCE]** If detection fails, the report must say **`Environment: NOT_DETECTED`** — never fall back to a fabricated constant.

### 3.3 F2 — Rule integrity

- **[FACT]** `capability.asm:202` sets `CAP_L2_REASON = L2R_UNSET`; only a rule branch clears it. Dispatch currently **falls through to `RULE_BIT_ONLY`** for any unrecognised rule id (`capability.asm:283-290`).
- **Change:** replace the silent fall-through with an explicit compare to `RULE_BIT_ONLY`; on unknown rule, leave `L2R_UNSET` and record a diagnostic flag.
- **Add:** post-detection sweep asserting all 14 `L2_REASON != L2R_UNSET`.
- **Add tests:** rule-completeness per capability, unknown-rule behaviour.

### 3.4 F3 — Topology

New shared module `topo.asm`:

1. Walk **leaf `0x1F`** subleaves if `max_basic >= 0x1F` and `0x1F:0 EBX != 0`; else fall back to **`0x0B`**; else `NOT_AVAILABLE`.
   - Per subleaf: level type `ECX[15:8]`, count `0`/`1`/`2`, width `EAX[4:0]`; terminate when `width == 0`.
2. Walk **leaf `0x04`** subleaves while `EAX[4:0] != 0`: type `EAX[4:0]`, level `EAX[7:5]`, ways/partitions/line size/sets → size. On AMD use **`0x8000001D`** if present.
3. Derive packages / cores / threads from the level-type chain.
4. Record the **environment class** with every figure.

**[FACT] Every new CPUID read must be guarded by the declared max leaf** — same rule as `cpuid_explore.asm`. **[INFERENCE] New subleaf loops are the highest new-risk code in the MVP** and need their own boundary test (analogous to test A2).

### 3.5 F4/F5 — Export and consolidated report

- **[FACT]** Reuse `terr_export` (atomic `CREATE_NEW` / `O_EXCL`) and the `r5_*` formatting helpers.
- TXT: existing content + new Topology + Evidence + Limitations sections.
- CSV: one row per capability (`name,leaf,subleaf,reg,bit,raw,L1,L2,L3,l2_reason,os_req`) plus a topology section.
- Path: default unchanged (`tinycpu-report.txt`) so existing behaviour and tests stay valid; optional override.
- **[FACT] No JSON. No new imports for TXT/CSV.**

---

## 4. Acceptance criteria

| ID | Criterion | Verifiable how |
|---|---|---|
| **MVP-01** | Classic 32-line CLI **byte-identical** to P5.2 | SHA256 of stdout equals `A7A90045…` |
| **MVP-02** | No hardcoded OS/virt string remains in `src/` | grep asserts none of the four constants exist |
| **MVP-03** | On this WSL2 host, environment is **detected** and reports virtualization | runtime check |
| **MVP-04** | On this native Windows host, environment is **detected** (version + hypervisor state) | runtime check |
| **MVP-05** | Leaf `0x40000000` read **only** when hypervisor bit set **and** max ≥ 0x40000000 | fault-injection gate, structurally proven |
| **MVP-06** | Topology walk terminates correctly; **no CPUID past declared max** | new boundary test, 0 violations |
| **MVP-07** | Every topology figure carries its environment class; VM figures labelled virtual | report inspection |
| **MVP-08** | All 14 capabilities have `L2_REASON != UNSET`; unknown rule cannot masquerade as `RULE_BIT_ONLY` | new assertions |
| **MVP-09** | TXT and CSV both written atomically; second write refused; original untouched | both platforms |
| **MVP-10** | CSV escapes commas/quotes correctly; round-trips into a spreadsheet | manual + automated check |
| **MVP-11** | `--report`, `--cpuid`, `--features` still pass all existing checks | full P5.2 suite |
| **MVP-12** | AVX fault injection still 8/8 (Win) and 9/9 (Linux) | unchanged |
| **MVP-13** | Windows: PE32+, **KERNEL32.dll only**, no CRT | dependency dump |
| **MVP-14** | Linux: static ELF64, 0 PT_INTERP, 0 dyn, 0 undef, 0 relocs | readelf/nm |
| **MVP-15** | TUI 34/34 real-console; idle CPU < 1 % | existing harness |
| **MVP-16** | No P1–P5.2 file modified; new evidence only in `reports/P6/` | hash comparison |

**[INFERENCE] MVP-05 and MVP-06 are the two highest-risk criteria** — both introduce new CPUID surfaces and must be proven by injection, not inspection, mirroring how the AVX gate was proven.

---

## 5. Test plan

| Layer | Test | Kind | New? |
|---|---|---|---|
| Environment | hypervisor-bit gate: OSXSAVE-style fault injection forcing bit 31 = 0 | **INJECT** | NEW |
| Environment | leaf 0x40000000 not read when bit clear | **INJECT** | NEW |
| Environment | OS version parsed from `/etc/os-release` on Linux; version from Windows API | **RUN** | NEW |
| Topology | subleaf walk termination (`width==0`) on 0x1F, 0x0B, 0x04 | **RUN** | NEW |
| Topology | no leaf > declared max (reuse A2 pattern) | **RUN** | NEW |
| Topology | known-good cross-check against OS-reported counts on Windows | **RUN** | NEW |
| Rules | all 14 `L2_REASON != UNSET`; unknown-rule diagnostic | **RUN** | NEW |
| Export | TXT+CSV atomic create, refusal, byte-preservation | **RUN** | NEW |
| Regression | full P5.2 suite, both platforms | **RUN** | existing |
| Regression | AVX fault injection 8/9 | **INJECT** | existing |
| Regression | TUI 34 checks | **RUN** | existing |
| Structure | `CAP_SIZE`/`TC_STATE_SIZE` consistency, zero literal strides | **STATIC** | existing |

**[FACT] Baseline to preserve:** Windows 51 checks + Linux 52 checks currently pass. **[INFERENCE] Target:** ≥ 65 checks per platform with **zero regressions**.

---

## 6. Exit conditions (P6 MVP done when all hold)

1. MVP-01 … MVP-16 all pass on **both** platforms.
2. Zero regression: P5.2 suites still 51/52, AVX 8/9, TUI 34/34.
3. No new dependency beyond **KERNEL32.dll** (Windows) and syscalls (Linux).
4. No hardcoded OS/virtualization claim remains anywhere in `src/`.
5. Every topology figure in the output is paired with its environment class.
6. `reports/P6/` contains: implementation report, rule/topology matrix, test results, dependency verification, SHA256SUMS, modified-file list.
7. P1–P5.2 artifacts verified byte-identical (or the deviation explicitly disclosed, as P5.2 had to do).
8. **NOT broken:** AVX/XGETBV safety gate, `features.asm` XGETBV guard, 4-rule capability model, classic CLI.

**[INFERENCE] Explicit stop rule:** if F1 (environment identification) cannot be implemented without a dependency outside KERNEL32, the correct fallback is **`Environment: NOT_DETECTED`** — never restoring a fabricated constant.

---

## 7. Recommended follow-on phases

| Phase | Content | Precondition |
|---|---|---|
| **P6.1** | Application ISA compatibility analysis (requirement schema + comparison against L3) | P6 MVP shipped |
| **P6.2** | *(candidate, low priority)* Controlled benchmark — **only** if non-virtualized reference hardware becomes available | Hardware access |
| **P7+** | Second CPU vendor validation (AMD), bare-metal Linux, Windows-guest testing | Hardware access |

**[INFERENCE] Do not start P6.1 before P6 MVP lands.** F7's value depends on F1/F3 producing a truthful environment and topology picture; building compatibility analysis on a tool that misidentifies the host would repeat the exact defect this MVP fixes.

---

## 8. What this specification deliberately does not do

- **[FACT]** It does not change the four status tokens, the L3 derivation, or the AVX gate.
- **[FACT]** It does not touch `features.asm`.
- **[INFERENCE]** It does not attempt an AMD-specific cache path (`0x8000001D`) in the MVP beyond a guarded fallback — no AMD hardware is available to validate it (**NOT_VERIFIED**).
- **[INFERENCE]** It does not promise topology correctness in containers — only labels the environment.
- **[FACT]** It makes no claim about hardware not actually tested.
