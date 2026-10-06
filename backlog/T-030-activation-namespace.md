# T-030 — A rule activation has no namespace of its own

- **Summary:** A rule's slots bind under their NT names in the one global dict, so every inner activation clobbers the outer one — nested `while` is broken today, and so are recursive macros
- **Category:** decision
- **Importance:** high
- **Effort:** M
- **Depends on:** none

## Why

The collision is not between two lexical blocks but between **two activations of the same rule**.
A rule binds its slots under fixed keys (`ACC`, `OP`, `EVAL_M`, …); activated inside itself, both
activations write the same keys. ProScript and the corpus already show it:

- `examples/proscript.prs` says it in so many words above `IF_ELSE_M`: `while` runs through
  `WHILE_M` and shares `ACC`/`EVAL_M`/`WBODY_M` globally, so nesting breaks. Not only recursion —
  nested `while` is broken today, which is why `if` and `for` drive `_whilenot0` directly instead
  of building on `while`.
- `IF_ELSE_M` pays for it visibly: `RUNIF = ACC` exists only to rescue the condition before the
  body clobbers `ACC`; `RUNELSE`/`IFRES` are just as exposed.
- `corpus/recursion` passes **because of** the globality: its notes say `N` is shared global
  state, and the expected output depends on every frame seeing the same `N`.

The `( TEMP = ACC )` rescues in `<=`/`>` look similar but are a different defect — one binding
step reading its own writes — and are `T-034`.

Half the machinery exists: `Frame` has push/pop, a depth counter and an identity
(`lib/frame.ml`) — what is missing is a binding table in it. The price is not implementation but
a commitment against konzept §1.1: "the frame stack is not addressable, not in the dict". A frame
with bindings is exactly that.

## What

Decide whether an activation gets its own namespace — and if so, which.

Two axes, answerable independently:

- **What is local?** All keys · only the slot names of a rule activation · only explicitly
  declared ones. The middle option fixes exactly the observed cases, leaves `_store N 4` global
  and needs **no new surface** — which makes it the starting point, not the verdict.
- **Resolved dynamically or lexically?** The hard test is `_binddefer`: `AND_M`, `OR_M` and
  `WHILE_M`'s `run EVAL_M` execute deferred, foreign code in a *different* frame. Dynamic is cheap
  and fits the language (macros are values, `cap` freezes the grammar, not bindings); lexical
  means closures and is a project of its own.

**Measure, don't estimate:** every corpus case dumps the dict (`out.dict`), so a scope change is
visible across all 61 cases. `corpus/recursion` has to be *rewritten*, not re-blessed — today it
tests the globality itself.

**Not in scope:** the surface question (is a block a scope, is there visible scope syntax at
all) — that is `T-031`. This ticket decides the engine.

## Links

`examples/proscript.prs` (`WHILE_M`, `IF_ELSE_M`), `corpus/recursion`, konzept §1.1 and §6.1,
ADR 0073 (a macro yields the value of its last unit). Related: `T-031` (surface), `T-032`
(functions), `T-034` (binding reads its own writes).
