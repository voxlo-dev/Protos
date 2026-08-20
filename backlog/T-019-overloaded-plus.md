# T-019 — `+` overloads on the sort of its operands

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

- **Summary:** `" a " + " b "` is a RunError — with `_typeof` available, `ADD_M` can dispatch on its operands' sort and concatenate strings and lists instead of failing
- **Category:** feature
- **Importance:** medium
- **Effort:** S (the dispatch) + M (the concatenation itself)
- **Depends on:** `T-018` — **met**, shipped in sprint `pattern-slots` (2026-08-20); the ticket file dissolved at close, the record is the frozen board plus its ADRs

## Why

`ADD_M` is `_add ACC OP` ([examples/proscript.prs:58](../examples/proscript.prs#L58)) and `_add`
coerces both operands through `TValue`, which rejects sequences — so `" a " + " b "` raises. The
obvious reading of `+` on two strings is concatenation, and users will write it.

This is the first real demonstration that `_typeof` buys something beyond a nil test: a rule macro
that *branches on the sort of what it was handed*. It is also the cheapest honest proof that the
sprint's "sorts are first-class" thesis reaches user-facing syntax, not just the meta layer.

Kept out of the `pattern-slots` sprint on purpose — it is downstream of `T-018`, and its second
half is not a dispatch problem at all (see below).

## What

`ADD_M` inspects both operands with `_typeof` and picks a branch: two numbers → `_add` as today;
two strings → string concatenation; two lists of the same element sort → list concatenation.
Mixed or unsupported combinations keep raising, with a message that names both sorts.

**The dispatch is the small half.** There is no sequence-concatenation primitive in the core:
`_append` takes a single *element* ([eval.ml:146](../lib/eval.ml#L146)), which `T-015` already
lists as a gap. So the concatenating branch must either be written as a character/element loop in
ProScript (O(n), and it must preserve the element tag so an empty result is still a *string*
rather than an empty list — ADR 0037), or `T-015`'s core-side fix lands first and this ticket
consumes it. That choice belongs to the spec, and the answer likely decides whether this ticket
should be merged into `T-015` instead.

Open alongside: whether `+` on a list and an element should append rather than raise. Convenient,
but it makes `+` non-associative in a way string and list concatenation are not, so it is a
separate decision rather than an obvious freebie.

## Links

ADR 0037 (an empty sequence still knows what it is a sequence of). Related: `T-018` (the
prerequisite), `T-015` (owns the missing concatenation primitive).
