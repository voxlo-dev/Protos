# T-055 — `until` as a function

- **Summary:** `a until b` (and `… step s`) is a hand-written ProScript rule (`UNTIL_M`, `UNTIL_STEP_M`); now that `define` builds functions on blocks, it could become an ordinary function
- **Category:** feature
- **Importance:** low
- **Effort:** S
- **Depends on:** —

## Why

Since sprint `live-bodies`, `define` installs a rule whose body is a normal block. A rule that only
computes a value from its slots no longer needs to be spelled with `rule ebnf … prec … run`; writing
`until` with `define` shows the language defining its own range operator and shrinks ProScript.

## What

- Rewrite `until` / `until … step` with `define`, keeping their precedence and the zero-step error.
- Check that every corpus case using `until` stays green.

## Links

- `examples/proscript.prs` — `UNTIL_M`, `UNTIL_STEP_M`
