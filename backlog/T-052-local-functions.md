# T-052 — Local functions

- **Summary:** A function body may `define` a helper, call it on the following lines and remove it with `_unrule`; `define` yields its rule, and ProScript's rule bookkeeping stays consistent
- **Category:** feature
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-004`, `T-051`

## Why

A ProScript function cannot have a helper function of its own. A `define` inside a body runs, but
the body's later lines were parsed before the helper's rule existed, so calling it does not parse.
The helper's rule and `FN_…` key also land globally. With live bodies (`T-004`) and `define`
on blocks (`T-051`), the call parses. What is left is cleaning up the helper (ADR 0109): grammar
changes stay global, and a function removes its helper explicitly.

## What

- A `define` inside a function body installs a helper that the body's following lines can call.
  The helper may recurse.
- `define` yields the rule it installed, so the body can remove the helper with `_unrule`. After
  that, the outer body's later lines no longer parse a call to it. A recursive outer function
  shadows and removes only its own helper.
- No dict key outlives the helper, or the ticket states why one must.
- `_register`'s `PROSCRIPT_RULES` list (used for unloading) does not keep a rule that was already
  removed, so unloading ProScript after local functions is no RunError.
- Corpus cases: a local helper that is called and removed, a recursive helper, and a recursive
  outer function with its own helper.
- `docs/proscript.md` documents the idiom and its limit: cleanup is manual, and a RunError leaves
  the rule installed.

## Links

ADR 0089 (a rule is a value), 0108, 0109. `T-004`, `T-051`.
