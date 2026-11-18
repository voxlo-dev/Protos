# T-074 — One path builds a slot

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A slot value is built four ways (seven `_bind*` words, the `_collect` prefix, `_bindin`, the wordless `Mkslot`); make `_collect` an op on a slot value so the parser's lookahead cases go, and review the `_bind*` family for one clear purpose per word
- **Category:** refactor
- **Importance:** low
- **Effort:** L
- **Depends on:** none

## Why

`Parse.nud` has four arms for slots. `_bind*` reads a name token or hands `_get X` to the hidden
opcode `Mkslot`. `_collect` is a prefix the parser folds itself (`read_collect`), with a separate
lookahead (`collects_before_bindin`) because `_bindin` is an op and not a literal. `_bindin`
evaluates a grammar and then reads a name like a literal. Under ADR 0153 that is one purpose
spread over four mechanisms, and two of the arms exist only to make the prefix compose.

## What

- `_collect S` takes a slot value and yields the collecting slot, one sequence level per
  `_collect`. `_collect _bind X`, `_collect _collect _bind X` and `_collect _bindin G X` read the
  same as today.
- `collects_before_bindin` and `read_collect` are gone.
- A slot built at evaluation time is checked where a literal one is: the shape checks at rule
  build are unchanged.
- The corpus stays green.
- **The `_bind*` family is reviewed as a whole** (konzept §3.3): `_bind`, `_bindplace`,
  `_bindmacro`, `_bindchar`, `_binddefer`, `_bindbody`, `_bindin`, `_bindraw`. Each one has one
  purpose no other covers, they split along the same axes (sort, coercion, deferral, extent,
  grammar), and they compose with `_collect` the same way. Overlaps, a word that is a
  combination of two others, and inconsistent edge behaviour are settled in the spec: fixed
  here when behaviour-neutral or a clear simplification, otherwise a ticket for the kernel build.

## Links

`artefacts/minimal-kernel/kernel-review.md` (F5, R3), ADR 0065, 0141.
