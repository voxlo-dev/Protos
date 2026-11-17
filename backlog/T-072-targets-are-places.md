# T-072 — An effect op's target is whatever evaluates to a place

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `_store`, `_del`, `_local`, `_read`, `_setnth` and `_cap` read their target off the shape of the operand node; make the target an evaluated place, so an op needs only values
- **Category:** refactor
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

`Eval.target_of` matches the operand node: a bare key names itself, `_get X` the place held in
`X`, anything else is an error. That is a second operand resolution beside `coerce`, and it is
what keeps these six ops from being expressed as "sorted slots plus a native body": a primitive
bound in the dict receives values, not nodes. Both legal shapes already *evaluate* to a place
(`NKey` and `_get` yield `Place`), and konzept §1.4 states the rule as "the target must be a
place". The structural match also carries a dead arm, a cast being transparent in target position,
left from the write-back ADR 0072 removed; nothing in the corpus, the examples or the tests uses
it.

The refactoring is valid under both kernel models of `T-036` and is the precondition for its
calling convention.

## What

- A target operand is evaluated without the rvalue deref and must be a place; a non-place is a
  RunError that names what it got.
- The cast arm is gone.
- Evaluation order as today: the value operand first, then the target.
- `_setnth` evaluates its first operand once.
- The corpus stays green; cases that pinned "a store target cannot be a …" errors are reviewed
  one by one, since some of those targets become legal.

## Links

`artefacts/minimal-kernel/kernel-review.md` (§5, R1), `T-036`, ADR 0071, 0128.
