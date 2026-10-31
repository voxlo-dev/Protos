# T-059 — `regex.prs`: regex notation for lexical rules

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Once lexical rules exist (`T-058`), a `regex.prs` gives them a familiar notation — `[0-9_]+ ( \. [0-9]+ )?` — the way `ebnf.prs` gives syntax patterns EBNF notation
- **Category:** feature
- **Importance:** low
- **Effort:** M
- **Depends on:** `T-058`, `T-063`

## Why

Lexical rules written in raw pattern elements will read like `ebnf.prs`'s targets do without
`ebnf`: correct but verbose. Character-level grammars have a notation everybody knows — regular
expressions — and Protos' thesis is that such notations are libraries, not kernel syntax.
`ebnf.prs` already shows the pattern: a core-only file that turns a notation into pattern values
and loads with or without ProScript.

## What

- `examples/regex.prs`, core instructions only (like `ebnf.prs`), building lexical-rule patterns
  from a regex subset: character classes and ranges, `?` `*` `+`, grouping, alternation (if
  `T-058` has it), escapes, and named captures for the parts an action reads.
- `numbers.prs` rewritten on top of it, as the acceptance case.
- A `docs/proscript.md`-style reading of the file.
- Out: backtracking features (backreferences, lookaround) — lexical rules are regular.

## Links

`T-058`, `examples/ebnf.prs`, `examples/numbers.prs`.
