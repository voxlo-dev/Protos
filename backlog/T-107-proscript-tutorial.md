# T-107 — ProScript tutorial: build a simpler ProScript step by step

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** An interactive tutorial `docs/product/tutorials/proscript.md` that builds a simplified ProScript from the core up — REPL-driven, short steps, in the style of `Projektdokumentation.md` — together with its source `examples/proscript-demo.prs`, smaller than today's ProScript; `docs/proscript.md` and `Projektdokumentation.md` retire into artefacts (ADR 0184, 0185)
- **Category:** feature
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-071`, `T-106`

## Why

The way into Protos is watching a language grow out of a handful of core words. `docs/proscript.md`
explains it as a 1,200-line reading of the full source in German, top to bottom, every workaround
included; `Projektdokumentation.md` shows the better tone — compact, each step tried in the REPL —
but is a course snapshot, not a maintained doc. Once `T-071` makes `proscript.prs` the efficient
implementation, no readable ProScript is left to learn from.

## What

- `examples/proscript-demo.prs`, a new, deliberately small ProScript: comments, token groups,
  literals, `rule`, expressions and assignment, `print`, `if`/`while`/`for`, `define`, unload —
  readable over fast, no notation module it doesn't need; its own Protos test.
- `docs/product/tutorials/proscript.md`, English: each step adds one piece of the demo, shows it
  running in the REPL, says what layer it stands on; the reader ends with the whole demo and links
  to the reference (`T-106`) and to the efficient source for what the demo leaves out.
- `docs/proscript.md` and `Projektdokumentation.md` move to `artefacts/docs-rewrite/`, every
  pointer to them re-homed.

## Links

ADR 0179, 0184, 0185; `T-071`, `T-106`.
