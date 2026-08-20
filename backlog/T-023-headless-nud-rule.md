# T-023 — Can a rule have no head terminal?

<!-- CONTRACT (binding):
  - One unit of work: the *what* and the *why*, ~1 page. Solution design belongs to a spec in
    `artefacts/{sprint}/`. Written once, then frozen — only Links may grow.
  - Lives at `backlog/T-NNN-{slug}.md` its whole life, IDs never reused. Boards *index* it, so
    it stays put across sprints.
  - The board position is the status, and it is carried in exactly one board: `backlog.md`
    until pulled, the sprint board once in flight.
  - DISSOLVES at `close-sprint` — a done ticket is deleted once its durable truth has
    graduated: decisions → `artefacts/{sprint}/sprint-decisions.md`, behaviour →
    `docs/behaviour.md`, user-visible change → `CHANGELOG.md`. Git history keeps the rest.
  - Writer: `plan`, or any run that spots something worth capturing.
-->

- **Summary:** A rule whose pattern begins with `_rep` or `_opt` has no head terminal, so the
  head-keyed nud table cannot hold it — "this rule matches the whole unit" is a different
  dispatch, not a missing case
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-021` (the trailing `_rep` it would consume). — **met**, shipped in sprint `pattern-slots` (2026-08-20); the ticket file dissolved at close, the record is the frozen board plus its ADRs

## Why

`_rule 1 _rep _collect _binddefer LINE _end   RUNLINE` — "a line is a sequence of deferred
items" — is the shape a whole-line or whole-program rule wants, and it is what
`examples/brainfck.prs` writes in its commented-out `RUNLINE` line.

It cannot be installed. `install_rule` derives `(role, head)` from `pattern[0]`
([build.ml:236](../lib/build.ml#L236)) and `grammar.nud` is a `StrMap` **keyed by that head**;
a `PRep`-led pattern offers nothing to key on and falls into the catch-all BuildError.

`T-021` and `T-022` were both read at some point as fixing this. Neither does: `T-021` lets a
`_rep` sit *last* in a pattern that still has a head, `T-022` only drops the `_pattern` wrapper.

## What

Decide whether a nud rule may dispatch without a head terminal, and on what.

The obvious cheap answer — a per-grammar *fallback* nud, tried when the current token has no nud
rule — does not deliver the motivating case: a Brainfuck line starts with `+`, `+` has a nud
rule, so the fallback never fires. What `RUNLINE` actually means is "this rule owns the whole
unit", which is a second dispatch mode above the Pratt loop rather than an entry in it. That is
the decision: reject the shape for good and say so in the error, or introduce a unit-level rule
role beside `Nud`/`Led` — with its own arbitration when several exist.

Weigh against ADR 0062 (the LL(1)/no-backtracking property) and ADR 0022 (grammar sprawl).

## Links

Found while speccing `T-016`/`T-010`/`T-021`
(`artefacts/pattern-slots/spec_follow-gate.md`). `examples/brainfck.prs`, the commented
`RUNLINE` rule. Related: `T-021`, `T-022`, `T-002` (EOL loses its privilege — the same
"what is a unit" question from the other side).
