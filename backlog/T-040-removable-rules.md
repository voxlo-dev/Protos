# T-040 — Grammar rules cannot be removed

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Once installed, a rule holds for the rest of the run — `_rule` should yield the rule as a value, and `_unrule` should remove exactly that rule again
- **Category:** feature
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

A program can grow its grammar but never shrink it. `_rule`/`_ruleright` install into the
persistent grammar (`Grammar.install`, youngest rule per head wins) and yield `Nil`, so there is
nothing to name the rule by afterwards. A redefinition only *shadows* the older rule. A DSL used
for one section of a program, a temporary operator, or a test that installs a rule all leave
their syntax behind for good — in a language whose thesis is that the grammar belongs to the
program.

## What

Settled in planning (ADR 0089): a rule is a first-class value, and removal is its own core
instruction — `_del` stays a pure dict operation.

- `_rule`/`_ruleright` yield a **rule value** (a new value form beside macro, pattern and NT),
  storable like any other: `R = _rule …` / `_store R _rule …`.
- `_unrule <expr>` removes exactly that rule from the current grammar, yielding a new grammar
  version. Removing a redefinition makes the rule it shadowed visible again.
- Grammar captured before the removal keeps the rule: a macro defined earlier still parses with
  it (`cap`, konzept §3.2). This is stated in the konzept, not left implicit.
- The open edges are the spec's to define and test: removing a rule twice, removing a rule from
  inside its own activation, and what `_typeof` and the dict dump show for a rule value.
- **Measure the blast radius by running it:** `_rule` lines now have a value, so the result
  register (ADR 0087) of every macro and program ending in one changes. Every shifted corpus
  expectation is checked by hand, not blessed.

## Links

konzept §3.1–§3.2, §4.3 · ADR 0087 · `lib/grammar.ml` (`install`), `lib/build.ml`
(`install_rule`), `lib/eval.ml` (`eval_rule`, `Delete`). Related: `T-036` (where `_rule` lives
in a minimal kernel).
