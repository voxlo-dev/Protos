# T-043 — A rule role that owns a whole unit

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A third role beside nud/led, tried at the start of every unit before the Pratt loop, so a headless pattern like `_rep _collect _binddefer LINE _end` can receive a whole line as one list — deferred by ADR 0094 until a program needs it
- **Category:** decision
- **Importance:** low
- **Effort:** M
- **Depends on:** none

## Why

ADR 0094 makes a head terminal mandatory. Per-token `_unit` rules and a head terminal before a
`_bindbody` cover every known case; what neither gives is a rule that sees the whole line as a list
*without* a marker in front (count, reorder or compile it as a whole). Paired with `_unrule`, such a
rule could switch a program section into another language.

## What

Decide against `_bindin` (`T-045`, ADR 0141): if a section parsed under another grammar covers
"switch a program section into another language", close this as covered; otherwise build it.
The open questions ADR 0094 names: how a program leaves the mode
(every later line belongs to the rule, `_unrule` included), arbitration between several unit rules,
whether the role applies on body level and inside a captured grammar, and its relation to `_unit`.

## Links

ADR 0094 · `examples/brainfck.prs` · `T-039` (a token-class nud, a different mechanism).
