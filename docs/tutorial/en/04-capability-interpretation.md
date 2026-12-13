# Tutorial 4 — Interpreting CPU Capability

**[English](04-capability-interpretation.md)** · [中文](../zh-CN/04-capability-interpretation.md)

| | |
|---|---|
| **Author** | **Lei Meng** |
| **Email** | **evangel2022@163.com** |

---

## Why one yes/no is not enough

Ask "does this CPU support AVX2?" and a naive tool reads one CPUID bit and says "yes". But that answer
can be wrong for *your process*, even on a machine that has the bit set.

Three different things must all be true before an instruction can execute:

1. The **CPU** must physically implement it.
2. The **operating system** must have enabled the required processor state.
3. **Your process** must be allowed to use it right now, in its current context.

TinyCPU reports these as three layers — L1, L2, L3 — and shows the evidence for each.

---

## The three layers

| Layer | Name | Question | Determined from |
|---|---|---|---|
| **L1** | Hardware support | Does the silicon implement it? | the CPUID support bit |
| **L2** | OS enablement | Has the OS enabled the required state? | `CR0`/`CR4` gates, and `XCR0` for AVX |
| **L3** | Application usability | Can this process execute it now? | derived from L1 and L2 |

### A concrete example

Consider two machines:

* **A** — CPU has AVX, OS has enabled it. L1=SUPPORTED, L2=SUPPORTED, L3=SUPPORTED.
* **B** — CPU has AVX, but the OS has not enabled XSAVE state. L1=SUPPORTED, L2=NOT_AVAILABLE,
  L3=NOT_SUPPORTED.

Both CPUs "support AVX". Only one of them can run your AVX code. A flattened report cannot distinguish
them. TinyCPU can.

---

## The four status values

Every layer of every capability is reported with exactly one of four words. These four words are the
entire vocabulary — TinyCPU never invents a fifth.

| Status | Meaning |
|---|---|
| **`SUPPORTED`** | the layer's condition is satisfied |
| **`NOT_SUPPORTED`** | the condition is definitively not satisfied |
| **`NOT_AVAILABLE`** | the layer does not apply to this capability, or no such information exists |
| **`NOT_CHECKED`** | detection did not run |

### These are not the same, and confusing them is a real bug

The distinction that matters most:

> **`NOT_AVAILABLE` does not mean unsupported, and `NOT_CHECKED` does not mean unsupported.**

* **`NOT_AVAILABLE`** says "this concept does not apply here". For MMX, POPCNT, BMI1 and BMI2 there is
  no OS-managed state to enable, so L2 is `NOT_AVAILABLE` — the layer is genuinely empty, not failing.
* **`NOT_CHECKED`** says "we did not run the check". It is a statement about the *tool's* state, not the
  *CPU's* state.
* **`NOT_SUPPORTED`** is the only one that says "this will not work".

If you build a compatibility check, treat only `NOT_SUPPORTED` as a failure. Treat the other two as
"no information from this layer".

---

## Reading the evidence

Every capability carries evidence. From `--report`:

```text
# RAW EVIDENCE (source of every verdict above)
--------------------------------------------------------------------------
CAP        SOURCE          REG   BIT       RAW VALUE  OS-REQ (spec)
MMX       0x00000001:0    EDX   bit 23  raw 0x1f8bfbff    MMX_STATE(EM/TS)
SSE       0x00000001:0    EDX   bit 25  raw 0x1f8bfbff    XMM_STATE(EM/OSFXSR)
POPCNT    0x00000001:0    ECX   bit 23  raw 0xfffa3223    NONE
AVX       0x00000001:0    ECX   bit 28  raw 0xfffa3223    XSAVE(OSXSAVE+XCR0)
```

Each column is independently checkable:

| Column | Meaning |
|---|---|
| `SOURCE` | which CPUID leaf and subleaf was read |
| `REG` | which register (EAX/EBX/ECX/EDX) holds the bit |
| `BIT` | which bit within that register |
| `RAW VALUE` | the register's value as actually returned |
| `OS-REQ (spec)` | what the *specification* says gates this capability |

You can verify any L1 verdict yourself: take `RAW VALUE`, shift right by `BIT`, mask the low bit. That
is exactly what TinyCPU did.

---

## The L2 reason codes

Because L2 is often not directly measurable, TinyCPU records *why* L2 has the value it has.

| Reason | What it means |
|---|---|
| `NO_OS_GATE` | no OS arbitration exists at all (GPR-only instruction sets) |
| `TRANSIENT_OS_MANAGED` | the `CR0.TS` lazy-save class — normal OS state, recovered automatically |
| `UNOBSERVABLE_PRIVILEGED` | a real gate exists but user mode cannot read it |
| `MEASURED` | the gate was actually observed |
| `LEAF_ABSENT` | the CPU declares no such CPUID leaf |
| `NOT_CHECKED` | detection did not run |

### Why `UNOBSERVABLE_PRIVILEGED` is the honest answer

The gates `CR0.EM`, `CR0.TS`, `CR4.OSFXSR` and `CR0.MP` are **privileged registers**. A user-mode
process cannot read them. Any tool that claims to have "measured" them from user mode is either lying
or is reading something else.

TinyCPU states the architectural gate and labels it `UNOBSERVABLE_PRIVILEGED`. It tells you what the
rule says, and admits it could not observe the current value.

### Why `MEASURED` appears only for AVX

For AVX, the gate state is stored in `XCR0`, and `XCR0` *can* be read from user mode — via `XGETBV` —
provided the CPU advertises `OSXSAVE`. So AVX is the one family where TinyCPU reports a genuine
measurement.

`XGETBV` raises `#UD` (killing the process) if `OSXSAVE` is not set, so TinyCPU only executes it after
verifying `CPUID.1:ECX[27]`. This is proven by fault injection in the test suite: a build with
`OSXSAVE` forced to zero is verified never to consult `XGETBV`.

---

## The four derivation rules

TinyCPU derives L3 from L1 and L2 using exactly four rules. They are printed by `--features` and in
`--report`.

| Rule | Applies to | L3 | Reason |
|---|---|---|---|
| **R1 — GPR-only** | POPCNT, BMI1, BMI2 | `L3 = L1` | `NO_OS_GATE` |
| **R3 — MMX state** | MMX | `L3 = L1` | `TRANSIENT_OS_MANAGED` |
| **R4 — XMM state** | SSE, SSE2, SSE3, SSSE3, SSE4.1, SSE4.2, AES-NI | `L3 = L1` | `UNOBSERVABLE_PRIVILEGED` |
| **R2 — AVX state** | AVX, AVX2, FMA | `L3 = L1 ∧ OSXSAVE ∧ (XCR0 & 0x6) == 0x6` | `MEASURED` |

### Why MMX and SSE are different rules

They are gated by different conditions:

* **MMX** touches MM/x87 state. Gated by `CR0.EM` and `CR0.TS`. **Not** gated by `CR4.OSFXSR`.
* **SSE** touches XMM state. Gated by `CR0.EM`, `CR4.OSFXSR` **and** `CR0.TS`.

`CR4.OSFXSR` applies to *XMM register operations only*. Collapsing both into "no OS gate" — as some
tools do — is wrong for both of them.

### Why AES-NI follows the SSE rule

AES-NI operates on XMM registers. Its gating is therefore the SSE gating, not something unique.

---

## Worked example: what a row tells you

```text
MMX             SUPPORTED       NOT_AVAILABLE   SUPPORTED       TRANSIENT_OS_MANAGED
```

Read left to right:

1. **`SUPPORTED`** — the MMX bit (CPUID.1:EDX[23]) is set.
2. **`NOT_AVAILABLE`** — there is no OS-managed state for MMX that this tool can query. This does *not*
   mean MMX is unusable.
3. **`SUPPORTED`** — derived as `L3 = L1`, so this process can execute MMX.
4. **`TRANSIENT_OS_MANAGED`** — the reason: MMX is in the `CR0.TS` lazy-save class, which the OS
   manages transparently.

---

## Worked example: AVX with the OS gate closed

```text
AVX             SUPPORTED       NOT_AVAILABLE   NOT_SUPPORTED   MEASURED
```

1. **`SUPPORTED`** — the CPU has AVX.
2. **`NOT_AVAILABLE`** — `OSXSAVE` is clear, so `XCR0` could not be read. The OS has not enabled the
   state.
3. **`NOT_SUPPORTED`** — the AVX rule requires the XCR0 check to pass, and it did not.
4. **`MEASURED`** — XCR0 was genuinely consulted; the answer is a measurement, not a guess.

**This is the situation where your AVX code will fault with an illegal instruction**, even though the
CPU "supports AVX".

---

## The integrity check

`--report` includes:

```text
# RULE INTEGRITY
--------------------------------------------------------------------------
  Capabilities with unassigned L2_REASON : 0
  Unrecognised rule dispatch errors     : 0
  Integrity verdict                     : consistent
```

* The first number counts capabilities that never received a rule. It must be **0**.
* The second counts capabilities whose rule id was not recognised. It must be **0**.
* If either is non-zero, the verdict reads `INCONSISTENT` and you should not trust the matrix.

This exists so that a capability added without a matching rule cannot silently appear as a confident
answer.

---

## Practical guidance

| If you see | Then |
|---|---|
| `L3 = SUPPORTED` for everything you need | safe to use |
| `L3 = NOT_SUPPORTED` with `L1 = SUPPORTED` | the CPU has it but the environment does not permit it — fix the OS/runtime side |
| `L3 = NOT_SUPPORTED` with `L1 = NOT_SUPPORTED` | the CPU genuinely lacks it — take a fallback code path |
| `L2 = NOT_AVAILABLE` | no OS gate concept applies; look at L3, not L2 |
| `NOT_CHECKED` anywhere | re-run detection (press `R` in the TUI) |

---

## Next

* [Tutorial 5 — Deep report and export](05-deep-report-and-export.md)
* [Tutorial 6 — Platform notes and troubleshooting](06-platform-notes.md)

---

**Author:** Lei Meng · **Email:** evangel2022@163.com
