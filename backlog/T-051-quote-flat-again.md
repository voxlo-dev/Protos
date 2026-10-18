# T-051 — Simplify `_quote` once bodies parse live

- **Summary:** `_quote` goes back to stopping at the first close (ADR 0107 reverted), and `define` takes its body through `_bindbody` and recaptures it after installing the rule
- **Category:** refactor
- **Importance:** low
- **Effort:** M
- **Depends on:** `T-004`

## Why

`define` takes a function body as raw text. A `{ … }` body would be parsed at the `define` line,
before the function's rule exists, so a self-call would not parse. ADR 0107 made `_quote` nest when
its delimiters differ only so that `define` can take in a body that contains blocks. `DEFINE_M`
then builds source text and runs `FN_… = { … }` behind a trampoline. Once bodies parse live
(`T-004`) and a macro can be recaptured onto the current grammar (ADR 0111), the ordinary block
machinery does the same job. The nesting quote and the text building then have no other reason
to exist.

## What

- `_quote` stops at the first closing delimiter again, for every delimiter pair. Block comments
  stop nesting.
- A core primitive yields a copy of a macro whose `cap` is the current grammar (ADR 0111).
- `define` binds its body through `_bindbody`, installs the rule, then recaptures the body,
  without building source text. Recursion and `declare`'s forward declarations keep working. The
  `FN_…` trampoline goes wherever `declare` does not need it.
- konzept §3.4a and §9, `docs/proscript.md` and the decision index reflect the reverted rule
  (ADR 0107 `superseded by` 0110).

## Links

ADR 0103, 0106, 0107, 0110, 0111. `T-004`, `T-052`.
