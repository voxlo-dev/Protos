# T-011 — The slot sort belongs in the pattern, not in a declaration (`_type` dissolves)

- **Summary:** `_type <key> <sort>` declares a sort globally per key, but the sort is a property of *the rule*; move it into the pattern and `_type`, the `types` registry and the declare-once BuildError all disappear
- **Category:** decision
- **Importance:** high
- **Effort:** M
- **Depends on:** none technically — but it supersedes ADR 0040, which is young

## Why

`_type <key> <sort>` (ADR 0040) declares a slot's sort once, globally, per key. But the sort is a
property of *the rule*, not of the key — it works today only because every ProScript slot key
happens to have exactly one role. The design already contradicts itself here: `defer` and `typ`
are both fields of `slot` ([types.ml:109](../lib/types.ml#L109)) and both are binding modes, yet
`_binddefer` is spelled **at the use site** while key-ness is declared globally. `_binddefer` is
the precedent; `_type` is the outlier.

The payoff is coherence plus one new capability (collect on keys, and the separator syntax
`T-010` wants), not a missing ability — and it reopens ADR 0040 immediately after it landed. Note
it would **supersede, not revert** 0040: that ADR's real win was killing the pre-seeding wart
(`OPD = nop`, `LIST = 0`), and the wart stays dead, because the sort then comes from the pattern
instead of the key's current dict value. Do it when the meta layer is opened anyway.

**This is the hinge ticket.** `T-007`, `T-009`, `T-010`, `T-014` and parts of `T-015` all wait on
the answer here.

## What

Sort in the pattern, arity as an orthogonal prefix:

- `_bind X` (one deref, the default) · `_bindkey X` (no deref) · `_binddefer X` (do not evaluate,
  re-wrap)
- `_collect <elem-sort> _bind X` replaces `_bindcollect X`, and composes:
  `_collect … _bindkey X` — collecting a variable number of **keys** is not expressible today
  at all
- `_type` disappears entirely, and with it the `types` registry and the declare-once BuildError

**Three findings that constrain it**, established before it was parked:

- **`_bind`'s default must be today's `TNil`, not today's `TValue`.** `coerce TValue` rejects
  sequences ([eval.ml:41](../lib/eval.ml#L41)) — that is why `ITSEQ`/`PVAR`/`SVAL`/`PRINT`/`VAL`/`STMT`
  are all `nil`, and why `print " hi "` failed until `PRINT` was widened. A `value` default
  rebuilds that bug. So `TValue` and `TNil` **merge**; what is lost ("must be a scalar") the core
  ops check anyway.
- **Only three of the four forms are modes.** `_bind`/`_bindkey`/`_binddefer` are distinct
  *operations*; an `_ntmacro` would be `coerce`'s deref plus a tag check — a check in mode's
  clothing. Worth having as sugar (it keeps [parse.ml:236](../lib/parse.ml#L236)'s "literal into a
  macro slot" a parse error), but it belongs to the convenience layer, not the core set.
- **The element sort must be spelled, not inferred.** `corpus/string-as-chars` collects codepoints
  into a *string*, and the deciding case is `chars[ ]` — **empty**, so there is no element to
  infer from, and an empty string must still be distinguishable from an empty list. Same reason
  ADR 0037 puts the tag on the value. Hence `_collect char _bind CHARS`, not bare `_collect`.

## Links

Old `docs/backlog.md` item 11 ("BACKLOG 11"). ADR 0040 (superseded by this), ADR 0037.
Related: `T-007`, `T-009`, `T-010`, `T-014`, `T-015`.
