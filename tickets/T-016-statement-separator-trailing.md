# T-016 — `:` separates, it does not terminate

- **Summary:** `a : b :` is a ParseError; fixing it needs a led rule to accept `_opt` after its lead slot
- **Category:** feature
- **Importance:** low
- **Effort:** S
- **Depends on:** none

## Why

The statement separator (ADR 0021) is a led rule, and a led rule's pattern cannot carry an `_opt`
after its lead slot — so a trailing `:` has nothing to match and the unit fails to parse. It is a
real, small engine change, not a ProScript one.

The current behaviour is deliberate and pinned by `corpus/stmt-sequence-trailing`, so this is a
change of decision, not a bug fix.

## What

Let a led rule accept an `_opt` tail after its lead slot, then allow `a : b :`. The corpus case
flips from negative to positive.

## Links

Old `docs/backlog.md`, section "Also open, tracked elsewhere". ADR 0021,
`corpus/stmt-sequence-trailing`.
