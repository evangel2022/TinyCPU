# TinyCPU P6-B — Hypervisor Enumeration

Markers: **FACT** · **INFERENCE** · **ASSUMPTION** · **NOT_VERIFIED**.

---

## 1. The gate (inherited from P6-A, unchanged in semantics)

**[FACT]** `tc_hv_collect` re-implements the P6-A gate in the exact required order, because this is the function that actually reads the hypervisor namespace:

```
1. if CPUID.0:EAX < 1                        -> UNKNOWN, nothing read
2. read CPUID.1 ; test ECX[31]
3. if bit == 0                               -> NOT_DETECTED, namespace NEVER read
4. read CPUID.0x40000000                     (legal only because bit == 1)
5. if EAX < 0x40000000                       -> HV_UNIDENTIFIED (refuses to interpret)
6. if EBX|ECX|EDX == 0                       -> HV_UNIDENTIFIED
7. if EBX not 4 printable ASCII              -> HV_UNIDENTIFIED
8. otherwise                                 -> DETECTED
```

**[FACT] Step 3 is proven, not merely coded:** injection H2 sets `ECX[31]=0` while still supplying a valid `0x40000000` entry, and asserts both that the state is `NOT_DETECTED` **and** that `TV_MAX_LEAF`/`TV_VENDOR_B` remain zero — i.e. the namespace was never consulted.

**[FACT] Step 4's precondition was wrong in an earlier revision.** The code required `max_basic >= 0x40000000`, but the hypervisor namespace lives **above** the basic range by design (real CPUs report max basic `0x20`). That check would have disabled hypervisor detection on every real machine. It was removed; the only architectural precondition is the present bit, which is exactly what the SDM requires.

**[NOTE]** This removal is deliberate and does **not** weaken the gate: the present bit remains the sole licence to read the namespace, and step 1 still protects the leaf-1 read itself.

---

## 2. Status vocabulary

**[FACT]** Four states, distinct:

| Code | Meaning |
|---|---|
| `TCH_DETECTED` | namespace readable and vendor identified |
| `TCH_NOT_DETECTED` | present bit clear — **"no signal", NOT "bare metal"** |
| `TCH_HV_UNIDENTIFIED` | present, but vendor signature unusable |
| `TCH_UNKNOWN` | could not probe within safe bounds |

**[FACT]** The rendered text preserves the distinction:

```
State         : NOT_DETECTED (no hypervisor-present signal; NOT a bare-metal claim)
State         : HV_UNIDENTIFIED (present, vendor signature unusable)
```

**[FACT]** `DETECTED` here is **not** the same as `ENVV_HYPERVISOR` in the P6-A environment layer; the P6-A layer owns the environment class, and P6-B records the namespace-level evidence. Both derive from the same present bit, so they agree on this machine.

---

## 3. What is collected

**[FACT]** `struct tc_hv`:

| Field | Value |
|---|---|
| `TV_STATE` | `TCH_*` |
| `TV_PRESENT_BIT` | `CPUID.1:ECX[31]` exactly as observed |
| `TV_MAX_LEAF` | `0x40000000:EAX` as reported |
| `TV_VENDOR_B/C/D` | the three 4CC dwords |
| `TV_FLAGS` | `LEAF_WHITELISTED`, `MAXLEAF_SANE`, `TRUNCATED` |

**[FACT] Live capture on this machine:**

```
State         : DETECTED
Present bit   : CPUID.1:ECX[31] = 1
Max HV leaf   : 0x4000000c
Vendor (4CC)  : Microsoft Hv
```

**[FACT]** Both platforms agree: native Windows reports `0x4000000c`, WSL2 reports `0x4000000b`, both with vendor `Microsoft Hv`. **[INFERENCE]** Consistent with the machine running under Hyper-V with WSL2 as a nested guest — but see §4: the tool does **not** draw that conclusion for the user.

---

## 4. The vendor-string rule (explicitly enforced)

**[FACT]** The report prints, verbatim below the vendor line:

```
NOTE: the vendor string above is RAW IDENTIFICATION EVIDENCE only. It is not
      interpreted as WSL / a container / Hyper-V / a specific VM product.
      No hypervisor leaf beyond 0x40000000 was read (whitelist empty in P6-B).
```

**[FACT] The whitelist is deliberately empty.** Leaf `0x40000001` ("interface signature") has a vendor-specific layout. Interpreting it would be exactly the "vendor string → product" overreach the brief forbids, so P6-B records only how many leaves *could* be read (`TV_FLAGS & TVF_TRUNCATED`) without reading them.

**[FACT] Test D5 asserts this note is present**, so the disclaimer cannot silently disappear in a later change.

**[FACT]** No hypervisor leaf is enumerated or brute-forced. The namespace is never walked.

---

## 5. Boundary handling

**[FACT]** The reported bound `0x40000000:EAX` is sanity-checked (`>= 0x40000000`); injection H5 supplies `0x00000010` and the tool returns `HV_UNIDENTIFIED` rather than trusting it.

**[FACT]** `TCP_MAX_HV_LEAVES` (8) bounds how many leaves could ever be recorded; the count is derived from the reported bound and clamped, never used as a loop bound over raw CPUID reads.

**[FACT]** Injection H6 (`max=0x0`) confirms no leaf is read at all when even leaf 1 is out of bounds.

---

## 6. NOT_VERIFIED

| # | Item | Why |
|---|---|---|
| N1 | `present bit = 0` on real hardware | this machine always reports a hypervisor; **only the double exercised it** |
| N2 | `HV_UNIDENTIFIED` on real hardware | only the double exercised it |
| N3 | VMware / VirtualBox / KVM vendor strings on real hosts | only `Microsoft Hv` observed |
| N4 | Correctness of any leaf beyond `0x40000000` | deliberately not read |
| N5 | Nested-virtualization reporting | not tested; the tool reports one present bit, not a chain |

**[FACT] N1 and N2 are the important disclosures:** the `NOT_DETECTED` and `HV_UNIDENTIFIED` branches were executed only against the table-driven double. Their logic is verified, but they have **not** been observed on real hardware, and this report does not claim otherwise.
