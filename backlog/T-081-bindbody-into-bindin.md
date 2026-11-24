# T-081 — `_bindbody` as `_bindin` under the live grammar?

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** The kernel has no value for the live grammar; decide whether one earns the merge of `_bindbody` into `_bindin`, or both words stay
- **Category:** decision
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

The kernel build did not introduce such a value: "live" exists only as a cursor's grammar source
(`Live` in `types.ml`), not as something a program can hold.

## What

Decide between:

- **A live-grammar value.** `_bindin LIVE X` reads as `_bindbody X` does today (no rechunk, live
  grammar), and `_bindbody` goes. Only worth it if the value is a real grammar value other ops
  can take too (`_parse LIVE T`), not a marker `_bindin` alone understands.
- **Both words stay.** A sentinel (`_bindin NIL X`) is rejected: one word fewer bought with a
  special value is no gain under ADR 0153.

Settled together with `T-079`, which decides how the reader forms (the slot words among them)
are installed at all; `T-080` then reshapes the remaining slot words.

## Links

`artefacts/kernel-prep/spec_one-slot-builder.md` (review), ADR 0141, 0150, 0153, 0164.
