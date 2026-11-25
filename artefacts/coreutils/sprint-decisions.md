# Decisions — sprint coreutils

<!-- Template: ~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md -->

## 0179 — ProScript splits into the efficient implementation and the demo

- **Ticket:** `T-071`, `T-049` — settled in the sprint planning

`proscript.prs` serves two goals that pull apart: it shows the language growing its own surface
layer by layer, and it is what every program loads, so its cost is the interpreter's cost
(431 activations per bubblesort inner iteration). ADR 0162 ordered `T-071` after `T-049` so the
optimised source would be written once, against the complete surface — on the assumption that
both sources carry the same surface.

Decided: the two sources stop sharing a surface. `examples/proscript.prs` becomes the efficient,
complete implementation programs load, hand-written on core ops; today's source moves to
`examples/proscript-demo.prs`, kept simpler as the Protos tutorial with its own smoke test.
`docs/proscript.md` explains the demo only; the language ProScript is specified in
`docs/konzept.md` §9. Since the surface completion lands in the efficient source alone, `T-049`
follows `T-071` instead of preceding it, and both run in one cowork run. Keeping one surface in
two sources was rejected: every form would be written twice, and the demo would grow past what a
tutorial should hold.

Consequences: the corpus and the examples run against the efficient source; a demo-only
regression shows in its smoke test, not in the corpus. Amends 0162 (the order `T-071` after
`T-049`); 0058 holds for both sources, neither is part of the interpreter.
