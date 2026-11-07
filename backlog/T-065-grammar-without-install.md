# T-065 — Building a grammar value without installing its rules

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `_rule` installs at once, so a grammar value for `_bindin` is built by creating each rule and `_unrule`ing it on the next line — between the two, the rule is live in the host
- **Category:** refinement
- **Importance:** low
- **Effort:** S
- **Depends on:** none

## Why

`ebnf.prs`, `regex.prs` and `brainfck.prs` all build their grammar this way. A rule whose head
the host also uses shadows it while it is live: brainfck's `[` takes over the list literal, so a
list of rules written before the `_unrule`s comes out with one element. The rules exist only to
be held in a list. Installing them is a side effect the program has to undo.

## What

Decide how a program gets a rule value without installing it. One option is a kernel op beside
`_rule`. Another is a ProScript `grammar … end` block that installs, collects and withdraws in one
step. Whatever is chosen must keep the rule's identity (`rv`) for lockstep and shadowing inside
the grammar (ADR 0146). Also decide whether `T-036` makes this moot.

## Links

ADR 0146, 0150 · `examples/brainfck.prs` · `examples/ebnf.prs` · `T-036`.
