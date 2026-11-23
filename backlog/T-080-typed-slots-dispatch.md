# T-080 — Typed slots and dispatch by slot sort

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** One word `_bindtype T X` carries a slot's sort as a type id, replacing `_bindplace`/`_bindmacro`/`_bindchar`; rules that are parser-equal and differ only in slot sorts are chosen at bind time by the operand values, so `int + int` reaches a native body without ProScript's `_typeof` cascade
- **Category:** feature
- **Importance:** medium
- **Effort:** L
- **Depends on:** `T-038` (ADR 0157 sorted primitive slots; `T-084` keeps room for it)

## Why

The sort axis is already one parameter inside (`slot.sort` holds a `ttag`, `coerce` is generic),
but the surface spells it as four words, and a string-typed scalar slot does not exist at all.
Worse, a sort only *checks*: ProScript's `+` is one rule whose macro dispatches on `_typeof`, so a
numeric `a + b` costs 88 activations (`T-071`). Parsing cannot pick an overload — operand values
exist only at eval — but binding can: the operands are evaluated before any slot binds, and
parser-equal rules already ignore slot sorts.

## What

- `_bindtype T X` (type id first, like `_bindin G X`); `_bind`, `_bindplace`, `_bindmacro`,
  `_bindchar` become ids 0, 1, 2, 7, sequences 16 + element.
- int and float get tags of their own (today ids 5 and 6 are value ids only).
- A group of parser-equal rules differing in slot sorts dispatches at bind: the first candidate
  (order to be decided: declaration or most specific) whose sorts all accept the values wins;
  none → RunError naming the sorts.
- With ADR 0157's native bodies, `int + int` binds to `_add` without an activation; measured
  on bubblesort against the then-current figure.
- Relation to `T-061` (configurable type system): user types would extend this id space.

## Links

`artefacts/kernel-prep/spec_one-slot-builder.md` (review), ADR 0065, 0157, 0164.
