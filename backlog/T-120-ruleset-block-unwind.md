# T-120 — `ruleset … with` switches back on an error

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** An error unwinding through a `ruleset NAME with { … }` block leaves NAME the current ruleset, so every later `rule` lands there; switch back to the previous ruleset however the block ends
- **Category:** bug
- **Importance:** low
- **Effort:** S
- **Depends on:** none

## Why

The block form keeps the previous ruleset on a stack and restores it after the block. An error
thrown inside skips the restore: the program goes on filing into the wrong ruleset, which may be off.

## What

- The restore runs on every exit from the block, the error re-thrown after it.
- Covered in `test/protos/proscript-expr.prs`.

## Links

Accepted limit in ADR 0199 (sprint `lambdas-types`).
