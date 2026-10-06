# T-014 — What may be an lvalue? (`a [ i ] = v`, `a [ i ] ++`)

- **Summary:** Every writer (`=`, `++`/`--`, the list setter) binds a bare key, so a list element cannot be assigned or incremented through `a [ i ]` — ProScript writes with `a ( i ) = v` as a stopgap; decide whether a slot can bind a *place* (key plus path)
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

ProScript reads a list element with `a [ i ]` but writes it with `a ( i ) = v`
(`examples/proscript.prs`, the section marked as a temporary form). The asymmetry is forced, not
chosen: one led rule per token wins (`Grammar.install` prepends, `led_loop` takes the head of the
list, ADR 0062), so a setter on `[` would not extend the getter, it would replace it. `(` was free
on the led side, so the setter went there.

The setter syntax is the visible symptom. The question underneath is **what may stand in a
writer's target position**:

- The writers take a `_bindkey` slot — `=` (`_bindkey VAR " = " …`), post-increment
  (`_bindkey VAR " ++ "`) and the setter itself. `_bindkey` accepts a bare identifier; `a [ i ]`
  parses to a rule node over the getter, a *value*, so no writer can bind it however the `[`
  rules are arranged.
- Merging get and set into one `[` rule with an `_opt` tail is possible now — `_typeof` tells an
  absent `_opt` (Nil, id 0) from a value (ADR 0067) — and it would fix `a [ i ] = v`. It does
  nothing for `a [ i ] ++`, and it spends the one led slot on `[` before the real question is
  asked.
- So the real shape is a **compound lvalue**: a slot that binds a place — a key plus a path into
  it — rather than a key or a value. Every writer would take it: `=`, `++`/`--`, a future `+=`,
  and the setter.

## What

Decide whether Protos gets places as a slot sort, and how.

Known options:

- **A third bind sort** beside `_bind`/`_bindkey` (a `_bindplace`): the slot binds a key plus an
  index path, and the core gains a way to write through one. Interacts with ADR 0064's guard
  (a rule node in a place position) and with `_setnth`'s write-back (ADR 0078).
- **Keep keys as the only lvalue** and accept the `( )` setter as the permanent form, written
  down as a decision rather than left as a stopgap.
- **Ordered choice on led rules**, so `[` can carry both a getter and a setter. Costs the LL(1),
  no-backtracking property `parse.ml` relies on throughout, and still does not make `a [ i ] ++`
  work on its own.

Once decided, the ProScript syntax swap is small; `corpus/list-set` pins today's form.

## Links

Old `docs/backlog.md` item 14 ("BACKLOG 14"). ADR 0062 (one led rule per token), ADR 0064,
ADR 0067 (`_typeof`), ADR 0078, ADR 0015, `corpus/list-set`. Related: `T-009`.
