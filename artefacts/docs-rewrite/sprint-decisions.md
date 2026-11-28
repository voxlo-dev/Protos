# Decisions — sprint docs-rewrite

<!-- Template: ~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md -->

## 0184 — Docs on the workspace schema: `behaviour.md`, product docs, `konzept.md` frozen

- **Ticket:** `T-105`, `T-106`, `T-107` — settled in the sprint planning

The project kept `docs/konzept.md` in the rulebook role and listed `docs/behaviour.md` as
deliberately absent. The concept paper grew with every sprint into 1,400 lines of German prose
mixing rules, rationale, history and interpreter structure, so it served neither as a rulebook
`shape` can read whole nor as something a user can learn from. There were no end-user docs at all.

Decided: `docs/behaviour.md` is the rulebook to the workspace schema, an index over one file per
layer in `docs/behaviour/`; `docs/product/` holds the user docs in Diátaxis form — `reference/`
(0 kernel natives, 1 prelude, 2 coreutils, 3 notation modules, 4 ProScript) and `tutorials/`
(ProScript). All new docs are English, following the workspace rule. `docs/konzept.md`,
`docs/proscript.md` and `Projektdokumentation.md` move unchanged to `artefacts/docs-rewrite/` and
freeze with the sprint; 2–3 milestone versions of `konzept.md` from the git history are filed in
the artefacts of the sprints they closed. v1 and v2, the original concepts, stay outside the repo. Keeping `konzept.md` as a
maintained doc next to `behaviour.md` was rejected: two homes for one rule drift.

Consequences: `AGENTS.md`' doc map changes when `T-105` lands; nothing durable may cite the frozen
files afterwards, and `close-sprint` folds into `behaviour.md` from this sprint on.

## 0185 — The ProScript demo is a new, simpler implementation written with the tutorial

- **Ticket:** `T-107`, `T-071` — settled in the sprint planning; amends 0179

ADR 0179 split ProScript into the efficient `proscript.prs` and `proscript-demo.prs`, the latter
being today's source moved and frozen. Today's source carries every workaround of nine sprints and
the full surface; explained top to bottom it took 1,200 lines. A tutorial needs a language a reader
can build in one sitting.

Decided: `T-071` rewrites `proscript.prs` in place; today's source is not kept as the demo.
`T-107` writes `examples/proscript-demo.prs` fresh, smaller than today's surface, step by step
along the tutorial, so every line of the demo is a line the tutorial explains. The demo has its
own Protos test; the efficient source stays the only ProScript programs load (0058 holds).

## 0186 — Protos 1.0 is this sprint; everything else is 1.1+

- **Ticket:** none — settled in the sprint planning

The roadmap held four more sprints before 1.0: compiled bodies, lambdas and types, libraries, plus
the final kernel review. The kernel, coreutils and the Protos tests stand; what was missing for a
version others can use is the efficient ProScript and docs a user can learn from — this sprint.

Decided: 1.0 is the state this sprint closes with, published by `release` after the close.
Compiled bodies (`T-077`), the kernel review (`T-103`), lambdas (`T-050`), user types (`T-061`),
libraries (`T-055`) and the unscheduled refinements move to 1.1 and later. Holding 1.0 for
lambdas was rejected: they extend the language, they don't complete it.

Consequences: the backlog's roadmap is the 1.1+ plan; new feature tickets are welcome again.
