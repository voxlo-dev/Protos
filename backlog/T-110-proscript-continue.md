# T-110 — `continue` in ProScript loops

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** ProScript has `break` and `return` but no `continue`; add it to every loop form without slowing down loops that never use it
- **Category:** feature
- **Importance:** low
- **Effort:** S
- **Depends on:** none

## Why

A loop body that wants to skip the rest of one round has to nest the rest in an `if`. `continue`
is the form a newcomer expects next to `break`, and `examples/control.prs` would show it beside
the other exits. The obvious build, a `_catch` around every round's body, costs time in each
round of every loop, including the benchmarked ones.

## What

- `continue` ends the current round of the innermost `while`, `for … in`, `for … of` or
  `for I in N` and goes on with the next one.
- Loops without a `continue` stay as fast as they are, measured with `bench/bench.py`.
- Covered in `test/protos/proscript-control.prs` and shown in `examples/control.prs`.
