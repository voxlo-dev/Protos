# T-118 — A rule set in a block ends with the block

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `rule` (and `define`) inside a ProScript block — a `for … do { }` body, a `ruleset … with { }` block on an on ruleset — activates in the block's scope, so the rule is gone when the block ends while it stays filed in its ruleset; decide which scope an installing form activates in
- **Category:** ux
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

An activation lives as long as the innermost open scope, and a ProScript `{ … }` is a scope. So
`for H in ["+", "<"] do { rule … }` installs nothing that outlives the loop, and `ruleset "main" with
{ rule … }` leaves the rule filed in `main` but inactive. Writing rules in a loop is the natural way to
generate a family of rules (one per command char in `examples/brainfck-mixed.prs`), and filed-but-inactive
contradicts ADR 0199's on/off state.

## What

- Decide: installing forms (`rule`, `rule token|split|skip`, `define`) activate in the scope of the
  ruleset (permanent at top level) rather than the innermost block, or a ruleset-level scope rule.
- The family-of-rules loop works; a rule set in a block on an on ruleset stays active.

## Links

Related: `T-117`.
