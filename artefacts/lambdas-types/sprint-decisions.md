# Decisions — sprint lambdas-types

<!-- Template: ~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md -->

## 0193 — `lambdas-types` runs before `compiled-bodies`; `T-061` is settled only

- **Ticket:** none — settled in the sprint planning; amends the backlog roadmap

The roadmap put `compiled-bodies` (`T-077`, `T-103`) as sprint 11 and `lambdas-types` (`T-050`,
`T-061`) as 12. After `0.1.0` the open gaps programs hit are expressive ones: no function as a value,
no `continue`, no ProScript surface for lexical rules or for a grammar a program assembles without
activating it. Speed is no blocker for any current program.

Decided: sprint 12 runs first and also takes `T-110`, `T-111`, `T-112` (the surface gaps) and
`T-095`, `T-099` (the output and concatenation path that `T-061`'s per-type `_string` question
stands on). `T-061` ends as a decision with its build tickets filed in `backlog.md`; building user
types in the same sprint as lambdas would make it too wide, and the type design should stand on
lambdas as built. Whether lambdas are a kernel value form or built from macros in a layer, and how
they capture, stays with `T-050`'s spec.

Consequences: `compiled-bodies` stays next in line; its measurement then includes lambdas and the
new natives.
