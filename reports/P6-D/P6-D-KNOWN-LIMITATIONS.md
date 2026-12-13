# TinyCPU P6-D — Known Limitations

Markers: **FACT** · **INFERENCE** · **ASSUMPTION** · **NOT_VERIFIED**.

This file is the authoritative list of what TinyCPU **cannot** currently claim. It exists so that no
downstream reader has to infer the boundaries from test logs.

---

## 1. Hardware coverage — the primary reservation

**[FACT] Every measurement in this project was taken on one CPU model:**

| Property | Value |
|---|---|
| Vendor | GenuineIntel |
| Brand | Intel(R) Core(TM) i5-14600KF |
| Family/Model/Stepping | 6 / 0xB7 / 1 |
| Architecture | Raptor Lake (P+E hybrid) |
| Sockets | 1 |

**[NOT_VERIFIED] Nothing below was tested, and no claim is made about it:**

| # | Gap | Consequence |
|---|---|---|
| H1 | **AMD processors** | The AMD cache leaf `0x8000001D` and topology leaf `0x8000001E` are **not implemented**. On an AMD CPU the cache section reports `NOT_AVAILABLE` and topology falls back to leaf `0x0B`/`0x1F`. |
| H2 | **Bare-metal Linux** | Only WSL2 was available. Bare-metal behaviour is expected but unproven. |
| H3 | **Multi-socket systems** | Socket-level topology (`TP_SOCKET_LP`) is derived from the DIE level and was never validated on a 2-socket machine. |
| H4 | **Hybrid P/E core classification** | Leaf `0x1A` is not decoded, so the tool does not report which cores are performance vs efficiency. It reports 20 logical processors, which is correct but not disaggregated. |
| H5 | **Hypervisor-present bit = 0 on real hardware** | This machine always reports a hypervisor. The `NOT_DETECTED` and `HV_UNIDENTIFIED` branches were exercised **only by the injected test double**. |
| H6 | **Other hypervisors** | Only `Microsoft Hv` was observed. VMware/VirtualBox/KVM vendor strings are handled by the same code but untested. |
| H7 | **Containers** | Container-visible topology is untested; `ENV_CONT_STATE` exists in the model but is never set. |
| H8 | **Non-WSL2 distributions** | Only Ubuntu 20.04.6 (WSL2). Other distributions' `/etc/os-release` variants are untested, though the parser handles `PRETTY_NAME` and falls back to `NAME`. |
| H9 | **Windows versions other than 11 (build 26300)** | The 16 KERNEL32 imports are long-standing, but older Windows was not tested. |

---

## 2. Deliberately not implemented

**[FACT] Each of these is a scope decision, not an oversight:**

| # | Not implemented | Reason |
|---|---|---|
| S1 | AMD cache/topology leaves | No AMD hardware to validate against; shipping unvalidated leaf decoding would violate the project's own honesty rules |
| S2 | Hypervisor leaves beyond `0x40000000` | The whitelist is deliberately empty; interpreting vendor-specific leaves would be the "vendor string → product" overreach the brief forbids |
| S3 | Leaf `0x1A` hybrid info | Same as S1 — present but not validated |
| S4 | AVX-512, cache/TLB performance, frequency/TDP | Out of scope for every phase; the TUI states "Not detected" |
| S5 | ISA Compatibility Analysis (P6.1) | Not authorized |
| S6 | Benchmark | Not authorized; also least trustworthy thing to build on a virtualized host |
| S7 | JSON output | Excluded by every phase's constraints |

---

## 3. Semantics a reader must understand

**[FACT] These are limits of what is *knowable*, not defects:**

| # | Limit | What the tool does about it |
|---|---|---|
| L1 | `CR0.EM`, `CR0.TS`, `CR4.OSFXSR`, `CR0.MP` are **privileged**; a user-mode process cannot read them | L2 states the architectural gate and labels the reason `UNOBSERVABLE_PRIVILEGED`; only AVX is genuinely measured |
| L2 | Under a hypervisor, topology and cache describe the **guest**, not the silicon | A guest banner is rendered before any number; CSV rows carry `scope=guest` |
| L3 | A hypervisor may legally clear `CPUID.1:ECX[31]` | The tool reports `NOT_DETECTED` — never "physical host" |
| L4 | `CR0.MP` and `CR4.OSXMMEXCPT` are not execution gates | Deliberately absent from the rule model |
| L5 | `CR0.TS` is normal OS state, recovered via `#NM` + `CLTS` | Reason `TRANSIENT_OS_MANAGED`, never `NOT_SUPPORTED` |

---

## 4. Measurement and operational limits

| # | Limit | Marker |
|---|---|---|
| M1 | TUI idle-CPU is measured by sampling; one run in this phase measured 2.179 % while the machine was loaded, against a 1 % threshold. Clean runs measured 0.000–0.623 %. | **FACT** |
| M2 | Cache sizes above 1 GiB are treated as implausible and printed `undefined` | **FACT** (by design) |
| M3 | Topology walks are capped at 16 subleafs / 16 rows / 16 cache entries | **FACT** (by design) |
| M4 | Export to a filesystem that rejects `O_EXCL` was not tested | **NOT_VERIFIED** |
| M5 | Concurrent exports racing on one path were not tested (exclusive create should let exactly one win) | **NOT_VERIFIED** |
| M6 | CSV was verified structurally and by quoting rules, not by importing into a spreadsheet | **NOT_VERIFIED** |
| M7 | No long-duration soak test; the longest run was a few minutes | **NOT_VERIFIED** |

---

## 5. Version control

**[FACT]** The project has **no Git repository** (`.git` absent) — Git operations were prohibited
throughout. There is therefore **no commit history and no diffable provenance**; phase-to-phase
comparison relies on the SHA-256 manifests written into each `reports/P*` directory.

**[INFERENCE]** This is a real tractability limitation for future maintainers, and it is recorded here
rather than glossed over.

---

## 6. Licensing

**[FACT]** No `LICENSE` or `NOTICE` file exists, and none was created — this was prohibited.

**[INFERENCE]** A binary distributed without a license is, by default, not licensed for redistribution.
The project is technically complete but **not distributable** until its owner makes a licensing
decision. This is outside the scope of any phase authorization so far.

---

## 7. Summary statement

**[FACT]** TinyCPU **does not claim** validation on AMD processors, bare-metal Linux, multi-socket
servers, hybrid-architecture disambiguation, container environments, or virtualization-product
compatibility. Any statement to the contrary is not supported by this project's evidence.
