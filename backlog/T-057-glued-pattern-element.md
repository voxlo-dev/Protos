# T-057 — An adjacency pattern element (`_glued`)

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A pattern cannot ask whether two tokens touch; `_glued` would match only when the next token has no whitespace before it, so `a.b`, `f(x)` vs `f (x)` or `x++` vs `x ++` become distinguishable
- **Category:** decision
- **Importance:** low
- **Effort:** M
- **Depends on:** —

## Why

Token groups (`T-056`) split `a.b` into `a` `.` `b`, and a rule cannot tell that from `a . b`.
Every token already carries its `sep`, so the information exists; no pattern element reads it.
`T-039` rejected `_glued` for number literals (ADR 0124), but member access, call syntax and
postfix operators are uses of their own.

## What

- Decide whether a pattern gets a `_glued` element and where it may stand (before a terminal, a
  slot, both).
- How it interacts with rule groups (ADR 0093): two rules differing only in `_glued` either
  conflict or the lockstep walk branches on `sep`.

## Links

ADR 0124 (why literals use `_lead` instead), `T-056`, `lib/parse.ml` (`lockstep`).
