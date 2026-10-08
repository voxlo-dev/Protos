# T-014 — What may be an lvalue? (`a [ i ] ++`, `m [ i ] [ j ] = v`)

- **Summary:** Every writer (`=`, `++`/`--`, the list setter) binds a bare key, so a writer cannot compose with an accessor — `a [ i ] = v` exists only as its own overload, `a [ i ] ++` would need another, and `m [ i ] [ j ] = v` cannot be written at all; decide whether a slot can bind a *place* (key plus path)
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-030`

## Why

Since ADR 0093 rules sharing a head form a group, so ProScript writes a list element with
`a [ i ] = v` — an overload of `[` beside the getter. That settles the setter's *syntax*, not the
question underneath: **what may stand in a writer's target position.**

- The writers take a `_bindkey` slot — `=` (`_bindkey VAR " = " …`), post-increment
  (`_bindkey VAR " ++ "`), the setter. `_bindkey` accepts a bare identifier; `a [ i ]` parses to a
  rule node over the getter, a *value*, so no writer can bind it.
- Overloading covers each writer × accessor pair with its own rule: `a [ i ] = v`, then
  `a [ i ] ++`, `-- a [ i ]`, a future `a [ i ] += v` — a matrix that grows with both sides.
- A nested target cannot be expressed that way at all: in `m [ i ] [ j ] = v` the setter's lead is
  `m [ i ]`, a value, with nothing to write back into.

## What

Decide whether Protos gets places as a slot sort, and how.

- **A third bind sort** beside `_bind`/`_bindkey` (a `_bindplace`): the slot binds a key plus an
  index path, every writer takes a place, every accessor yields one, and the core gains a way to
  write through a path (an extension of `_setnth`'s write-back, ADR 0078). Interacts with ADR 0064's
  guard (a rule node in a place position).
- **Keep keys as the only lvalue** and accept the per-pair overloads as the form, written down as a
  decision.

Which namespace a place's key resolves in is `T-030`'s answer; nested paths lean on `T-009`
(rank ≥ 2 sequences).

## Links

Old `docs/backlog.md` item 14 ("BACKLOG 14"). ADR 0093 (rule groups), ADR 0064, ADR 0078,
`corpus/list-set`, `corpus/rule-group-setter`. Related: `T-009`, `T-030`.
