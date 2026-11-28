# T-111 — ProScript syntax for lexical rules

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** ProScript's `rule` writes syntax rules only; a program that adds a literal, a token split or a comment drops to the core `_lexrule`/`_lexsplit`/`_lexskip`; give ProScript a surface form for all three
- **Category:** feature
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

The examples that grow a language show the gap: `examples/brainfck.prs` builds its grammar from
`_lexsplit regex … end { … }`, `_lexsplit _chars "[]" NIL` and `_lexskip regex … end`, and an
`HH:MM` literal needs `_activate _lexrule`. A ProScript program should not have to know the
kernel's three lexical kinds and their operand order to say "this text is one token" or "this is
a comment". The kernel already has everything; only the surface is missing.

## What

- ProScript forms for a lexical rule of each kind — a whole chunk with an action, a split with or
  without an action, a skip — taking a pattern from `regex … end`, `ebnf … end` or a key, the way
  `rule` takes a syntax pattern.
- They install like `rule` does, so a program's own literals and comments are one line each; the
  same form can also build the rule as a value only, for a grammar list such as `BF_G` (or for
  `T-112`'s rulesets).
- `examples/brainfck.prs` and `examples/regex-demo.prs`'s ProScript users need no core op for
  lexing; the forms covered in `test/protos/proscript-*.prs` and the reference.
