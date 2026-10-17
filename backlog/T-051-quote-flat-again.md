# T-051 — Simplify `_quote` once bodies parse live

- **Summary:** After `T-004`, `_quote` goes back to stopping at the first close (ADR 0107 reverted) and `define` takes its body through `_bindbody`
- **Category:** refactor
- **Importance:** low
- **Effort:** S
- **Depends on:** `T-004`, `T-032`

## Why

`define` needs a function body as raw text because a `{ … }` body is parsed at the `define` line,
before the function's rule exists, so a self-call does not parse. ADR 0107 made `_quote` nest when
its delimiters differ, only so `define` can take in a `{ … }` body that has blocks inside. Once
macro bodies parse at their first activation (`T-004`), a `_bindbody` slot gives the same result
with the ordinary block machinery. The nesting quote and the text-building step in `DEFINE_M`
then have no other reason to exist.

## What

- `_quote` stops at the first closing delimiter again, for every delimiter pair. Block comments
  stop nesting.
- `define` binds its body through `_bindbody` and installs it without building source text.
  Recursion and forward declarations keep working.
- konzept §3.4a and the decision index reflect the reverted rule (ADR 0107 `superseded by` the new
  ADR).

## Links

ADR 0103, 0106, 0107. `T-004`, `T-032`.
