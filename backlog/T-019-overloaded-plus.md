# T-019 — `+` overloads on the sort of its operands

- **Summary:** `" a " + " b "` is a RunError — with `_typeof` available, `ADD_M` can dispatch on its operands' sort and concatenate strings and lists instead of failing
- **Category:** feature
- **Importance:** medium
- **Effort:** S (the dispatch) + M (the concatenation itself)
- **Depends on:** none

## Why

`+` is `_add ACC OP` (`examples/proscript.prs`, the arithmetic section) and `_add` accepts only
numbers — so `" a " + " b "` raises `arithmetic on a non-value`. The
obvious reading of `+` on two strings is concatenation, and users will write it.

This is the first real demonstration that `_typeof` buys something beyond a nil test: a rule macro
that *branches on the sort of what it was handed*. It is also the cheapest honest proof that "sorts
are first-class" (ADR 0065/0067) reaches user-facing syntax, not just the meta layer.

## What

`ADD_M` inspects both operands with `_typeof` and picks a branch: two numbers → `_add` as today;
two strings → string concatenation; two lists of the same element sort → list concatenation.
Mixed or unsupported combinations keep raising, with a message that names both sorts.

**The dispatch is the small half.** There is no sequence-concatenation primitive in the core:
`_append` takes a single *element* (`seq_op` in `eval.ml`), which `T-015` lists as a gap. So the concatenating branch must either be written as a character/element loop in
ProScript (O(n), and it must preserve the element tag so an empty result is still a *string*
rather than an empty list — ADR 0037), or `T-015`'s core-side fix lands first and this ticket
consumes it. That choice belongs to the spec, and the answer likely decides whether this ticket
should be merged into `T-015` instead.

Open alongside: whether `+` on a list and an element should append rather than raise. Convenient,
but it makes `+` non-associative in a way string and list concatenation are not, so it is a
separate decision rather than an obvious freebie.

## Links

ADR 0037 (an empty sequence still knows what it is a sequence of), ADR 0067 (`_typeof`).
Related: `T-015` (owns the missing concatenation primitive).
