# T-081 — `_bindbody` as `_bindin` under the live grammar

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `_bindbody` and `_bindin` are one slot mode differing only in grammar; merge the words once the kernel has a value for "the grammar live at the use site"
- **Category:** refactor
- **Importance:** low
- **Effort:** S
- **Depends on:** `T-038`

## Why

Inside they are one mode (`Body of grammar option`). On the surface three differences remain, all
from one fact — the host grammar is not a value: `_bindbody` reads under the grammar live where
the rule is used, `_bindin G` under G frozen at rule build plus the own rule; `_bindbody` keeps the
host tokens, `_bindin` rechunks under G's lexical rules only; group conflicts compare G
physically. `_parse` dispatches on its operand because rule and lexical rule are both values;
`_bindin` could do the same if "live grammar" were one.

## What

- If the kernel build introduces a value for the live grammar, `_bindin LIVE X` reads as
  `_bindbody X` does today (no rechunk, live grammar), and `_bindbody` goes.
- Without such a value, a sentinel (`_bindin NIL X`) is rejected: one word fewer bought with a
  special value is no gain under ADR 0153.

## Links

`artefacts/kernel-prep/spec_one-slot-builder.md` (review), ADR 0141, 0150, 0164.
