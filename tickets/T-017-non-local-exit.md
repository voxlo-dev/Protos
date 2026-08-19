# T-017 — Non-local exit has no replacement

- **Summary:** `return`/`break` across frame boundaries went away with the labels; the one-shot-loop idiom covers it at the cost of readability
- **Category:** decision
- **Importance:** low
- **Effort:** unknown — the question is whether to reopen at all
- **Depends on:** none

## Why

ADR 0027 dropped non-local exit without replacement, and ADR 0026 kept `if` derivable. The
one-shot-loop idiom covers the need, but it is what makes `IF_ELSE_M` hard to read, and the same
cost is paid again by every control-flow rule written on top of it.

This is a *revisit-if* ticket, not planned work: revisit if ProScript's control-flow section
becomes unmaintainable.

## What

Decide whether Protos wants a non-local exit mechanism at all, and if so what it costs the core.
Until that question is pressing, this stays in Draft.

## Links

Old `docs/backlog.md`, section "Also open, tracked elsewhere". ADR 0026, ADR 0027.
