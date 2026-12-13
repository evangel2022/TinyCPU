# TinyCPU P6-A — Rule Integrity

**Scope:** the two rule-integrity defects the P6.0 audit identified, how they were fixed, and how each fix is proven.

Markers: **FACT** · **INFERENCE** · **ASSUMPTION** · **NOT_VERIFIED**.

---

## 1. Defect 1 — `L2R_UNSET` could survive silently

### 1.1 P5.2 behaviour [FACT]

`capability.asm:202` initialised every capability's `CAP_L2_REASON` to `L2R_UNSET`, and each rule branch was responsible for overwriting it. Nothing ever verified that every capability got a reason. A 15th capability added without a corresponding branch would keep `L2R_UNSET` and — because the reason is only *displayed*, not *gated on* — the tool would print a row with a blank/`UNSET` reason while the verdict still looked authoritative.

**[FACT]** `grep UNSET tests/` returned **zero matches** in P5.2: no test asserted its absence.

### 1.2 P6-A fix [FACT]

A final integrity sweep at the end of `tc_cap_build` walks all `CAP_COUNT` records and counts any still carrying `L2R_UNSET`:

```
.unset_loop:
        cmp     dword [r13 + CAP_L2_REASON], L2R_UNSET
        jne     .unset_next
        inc     ebx                     ; count it
.unset_next:
        add     r13, CAP_SIZE
```

The count is published as `g_cap_unset_count` and must be **0** for a healthy run.

### 1.3 Proof [FACT]

| Test | Assertion | Result |
|---|---|---|
| **D1** | all 14 capability rows carry a concrete L2 reason | **PASS** |
| **D2** | no capability reports `UNSET` | **PASS** |

**[FACT]** Live matrix confirms 14/14 rows end in a real reason token (`TRANSIENT_OS_MANAGED`, `UNOBSERVABLE_PRIVILEGED`, `NO_OS_GATE`, `MEASURED`).

---

## 2. Defect 2 — unknown rule fell through to `RULE_BIT_ONLY`

### 2.1 P5.2 behaviour [FACT]

```asm
        cmp     eax, RULE_AVX_STATE
        je      .rule_avx
        cmp     eax, RULE_MMX_OSSTATE
        je      .rule_mmx
        cmp     eax, RULE_XMM_OSSTATE
        je      .rule_xmm
        ; fall through: RULE_BIT_ONLY          <-- the defect
        jmp     .rule_bit_only
```

Any unrecognised rule id — a typo, a future rule added to the table but not to the dispatch, or a corrupted table — silently produced **`NO_OS_GATE`**, the *most permissive* verdict in the model. A capability would be reported as having no OS gate at all, and nothing would indicate the rule was never understood.

**[INFERENCE]** This is the same failure mode as the original P5 defect: a default value masking a missing branch. P5.2 fixed the SSE/MMX *classification* but left this *mechanism* in place.

### 2.2 P6-A fix [FACT]

All four rules are now compared explicitly, and a fifth branch rejects anything else:

```asm
        cmp     eax, RULE_AVX_STATE
        je      .rule_avx                 ; unchanged P5 path, must stay first
        cmp     eax, RULE_MMX_OSSTATE
        je      .rule_mmx
        cmp     eax, RULE_XMM_OSSTATE
        je      .rule_xmm
        cmp     eax, RULE_BIT_ONLY
        je      .rule_bit_only
        jmp     .rule_unknown             ; no fall-through any more
```

The rejection branch:

```asm
.rule_unknown:
        mov     dword [r14 + CAP_L2], ST_NOT_AVAILABLE
        mov     dword [r14 + CAP_L3], ST_NOT_AVAILABLE
        or      dword [r14 + CAP_FLAGS], CAPF_RULE_UNKNOWN
        mov     dword [g_cap_rule_errors], 1
        jmp     .next_rule
```

**[FACT] Two independent signals fire:**
1. `CAPF_RULE_UNKNOWN` on the record and `g_cap_rule_errors = 1` globally
2. `CAP_L2_REASON` is **deliberately left at `L2R_UNSET`**, so the §1 sweep *also* fails

Refusing to derive is the correct behaviour: a verdict that cannot be justified must not be produced.

### 2.3 Proof by fault injection [FACT]

The task requires the unknown-rule path be proven by injection, not inspection. A variant was compiled in `build/p6a/inj/` with the MMX row's rule id replaced by `777`:

```asm
dd  LEAF_1, 0, CAPREG_EDX, 23, 777, OSREQ_MMX_STATE, CAP_DEP_NONE
```

| Test | Kind | Assertion | Result |
|---|---|---|---|
| **E1** | INJECT | injected variant builds | **PASS** |
| **E2** | INJECT | MMX row is **not** reported as `NO_OS_GATE` | **PASS** |
| **E3** | INJECT | process survives (clean refusal, exit 0) | **PASS** |

**[FACT] E2 is the decisive check:** in P5.2 this variant would have produced `MMX … NO_OS_GATE … SUPPORTED`. Under P6-A the row does not claim `NO_OS_GATE`.

---

## 3. The four P5.2 rules are unchanged

**[FACT]** P6-A did **not** alter any rule semantics:

| Rule | Capabilities | L3 derivation | Changed in P6-A? |
|---|---|---|---|
| `RULE_AVX_STATE` | AVX, AVX2, FMA | `L1 ∧ OSXSAVE ∧ (XCR0&0x6)==0x6` | **No** — checked first, byte-identical logic |
| `RULE_MMX_OSSTATE` | MMX | `L3 = L1` | **No** |
| `RULE_XMM_OSSTATE` | SSE…SSE4.2, AES-NI | `L3 = L1` | **No** |
| `RULE_BIT_ONLY` | POPCNT, BMI1, BMI2 | `L3 = L1` | **No** |

**[FACT]** `src/features.asm` was **not modified** (SHA256 `3B701DF4…` unchanged), so the `XGETBV` OSXSAVE guard is untouched. **[FACT]** AVX fault injection still passes: **Windows 8/8, Linux 9/9, `PROVEN`** on both.

**[FACT]** P5.2 `L2_REASON` semantics unchanged — the same 7 codes, the same per-capability mapping; verified by regression tests D2/D2b/D2c/D2d passing on P6-A.

---

## 4. Residual rule-integrity gaps

| # | Gap | Marker |
|---|---|---|
| R1 | `RULE_AES_GPR = 99` remains as a retired sentinel; a future author who *uses* it would now hit `.rule_unknown` (correct, but the constant still exists) | **FACT** |
| R2 | The integrity sweep runs inside `tc_cap_build`; it does **not** fail the process — it publishes a count and relies on tests. A release gate must assert `g_cap_unset_count == 0` | **FACT** |
| R3 | `g_cap_unset_count` and `g_cap_rule_errors` are **not** printed in `--report`; they are asserted by tests only | **NOT_VERIFIED** in output |
| R4 | The injected variant proves rejection for one bogus id; behaviour for other magnitudes (negative, > CAP_COUNT) follows the same code path but was not individually injected | **INFERENCE** |
