# T-064 — A slot-led `_rep` inside closed delimiters stops at a line end

- **Summary:** `( _rep _collect _bind X _end )` stops at a newline although `)` must still follow, so a group cannot span lines; `regex.prs` folds groups by hand to get around it
- **Category:** bug
- **Importance:** low
- **Effort:** S
- **Depends on:** none

## Why

Found moving `regex … end` onto `_collect _bindin` (`T-045`). Inside the slot, `(a` newline `b)`
fails: the slot-led repetition ends at the line end even though the enclosing pattern still awaits
`)`, which is a closed anchor and otherwise holds the unit open (ADR 0085). `regex.prs` now turns
`(` and `)` into markers and folds the flat list with a frame stack instead of a group rule.
`ebnf.prs` groups would hit the same wall on a multi-line `ebnf … end`.

## What

Decide whether a newline inside a slot-led `_rep` continues the repetition when a closed terminal
must follow it, and if so make it do so. `regex.prs` could then go back to a group rule.

## Links

`examples/regex.prs` (`RX_SEQ_M`, `RX_FOLD_M`), `T-045`.
