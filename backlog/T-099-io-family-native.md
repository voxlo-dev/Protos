# T-099 — One native for the output family

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `_print`, `_write` and `T-094`'s `_output` are three natives that each send text somewhere — stdout, a file, a capture buffer; decide whether they become one native with the destination as an operand (ADR 0175's family form), with the three words as rules over it, and whether `_input`/`_read` join it
- **Category:** decision
- **Importance:** low
- **Effort:** M
- **Depends on:** `T-094`

## Why

ADR 0175 keeps one native per family with modes as operands, but output is split across natives
by destination. Coreutils' `_print` shadows the kernel's word of the same name, so it reaches the
kernel printer under the private alias `_CU_EMIT`. A family native with its own kernel word (an
emit to a destination) would let coreutils' `_print` be a plain rule over it, and the alias goes.
`_CU_STR`/`_CU_KEYS` shadow `_string`/`_keys` for other reasons and are out of this question.

## What

The question to settle:

- One output native with a destination operand (stdout · capture · file), or the three natives as they are.
- If one: its kernel word and how `_print`, `_write`, `_output` sit on it; whether `_CU_EMIT` goes.
- Whether `_input` and `_read` join as the input half of the same family.

## Links

ADR 0175, 0181. `T-094` (`_output`), `kernel/prelude.prs`, `kernel/coreutils.prs`, `lib/native.ml`.
