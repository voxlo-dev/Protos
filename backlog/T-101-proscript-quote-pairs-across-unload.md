# T-101 — A ProScript `"` pairs with a later one across `_unload PROSCRIPT`

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** a `"` inside an unfinished construct under ProScript (the `"c'` in a `regex … end`) pairs with any later `"` in the file, even after `_unload PROSCRIPT`, and swallows the lines between; a scope's closing `end` is lost and the parse fails with "expected terminal end"
- **Category:** bug
- **Importance:** low
- **Effort:** S
- **Depends on:** none

## Why

Found migrating `regex-proscript` into `test/protos/notations.prs` (T-097): the test had to put that line last
and build every later `"` with `_char 34`. Expected: once ProScript is unloaded, its string rule no longer reads
lines after the unload, and an unterminated `"` ends at a boundary the source can see.

## What

Decide where a ProScript string that is not closed ends, and make text after `_unload PROSCRIPT` lex without
ProScript's string rule; the workaround in `test/protos/notations.prs` goes.

## Links

`test/protos/notations.prs`, `examples/proscript.prs` (string lexical rule).
