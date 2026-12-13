# TinyCPU P6-C — Deep Diagnostic Report (documentation of the `--report` view)

Markers: **FACT** · **INFERENCE** · **NOT_VERIFIED**.

---

## 1. Purpose

`--report` is the single self-contained diagnostic artifact TinyCPU produces. It is designed so a
reader can answer three questions without any external document:

1. **What does this CPU support?** — the three-layer matrix with per-capability evidence.
2. **Why does each verdict say what it says?** — raw CPUID words, the derivation rule and the L2 reason.
3. **What can this tool NOT tell you?** — the DETECTION LIMITS section.

**[FACT]** The same text is what `--export-txt` writes, byte for byte, because the export redirects
the report's own output sink rather than re-implementing it.

---

## 2. Section-by-section contract

| Section | Answers | Provenance of its content |
|---|---|---|
| IDENTITY | which CPU, which OS, which kernel, virtualized or not | MEASURED (CPUID + OS interface + hypervisor bit) |
| THREE-LAYER CAPABILITY MATRIX | L1 hardware / L2 OS enablement / L3 usability for 14 capabilities | MEASURED then DERIVED by the four documented rules |
| RAW EVIDENCE | leaf:subleaf, register, bit, raw word, declared OS requirement | MEASURED (the words CPUID returned) |
| XSAVE / AVX STATE EVIDENCE | XCR0, whether XGETBV actually ran, each AVX layer | MEASURED only when OSXSAVE permitted XGETBV |
| RULE INTEGRITY | `g_cap_unset_count`, `g_cap_rule_errors` | DERIVED from the detection pass |
| CPU TOPOLOGY | source leaf, per-level LP counts, x2APIC ids | MEASURED (leaf 0x1F or 0x0B), guest-scoped if virtualized |
| CACHE HIERARCHY | level, type, size, geometry, sharing | MEASURED (leaf 0x04), size DERIVED by the SDM formula |
| HYPERVISOR | state, present bit, max leaf, vendor 4CC | MEASURED; vendor explicitly NOT interpreted |
| DATA PROVENANCE | the five provenance classes | static legend |
| DETECTION LIMITS | what is privileged, guest-scoped or uninterpreted | static statement |

---

## 3. The three-layer model, restated

**[FACT]** L1 is the CPUID support bit. L2 is OS enablement. L3 is application usability. The rules
are unchanged from P5.2:

```
RULE_BIT_ONLY      POPCNT, BMI1, BMI2   L3 = L1                       L2R_NO_OS_GATE
RULE_MMX_OSSTATE   MMX                  L3 = L1                       L2R_TRANSIENT_OS_MANAGED
RULE_XMM_OSSTATE   SSE..SSE4.2, AES-NI  L3 = L1                       L2R_UNOBSERVABLE_PRIV
RULE_AVX_STATE     AVX, AVX2, FMA       L3 = L1 && OSXSAVE && XCR0&6  L2R_MEASURED
```

**[FACT]** The report prints this legend inline, so the reason codes are not cryptic.

---

## 4. Rule integrity is a first-class output

**[FACT]** C1 requires the two integrity counters to be visible, and they are:

```
  Capabilities with unassigned L2_REASON : 0
  Unrecognised rule dispatch errors     : 0
  Integrity verdict                     : consistent
```

**[FACT]** If a future capability were added without a rule branch, `g_cap_unset_count` would rise
above zero and the verdict line would read `INCONSISTENT (see counts above)`. The anomaly cannot be
silently absorbed.

---

## 5. What the report deliberately does not claim

**[FACT]** Three limits are printed verbatim:

* `CR0.EM / CR0.TS / CR4.OSFXSR / CR0.MP are PRIVILEGED` — a user-mode process cannot read them, so
  L2 states the architectural gate rather than a measurement; only the AVX layer is measured.
* `Topology and cache figures are what THIS execution environment exposes` — under a hypervisor they
  describe the guest, not the physical package.
* `Vendor strings are raw CPUID evidence and are NOT interpreted as a VM product`.

**[INFERENCE]** These three statements are the difference between a diagnostic tool and a
plausible-sounding one: each names a place where a naive tool would assert more than it knows.

---

## 6. Reference output

The following is the **verbatim** output of `--report` on the P6-D Windows release binary on this
development machine (Intel Core i5-14600KF under a Hyper-V-hosted Windows 11). It is included as the
canonical example of the format.

```textTinyCPU v0.1.0-dev - CPU Deep Diagnostic Report
Platform: Windows x86-64
Execution Environment: Native Windows

# IDENTITY
--------------------------------------------------------------------------
  Vendor:        GenuineIntel
  Brand:         Intel(R) Core(TM) i5-14600KF
  Max leaves:    0x00000020 / 0x80000008
  OS (detected) : Windows 11 (build 26300)
  Kernel/build:  NT 10.0.26300
  Virtualisation: Hypervisor present (CPUID.1:ECX[31]=1)

# THREE-LAYER CAPABILITY MATRIX
--------------------------------------------------------------------------
CAP              L1 HARDWARE      L2 OS ENABLE     L3 USABILITY      L2 REASON
--------------------------------------------------------------------------
MMX             SUPPORTED       NOT_AVAILABLE   SUPPORTED       TRANSIENT_OS_MANAGED
SSE             SUPPORTED       NOT_AVAILABLE   SUPPORTED       UNOBSERVABLE_PRIVILEGED
SSE2            SUPPORTED       NOT_AVAILABLE   SUPPORTED       UNOBSERVABLE_PRIVILEGED
SSE3            SUPPORTED       NOT_AVAILABLE   SUPPORTED       UNOBSERVABLE_PRIVILEGED
SSSE3           SUPPORTED       NOT_AVAILABLE   SUPPORTED       UNOBSERVABLE_PRIVILEGED
SSE4.1          SUPPORTED       NOT_AVAILABLE   SUPPORTED       UNOBSERVABLE_PRIVILEGED
SSE4.2          SUPPORTED       NOT_AVAILABLE   SUPPORTED       UNOBSERVABLE_PRIVILEGED
AES-NI          SUPPORTED       NOT_AVAILABLE   SUPPORTED       UNOBSERVABLE_PRIVILEGED
POPCNT          SUPPORTED       NOT_AVAILABLE   SUPPORTED       NO_OS_GATE
AVX             SUPPORTED       SUPPORTED       SUPPORTED       MEASURED
AVX2            SUPPORTED       SUPPORTED       SUPPORTED       MEASURED
FMA             SUPPORTED       SUPPORTED       SUPPORTED       MEASURED
BMI1            SUPPORTED       NOT_AVAILABLE   SUPPORTED       NO_OS_GATE
BMI2            SUPPORTED       NOT_AVAILABLE   SUPPORTED       NO_OS_GATE
--------------------------------------------------------------------------
L2 REASON semantics:
  NO_OS_GATE      : no OS arbitration exists (GPR-only instruction sets).
  EM/TS,EM/OSFXSR : the OS gate is architecturally real, but CR0/CR4 are
                    PRIVILEGED; a user-mode process cannot read them, so
                    L2 states the architectural gate, NOT a measurement.
  TRANSIENT_OS_MANAGED: CR0.TS lazy-save class; normal OS state, recovered
                    by the OS through #NM + CLTS. Never 'unsupported'.
  MEASURED        : the gate WAS observed - XCR0 read by the guarded XGETBV.

# RAW EVIDENCE (source of every verdict above)
--------------------------------------------------------------------------
CAP        SOURCE          REG   BIT       RAW VALUE  OS-REQ (spec)
--------------------------------------------------------------------------
MMX       0x00000001:0    EDX   bit 23  raw 0xbfcbfbff    MMX_STATE(EM/TS)
SSE       0x00000001:0    EDX   bit 25  raw 0xbfcbfbff    XMM_STATE(EM/OSFXSR)
SSE2      0x00000001:0    EDX   bit 26  raw 0xbfcbfbff    XMM_STATE(EM/OSFXSR)
SSE3      0x00000001:0    ECX   bit 0   raw 0xfffaf38b    XMM_STATE(EM/OSFXSR)
SSSE3     0x00000001:0    ECX   bit 9   raw 0xfffaf38b    XMM_STATE(EM/OSFXSR)
SSE4.1    0x00000001:0    ECX   bit 19  raw 0xfffaf38b    XMM_STATE(EM/OSFXSR)
SSE4.2    0x00000001:0    ECX   bit 20  raw 0xfffaf38b    XMM_STATE(EM/OSFXSR)
AES-NI    0x00000001:0    ECX   bit 25  raw 0xfffaf38b    XMM_STATE(EM/OSFXSR)
POPCNT    0x00000001:0    ECX   bit 23  raw 0xfffaf38b    NONE
AVX       0x00000001:0    ECX   bit 28  raw 0xfffaf38b    XSAVE(OSXSAVE+XCR0)
AVX2      0x00000007:0    EBX   bit 5   raw 0x239c27a9    XSAVE(OSXSAVE+XCR0)
FMA       0x00000001:0    ECX   bit 12  raw 0xfffaf38b    XSAVE(OSXSAVE+XCR0)
BMI1      0x00000007:0    EBX   bit 3   raw 0x239c27a9    NONE
BMI2      0x00000007:0    EBX   bit 8   raw 0x239c27a9    NONE
--------------------------------------------------------------------------

# XSAVE / AVX STATE EVIDENCE
--------------------------------------------------------------------------
  XCR0 (low 32): 0x00000007
  XGETBV run:    1
  OSXSAVE:       SUPPORTED
  AVX hardware:  SUPPORTED
  AVX OS enabled: SUPPORTED
  AVX usable:    SUPPORTED
# RULE INTEGRITY
--------------------------------------------------------------------------

  Capabilities with unassigned L2_REASON : 0   (g_cap_unset_count; 0 = every capability got a rule)
  Unrecognised rule dispatch errors     : 0   (g_cap_rule_errors; 0 = every rule id was understood)
  Integrity verdict                     : consistent

# CPU TOPOLOGY
--------------------------------------------------------------------------

  Source leaf   : CPUID leaf 0x1F (V2 extended topology)
  !! Hypervisor present: these topology figures describe the GUEST, not the silicon.

LVL  TYPE                LP-COUNT  SHIFT  X2APIC-ID
0    SMT            2         1       0x00000019
1    CORE           20        7       0x00000019

  Logical processors per core    : 2
  Logical processors per package : 20

# CACHE HIERARCHY
--------------------------------------------------------------------------

LVL  TYPE                SIZE      WAYSxLINE  SHARED-BY
1    DATA           49152B              12x64         1
1    INSTRUCTION    32768B              8x64          1
2    UNIFIED        2097152B            16x64         7
3    UNIFIED        25165824B           12x64         127

# HYPERVISOR
--------------------------------------------------------------------------

  State         : DETECTED
  Present bit   : CPUID.1:ECX[31] = 1
  Max HV leaf   : 0x4000000c
  Vendor (4CC)  : Microsoft Hv

# DATA PROVENANCE
--------------------------------------------------------------------------

  MEASURED    - read from CPUID, CPU registers or an OS interface at run time.
  DERIVED     - computed from MEASURED values by a documented rule (cache size, LP/core).
  UNKNOWN     - the probe could not reach a conclusion within safe bounds.
  UNOBSERVABLE- architecturally real but not readable from user mode (CR0/CR4 gate bits).
  NOT_VERIFIED- supported by the code path but not observed on real hardware in this build.

# DETECTION LIMITS
--------------------------------------------------------------------------

  * CR0.EM / CR0.TS / CR4.OSFXSR / CR0.MP are PRIVILEGED. A user-mode process cannot
    read them, so the L2 OS-enablement layer states the architectural gate rather than a
    measurement. Only the AVX layer is genuinely measured, through a guarded XGETBV.
  * Topology and cache figures are what THIS execution environment exposes. Under a
    hypervisor they describe the guest, not the physical package.
  * Vendor strings are raw CPUID evidence and are NOT interpreted as a VM product.
```

---

## 7. NOT_VERIFIED

| # | Item |
|---|---|
| N1 | AMD processor output — the AMD-specific paths (leaf 0x8000001D cache, 0x8000001E topology) are not exercised |
| N2 | Bare-metal Linux output |
| N3 | A guest where the hypervisor-present bit is clear |
| N4 | Multi-socket topology rendering |
