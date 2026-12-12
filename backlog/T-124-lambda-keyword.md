# T-124 — A keyword instead of `=>` for ProScript lambdas

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `add = (a, b) => { a + b }` reads badly aloud and `=>` sits close to `>=`/`<=`; decide whether a lambda is introduced by a keyword, prefix `fun (a, b) { a + b }` or an infix word `(a, b) on { … }`, and which word
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

- `add = (a, b) => { a + b }` does not read well, spoken aloud least of all.
- `=>` (and `->`) looks like `>=`/`<=`. The lexer tells them apart, the reader has to look twice.
- ProScript already says most things with words (`do`, `then`, `in`, `of`, `with`). A function
  keyword is less conventional than an arrow, but ProScript is unconventional anyway, and a
  program that wants the arrow can bring it back with one rule.

## What

Settle the lambda form; the call `f(a, b)`, `run f with (…)` and the trailing block `twice { … }`
stay as they are.

- **Position:**
  - Prefix word, `fun (a, b) { a + b }`, `fun x { x * x }`: the reader knows from the first word
    that a function follows, and `( … )` stays pure grouping. Recommended.
  - Infix word, `(a, b) on { a + b }`: closest to today's form. Like `=>` it is clear only at the
    word, and `x on { … }` turns the word into an operator that may follow any expression.
  - Keep `=>`.
- **Word:** ProScript has no abbreviated keyword so far (`define`, `continue`, `lengthof`), and
  `function` is too long.
  - `fun`: short, a spoken word, Kotlin's. Recommended.
  - `fn` (Rust), `func` (Go, Swift): abbreviations.
  - `lambda`: a full word, and the name the docs already use; 6 chars.
  - `on`: for the infix position; collides with a common name and reads like an event handler.
- The chosen word becomes reserved: it can no longer be a key or a word inside a `define` shape.
- The change replaces the lambda syntax of ADR 0196/0197 (`superseded by`) and moves the rule in
  `examples/proscript.prs`, the examples using lambdas, `test/protos/proscript-fn.prs` and
  `proscript-expr.prs`, the ProScript reference and `docs/behaviour/proscript.md`.
