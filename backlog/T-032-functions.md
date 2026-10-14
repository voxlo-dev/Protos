# T-032 — Functions as rules

- **Summary:** Build ADR 0103 in ProScript — a function definition installs a rule whose pattern is the call syntax and whose slots are the parameters; the body is parsed after the rule exists, so a function can call itself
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

- **Definition surface** in ProScript: name, parameter list and a body. The concrete keyword and
  call shape (`fn fac ( n ) { … }` / `fac ( 5 )` or similar) are the spec's call. They must not
  collide with an existing ProScript head.
- **Installation:** the definer builds the rule's pattern from the name and parameters, with
  ADR 0096's `_get` naming for the slots. It installs the rule (registered, so
  `UNLOAD_PROSCRIPT` removes it), then parses the body raw, the way `ebnf.prs` parses its scope.
- **Body:** a scope (ADR 0102), so `local` works in it. Its result is the value of its last unit
  that has one.
- **Docs:** `docs/proscript.md` gets a functions section.

**Acceptance:** a recursive factorial and a recursive Fibonacci return the right values without
any global helper key. Two calls of the same function in one expression (`f ( 2 ) + f ( 3 )`)
do not interfere. A function calling another function defined after it works, or the spec
states why not. `examples/fakultaet.prs` is rewritten on functions.

**Not in scope:** functions as values (passing, returning), early return (`T-017`).

## Links

ADR 0103, ADR 0073/0087, ADR 0080, ADR 0096, `examples/ebnf.prs` (parse-after-install),
`examples/fakultaet.prs`. Related: `T-030`, `T-031`, `T-017`.
