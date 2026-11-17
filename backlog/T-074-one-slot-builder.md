# T-074 — One path builds a slot

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A slot value is built four ways (seven `_bind*` words, the `_collect` prefix, `_bindin`, the wordless `Mkslot`); make `_collect` an op on a slot value so the parser's lookahead cases go
- **Category:** refactor
- **Importance:** low
- **Effort:** M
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

## Links

`artefacts/minimal-kernel/kernel-review.md` (F5, R3), ADR 0065, 0141.
