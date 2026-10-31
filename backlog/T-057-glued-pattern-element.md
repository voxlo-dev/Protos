# T-057 — An adjacency pattern element (`_glued`)

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A pattern cannot ask whether two tokens touch; `_glued` matches only when the next token has no whitespace before it, so `a.b`, `f(x)` vs `f (x)` or `x++` vs `x ++` become distinguishable
- **Category:** feature
- **Importance:** low
- **Effort:** M
- **Depends on:** none

## Why

Token groups (`T-056`) split `a.b` into `a` `.` `b`, and a rule cannot tell that from `a . b`.
Every token already carries its `sep`, so the information exists, but no pattern element reads
it. Lexical rules (`T-058`) decide the inside of a token, not whether two tokens touch.

## What

The direction is settled (ADR 0131):

- A pattern element `_glued` that matches only when the next token's `sep` is empty.
- Rules that differ only in `_glued` form one rule group (ADR 0093), and the lockstep walk
  branches on `sep` instead of reporting a conflict.
- For the spec: whether it may stand before a slot as well as a terminal.
- A corpus case pins `f(x)` vs `f (x)` and `x++` vs `x ++`.

## Links

ADR 0131, ADR 0124, `T-056`, `lib/parse.ml` (`lockstep`).
