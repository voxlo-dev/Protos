# T-023 — Can a rule have no head terminal?

- **Summary:** A rule whose pattern begins with `_rep` or `_opt` has no head terminal, so the
  head-keyed nud table cannot hold it — "this rule matches the whole unit" is a different
  dispatch, not a missing case
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

`_rule 1 _rep _collect _binddefer LINE _end   RUNLINE` — "a line is a sequence of deferred
items" — is the shape a whole-line or whole-program rule wants, and it is what
`examples/brainfck.prs` writes in its commented-out `RUNLINE` line.

It cannot be installed. `Build.install_rule` derives `(role, head)` from `pattern[0]` and
`grammar.nud` is a `StrMap` **keyed by that head**; a `PRep`-led pattern offers nothing to key on
and is rejected with a BuildError that points here.

A trailing `_rep` does not help — it still needs a head in front. `_unit` (ADR
0082/0086) does not either: it marks a rule as a statement, but the rule is still found by its
head.

## What

Decide whether a nud rule may dispatch without a head terminal, and on what.

The obvious cheap answer — a per-grammar *fallback* nud, tried when the current token has no nud
rule — does not deliver the motivating case: a Brainfuck line starts with `+`, `+` has a nud
rule, so the fallback never fires. What `RUNLINE` actually means is "this rule owns the whole
unit", which is a second dispatch mode above the Pratt loop rather than an entry in it. That is
the decision: reject the shape for good and say so in the error, or introduce a unit-level rule
role beside `Nud`/`Led` — with its own arbitration when several exist, and a defined relation to
`_unit`.

Weigh against ADR 0062 (the LL(1)/no-backtracking property) and ADR 0022 (grammar sprawl).

## Links

`artefacts/pattern-slots/spec_follow-gate.md`. `examples/brainfck.prs`, the commented `RUNLINE`
rule. ADR 0079 (a unit is a maximal Pratt parse — the same "what is a unit" question from the
other side), ADR 0082/0086 (`_unit`).
