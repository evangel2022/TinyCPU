# TinyCPU — License Decision Memo

> **⚠️ SUPERSEDED — 2026-12-13, task TINYCPU-FINAL-RELEASE-001**
>
> This document was produced by task `TINYCPU-RELEASE-PREP-001` and records the state **at that time**.
> Its findings about licensing and repository status are now historical.
>
> Since then the owner authorized **Apache License 2.0**: a `LICENSE` file exists at the repository
> root, both READMEs are updated, and public redistribution is no longer pending. See
> [`reports/FINAL-RELEASE/FINAL-DELIVERY-REPORT.md`](../FINAL-RELEASE/FINAL-DELIVERY-REPORT.md).
>
> The body below is preserved unchanged as an accurate record of that stage.

---

**Prepared for:** Lei Meng (evangel2022@163.com) — the licensor
**Prepared by:** DeepSeek Harness (documentation task TINYCPU-RELEASE-PREP-001)
**Date:** 2026-12-13
**Status:** **DECISION REQUIRED — no license has been selected**

---

## 1. Why this decision is blocking

TinyCPU currently has **no `LICENSE` file and no `NOTICE` file**, and none was created during this task
because that is an owner-only decision.

Under copyright law, **absence of a license does not mean "open"**. Without an explicit grant, default
copyright applies: others may not legally copy, modify, or redistribute the work. Publishing the source
publicly makes it *visible*, not *usable*.

That is why the release readiness verdict for this task cannot be `PASS` while this remains open, and
why the READMEs mark public redistribution as **pending license selection**.

---

## 2. What the decision actually controls

| Question | Without a license | With a license |
|---|---|---|
| May someone download and run the binary? | Arguably yes (implied by publication) | Explicitly yes |
| May someone read the source? | Yes, it is published | Yes |
| May someone modify and rebuild it? | **No** | Depends on the license |
| May someone redistribute it (or a fork)? | **No** | Depends on the license |
| May someone ship it inside a commercial product? | **No** | Depends on the license |
| Is there a patent grant? | **No** | Apache-2.0 and GPL-3.0 have one; MIT does not |
| Must derivative works stay open? | N/A | Only GPL-3.0 requires this |

---

## 3. The three candidate licenses

### 3.1 MIT License

**In one line:** do almost anything you like, just keep the copyright notice.

| Aspect | Detail |
|---|---|
| Reuse | maximal — anyone may use it in open or closed source |
| Redistribution | permitted, including in proprietary products |
| Modification | permitted, no obligation to publish changes |
| Patent provisions | **none** — no explicit patent grant |
| Compatibility | compatible with nearly everything, including GPL |
| Length | ~170 words — trivially readable |
| Attribution | must retain the copyright notice and permission notice |

**Advantages for TinyCPU**

* The lowest possible friction. Someone evaluating an assembly CPUID library wants to drop it in and
  move on.
* Widely understood; no legal review needed for most adopters.
* Maximises the chance the work is actually *used*, which for a diagnostic/educational project is
  usually the point.
* Compatible with every downstream license.

**Disadvantages**

* **No patent grant.** A contributor could theoretically assert patents against users. For a project
  that implements documented Intel/AMD CPUID behaviour this is a low but non-zero risk.
* No requirement that improvements come back — a company could fork silently and never contribute.
* Offers the author no protection against a competitor shipping a closed derivative.

---

### 3.2 Apache License 2.0

**In one line:** permissive like MIT, but with an explicit patent grant and more formal terms.

| Aspect | Detail |
|---|---|
| Reuse | permissive — open and closed source, commercial use permitted |
| Redistribution | permitted, with conditions |
| Modification | permitted; **must state changes** to modified files |
| Patent provisions | **yes** — explicit grant from contributors, plus a patent-retaliation clause |
| Compatibility | compatible with GPL-3.0; **not** compatible with GPL-2.0 |
| Length | ~10 KB — substantive document |
| Attribution | must retain notices; must include a copy of the license; must ship a `NOTICE` file if one exists |

**Advantages for TinyCPU**

* **The patent grant is the main argument.** CPU feature detection is close to patented silicon
  behaviour. An explicit grant from contributors plus a retaliation clause is meaningful reassurance
  for corporate adopters.
* Modification disclosure ("state changes") gives downstream users a trail — relevant here, where the
  code makes precise factual claims about hardware behaviour.
* The most "corporate-friendly" permissive license; many enterprises have pre-approved Apache-2.0 and
  will not need legal review.
* Requires a `NOTICE` file, which is a clean place to record authorship provenance.

**Disadvantages**

* Notably longer and more formal than MIT; most users will never read it.
* Incompatible with GPL-2.0-only projects.
* The `NOTICE` obligation adds a file maintainers must remember to update.

---

### 3.3 GNU GPL-3.0

**In one line:** strong copyleft — anyone who distributes a derivative must also release it under the
GPL.

| Aspect | Detail |
|---|---|
| Reuse | permitted, but derivatives must remain GPL-3.0 |
| Redistribution | permitted only under GPL terms — **closed-source distribution is not allowed** |
| Modification | permitted, but distributed changes must be published under GPL-3.0 |
| Patent provisions | **yes** — explicit patent grant with retaliation |
| Compatibility | strongly copyleft; incompatible with proprietary linking |
| Length | ~35 KB — the longest of the three |
| Attribution | must retain notices; must offer complete corresponding source |

**Advantages for TinyCPU**

* Guarantees that **improvements stay open**. Anyone shipping a modified TinyCPU must publish their
  changes.
* Prevents a company from taking the work, improving it, and closing it off.
* Strong patent grant as well.
* Signals a principled stance: this is a tool for users, not a component to be absorbed into a
  proprietary product.

**Disadvantages**

* **Severely limits adoption.** A company evaluating TinyCPU as a component of a commercial
  diagnostic suite cannot use it at all — the GPL would require releasing their product's source.
* For a **standalone end-user diagnostic tool**, the practical benefit of copyleft is limited: most
  users run the binary, they do not modify it. Copyleft protects against a scenario (a vendor shipping
  a closed fork) that may not be the author's main concern.
* The largest documentation burden and the most likely to be misunderstood.
* Incompatible with permissive-only downstream environments.

---

## 4. Side-by-side

| | MIT | Apache-2.0 | GPL-3.0 |
|---|---|---|---|
| Use in closed-source product | ✅ | ✅ | ❌ |
| Modify without publishing | ✅ | ✅ | ❌ |
| Redistribute a fork | ✅ | ✅ | ✅ (must stay GPL) |
| Explicit patent grant | ❌ | ✅ | ✅ |
| Modifications must be documented | ❌ | ✅ | ✅ |
| Text length | ~170 words | ~10 KB | ~35 KB |
| Adopter friction | lowest | low | high |
| Protects author from closed forks | ❌ | ❌ | ✅ |
| GPL-2.0-only compatible | ✅ | ❌ | ❌ |
| Attribution required | ✅ | ✅ | ✅ |
| `NOTICE` file needed | ❌ | ✅ | ❌ |

---

## 5. Recommendation

> ### Recommended: **Apache License 2.0**

**Reasons, in order of weight:**

1. **The patent grant is the deciding factor.** TinyCPU's entire purpose is to make factual claims
   about what a specific CPU can do. That is precisely the domain where an inadvertent patent claim is
   a realistic worry. Apache-2.0 gives every downstream user an explicit grant from contributors and a
   retaliation clause if anyone sues — MIT gives none of this.
2. **It remains commercially usable.** The project stays maximally useful: open-source users,
   hobbyists, and companies can all adopt it. GPL-3.0 would exclude a large share of realistic
   adopters for a project whose value is as a component.
3. **It fits the project's honesty culture.** Apache-2.0 requires modified files to be marked as
   modified. For a tool whose credibility rests on "we can prove this claim," a license that makes
   provenance traceable is aligned with the product's own values.
4. **The cost is small.** The "extra" obligations (state changes, carry a `NOTICE` file) are things
   this project should be doing anyway for a codebase that has produced 15+ phases of reports.

**Why not MIT:** the patent silence is a real gap, not a theoretical one, for hardware-adjacent code.

**Why not GPL-3.0:** copyleft protects against closed forks, but this is a standalone diagnostic
utility rather than a library embedded in products. The adoption cost is high and the benefit is
limited. It also conflicts with the goal of making a *useful, checkable* tool widely available.

**Caveat:** if your priority is instead to guarantee that any improved version of TinyCPU stays
public — for example, to prevent a commercial vendor from shipping a closed derivative — then GPL-3.0
is the correct choice, and that is a legitimate and defensible goal. This memo recommends Apache-2.0
on the assumption that broad adoption and low friction are the primary aims.

**This is a recommendation, not a decision.** The choice belongs to the author.

---

## 6. What happens once you decide

Whichever license is chosen, the release needs these steps (**not performed in this task**):

1. Add the `LICENSE` file with the full license text.
2. If Apache-2.0: add a `NOTICE` file recording the copyright holder.
3. Add a `Copyright (c) 2026 Lei Meng` line (or your preferred form) to the license header.
4. Update the "License Status" section of `README.md` and `README.zh-CN.md` to state the chosen
   license and remove the "pending" warning.
5. Optionally add an SPDX identifier to source file headers.
6. Re-run the documentation validation because the license sections changed.

**Until then, the current state stands:** no `LICENSE`, no `NOTICE`, no open-source claim, public
redistribution pending.

---

## 7. Decision record

| Field | Value |
|---|---|
| Decision | **PENDING** |
| Recommended option | Apache License 2.0 |
| Alternatives considered | MIT, GPL-3.0 |
| Decided by | Lei Meng |
| Date decided | — |
| Files this unblocks | `LICENSE`, `NOTICE`, README license sections, public release authorization |

---

**Prepared for Lei Meng · evangel2022@163.com**
