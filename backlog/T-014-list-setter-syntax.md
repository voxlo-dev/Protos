# T-014 — What may be an lvalue? (`a[i] += v`, `m[i][j] = v`)

- **Summary:** Every writer (`=`, `+=` …, `++`/`--`, the list setter) binds a bare key, so a writer cannot compose with an accessor — `a[i] = v` exists only as its own overload, `a[i] += v` and `a[i]++` would each need another, and `m[i][j] = v` cannot be written at all; decide whether a slot can bind a *place* (key plus path)
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** none
- **Direction:** settled by ADR 0128 (`_bindplace`); the spec settles the details

## Why

Since ADR 0093 rules sharing a head form a group, so ProScript writes a list element with
`a[i] = v` — an overload of `[` beside the getter. That settles the setter's *syntax*, not the
question underneath: **what may stand in a writer's target position.**

- The writers take a `key` slot (`_bindkey`) — `=` (`key _TARGET "=" _VALUE`), the eight compound
  assignments `COMPOUND_M` builds, pre/post-increment, the setter. A `key` slot accepts a bare
  identifier; `a[i]` parses to a rule node over the getter, a *value*, so no writer can bind it.
- Overloading covers each writer × accessor pair with its own rule: `a[i] = v`, then `a[i] += v`
  and seven siblings, `a[i]++`, `--a[i]` — a matrix that grows with both sides, and the compound
  assignments already made the writer side eight rules wider.
- A nested target cannot be expressed that way at all: in `m[i][j] = v` the setter's lead is
  `m[i]`, a value, with nothing to write back into.

## What

Decide whether Protos gets places as a slot sort, and how.

- **A third bind sort** beside `_bind`/`_bindkey` (a `_bindplace`): the slot binds a key plus an
  index path, every writer takes a place, every accessor yields one, and the core gains a way to
  write through a path (an extension of `_setnth`'s write-back, ADR 0078). Interacts with ADR 0064's
  guard (a rule node in a place position).
- **Keep keys as the only lvalue** and accept the per-pair overloads as the form, written down as a
  decision.

A place's key resolves like any key, innermost namespace out to the dict (ADR 0101); a writer
taking a place keeps the `_`-prefix convention for its own slots.

## Links

ADR 0093 (rule groups), ADR 0064, ADR 0078, ADR 0101, `corpus/list-set`,
`corpus/rule-group-setter`, `examples/proscript.prs` (`COMPOUND_M`, the setter).
