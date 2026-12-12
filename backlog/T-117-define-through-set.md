# T-117 — `define` installs through `_set`

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** ProScript's `define` activates its call rule with `_activate` directly, so it ignores the current ruleset's on/off state (ADR 0199) and is never filed in the ruleset; route it through `_set`
- **Category:** bug
- **Importance:** medium
- **Effort:** S
- **Depends on:** none

## Why

ADR 0199 makes `_set` follow the current ruleset's state, and every ProScript form that installs a
rule goes through it — except `define`, whose body ends in `_activate _exec DEFINE_M`. A function
defined inside `ruleset NAME with { … }` is therefore active at once, not filed in NAME, and lost to
`_rules NAME`, `_deactivate NAME` and `_unload NAME`.

## What

- `define` hands its call rule to `_set`, so it lands in the current ruleset and follows its state.
- Covered in `test/protos/proscript-fn.prs`.

## Links

Found while rewriting `examples/brainfck.prs` (sprint `lambdas-types`).
