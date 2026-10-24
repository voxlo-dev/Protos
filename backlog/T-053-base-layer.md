# T-053 — A base layer below ProScript

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A base program that loads before ProScript and gives every language built on the kernel shared infrastructure: control helpers, Set/Map, named rulesets, modules, a comment builder
- **Category:** feature
- **Importance:** low
- **Effort:** L
- **Depends on:** `T-036`

## Why

ProScript is the only layer above the kernel, so everything a language needs is either kernel
syntax or ProScript grammar. A DSL loaded after `UNLOAD_PROSCRIPT` starts from bare meta syntax:
no comments, no loops, no way to load or drop its own rules as a unit. `PROSCRIPT_RULES` is a
hand-rolled ruleset that every language would have to copy. A base layer between the kernel and
the languages would hold what is language-neutral — the question `T-036` asks as "what is
layer 1/2".

## What

A base program (before ProScript, surviving any language's unload) offering, as sketched:

- **Helper instructions** — conditional and loop primitives on a numeric test: `_while0`,
  `_whilepos`, `_if0`, `_ifnot0`, `_ifneg`, `_ifpos`.
- **Data structures** — Set and Map.
- **Ruleset manager** — rules registered into named sets instead of one hand-kept list:
  `create_ruleset NAME`, `ruleset NAME` (select the current set), `set RULE` (register into it),
  `unload_ruleset NAME`. `PROSCRIPT_RULES` / `UNLOAD_PROSCRIPT` become one ruleset.
- **Module manager** — `import " src "`, `unload " src "`: loading a file binds its rules to a
  ruleset named after it, so unloading the module drops its grammar.
- **Comment helper** — `set_comment OPEN CLOSE` installs a comment form from two delimiters (in
  its own `Comment` ruleset), so any language gets comments with one line.
- **Number literals** — the literal rule and text → number of `examples/numbers.prs`, rewritten
  in core instructions: number syntax is shared by most languages, not ProScript's own. A DSL
  then gets `3.14` and `0xFF` for free, which deliberately reverses `T-039`'s "without
  `numbers.prs`, `3.14` is a word". `toint` / `tofloat` stay ProScript surface over it. Best done
  after `T-058`, whose declarative form is far shorter in raw core ops than today's scanner.

Open: which of these are base code and which are kernel primitives — that is `T-036`'s layer
split.

## Links

- `T-036` (layer question, incl. "where comments live"), `T-037` / `T-038`
- `T-056` — token groups are rule values, so they fall under the ruleset manager too
- `T-039`, `T-058` — number literals as grammar, and their declarative form
