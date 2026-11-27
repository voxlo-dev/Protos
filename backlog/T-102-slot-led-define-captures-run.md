# T-102 — A slot-led `define` captures `run K = 7`

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** once a slot-led function exists (`define A mxmax B`), `run K = 7` fails with `_exec: expected a macro, got a int`: `K = 7` is read as `run`'s slot; without such a define it works
- **Category:** bug
- **Importance:** medium
- **Effort:** S
- **Depends on:** none

## Why

Found migrating `rule-result-is-key` into `test/protos/proscript-fn.prs` (T-097): the case never had a define
beside it, so the corpus could not see it; the test now runs first in its file. A function a program defines
should not change how an unrelated `run` statement parses.

## What

`run K = 7` parses the same with and without a slot-led define in force; the test's position workaround goes.

## Links

`test/protos/proscript-fn.prs`, `examples/proscript.prs` (`define`, `run`); memory `slot-prec-is-the-bug-surface`.
