# T-075 — Opcode classes as types, one op table

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** The flat `opcode` type forces four functions to list ~40 foreign opcodes as "not an X opcode" and ~25 arity errors that cannot occur; split it by op class and keep keyword, opcode and arity in one table
- **Category:** refactor
- **Importance:** low
- **Effort:** M
- **Depends on:** `T-036` (pointless if primitives become dict values and the opcode type goes)

## Why

`arith_name`, `apply_arith`, `seq_op` and `eval_pattern` each take an `opcode` and end in an arm
naming every opcode that is not theirs. `eval_core` and its helpers carry an operand-count error
per op, although `Parse.core_ops` guarantees the count. `_rule`/`_ruleright` have a nud arm of
their own that does what a 3-ary table entry would. Adding an op means editing five lists. The
exhaustive matches AGENTS.md asks for are there, but the type is too flat for them to rule
anything out.

The classes are the ones `kernel-review.md` uses: calculator, sequence, pattern builder, rule
builder, effect, control.

## What

- `opcode` split so that each class function is total over its own type.
- One table of keyword, opcode and arity, `_rule`/`_ruleright` included, which `Oracle` reads too.
- No unreachable "not an X opcode" or operand-count arm.
- Behaviour unchanged.

## Links

`artefacts/minimal-kernel/kernel-review.md` (R4), `T-036`.
