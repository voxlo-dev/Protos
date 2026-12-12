# T-115 — Rulesets start off by default

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Every new ruleset starts off and is turned on with `_activate`; decide whether that replaces today's split (`_ruleset` creates on, `_deactivate` creates a missing one off) and who owns a ruleset created during a module load
- **Category:** decision
- **Importance:** low
- **Effort:** M
- **Depends on:** none

## Why

Since ADR 0199 a ruleset is on or off and `_set` follows it. A new ruleset still starts on through
`_ruleset`, and only `_deactivate` of a missing name creates one off — two ways in. If every ruleset
started off, `_ruleset` and ProScript's `ruleset NAME with { … }` would behave alike, and a ruleset would
always be a collection first and the host's grammar only once activated.

Cost: no runtime cost (`_set` stays as cheap; one `_activate` per new ruleset; activating a whole list at
once may even save grammar versions, cf. `T-113`). About 70 call sites create a ruleset and use it at
once, most in `test/protos/` plus the language files and demos; `_import` could turn a module's ruleset on
itself, coreutils creates its own on.

The open point is ownership: today a ruleset `_deactivate` creates belongs to the current ruleset, so the
`ebnf`/`regex` grammars go with their module. Moved to `_ruleset`, it would make e.g. `main`, created
while `proscript.prs` loads, part of ProScript and drop it on `_unload PROSCRIPT`.

## What

- Decide: off by default or the current split; record it as a decision amending 0199.
- If off by default: an ownership rule — candidate: a ruleset created during a module import and never
  activated before the import ends belongs to the module — and the call sites updated.
