# T-032 — Functions as rules

- **Summary:** Build ADR 0103/0106 in ProScript — `define <mixfix pattern> = <body>` installs a `run`-headed rule whose slots are the parameters; the body is parsed after the rule exists, so a function can call itself
- **Category:** feature
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-030`, `T-031`

## Why

Functions are the last missing ProScript feature. A rule activation already has everything one
needs once `T-030` stands: its own namespace, parameters bound by name (its slots) and a result
(ADR 0073/0087). The open part is recursion. A `{ … }` body is parsed eagerly under the grammar
frozen at its definition (ADR 0080), before the function's own rule exists, so a recursive call
in it would not parse.

## What

- **Definition surface** (ADR 0106): `define <pattern> = <body>`, where the pattern is mixfix,
  terminals and parameters in any order (`define fac N`, `define A max B`). A pattern without
  parameters is a getter. The spec decides how the definer tells parameters from terminals:
  uppercase words, the first word as the name, or placeholders.
- **Call surface:** every call goes through `run` (`run fac 5`, `run 3 max 7`), as a member of
  `run`'s rule group beside the existing `run M`.
- **Installation:** the definer builds the rule's pattern from the definition pattern, behind the head `run`, with
  ADR 0096's `_get` naming for the slots. It installs the rule (registered, so
  `UNLOAD_PROSCRIPT` removes it), then parses the body raw, the way `ebnf.prs` parses its scope.
- **Body:** a scope (ADR 0102), so `local` works in it. Its result is the value of its last unit
  that has one.
- **Docs:** `docs/proscript.md` gets a functions section.

**Acceptance:** a recursive factorial and a recursive Fibonacci return the right values without
any global helper key. Two calls of the same function in one expression (`( run f 2 ) + ( run f 3 )`)
do not interfere. A function calling another function defined after it works, or the spec
states why not. A slot-led function (`run 3 max 7`) works beside a prefix one. `examples/fakultaet.prs` is rewritten on functions.

**Not in scope:** functions as values and lambdas (`T-050`), early return (`T-017`).

## Links

ADR 0103, ADR 0106, ADR 0073/0087, ADR 0080, ADR 0096, `examples/ebnf.prs` (parse-after-install),
`examples/fakultaet.prs`. Related: `T-030`, `T-031`, `T-017`, `T-050`.
