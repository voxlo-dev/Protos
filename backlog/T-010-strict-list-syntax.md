# T-010 — Strict separated-list syntax: the comma stops being optional

- **Summary:** The comma is optional-separator sugar today, so nothing rejects a malformed list; a strict grammar needs a FIRST-gated optional leading value, which `_opt` cannot express
- **Category:** feature
- **Importance:** low
- **Effort:** M
- **Depends on:** `T-011` — its `_opt`-separated collect wants exactly that `_collect` split

## Why

ADR 0016 was closed `accepted` in `sequences-types` — the comma stays **optional** separator
sugar, so `[ a b ]`, `[ a, b ]` and `[ a, b, ]` are all valid and nothing rejects a malformed
list. The strict grammar needs an **optional leading value**, gated by "a value follows"
(FIRST/FOLLOW), which `_opt` cannot express: it is terminal-gated on purpose, for LL(1)
(ADR 0014).

Deferred because none of the three pieces below got cheaper from anything `sequences-types`
built, and the sprint's meta-layer budget went to `_quote` and the token spans. Adding a fourth
pattern element in the same sprint is the sprawl ADR 0022 warns about by name.

## What

Three pieces of new construction, itemised so the next attempt starts from a shape:

- a FIRST-gated sub-pattern construct, `_end`-closed per project convention — a *fourth* pattern
  element next to `_opt`/`_rep`/`_quote`
- concatenation of several `_bindcollect` slots sharing one `dst`; [eval.ml:227](../lib/eval.ml#L227)
  currently lets the last write win
- an absent `_opt` binding an **empty sequence** rather than `Nil` for collect slots

## Links

Old `docs/backlog.md` item 10 ("BACKLOG 10"). ADR 0016, ADR 0014, ADR 0022. Related: `T-007`,
`T-011`.
