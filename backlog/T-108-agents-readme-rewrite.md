# T-108 — Rewrite `AGENTS.md` and `README.md` for 1.0

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Rewrite the two entry files for 1.0 once the new docs stand: `README.md` as the user's front door (what Protos is, install, first run, where the docs are), `AGENTS.md` as a lean contributor guide over the new doc map — no stale counts, ADR trails or pointers into frozen docs
- **Category:** chore
- **Importance:** high
- **Effort:** M
- **Depends on:** `T-105`, `T-106`, `T-107`

## Why

Both files grew sprint by sprint. `AGENTS.md`' project outline reads like an ADR index (every line
cites three to five decisions), carries a unit-test count that goes stale with each run, and its doc
map still names `konzept.md`, `proscript.md` and `Projektdokumentation.md`. `README.md` mixes user
entry and contributor detail. After this sprint they are the first thing a 1.0 user or contributor
opens, and they must point at what is current.

## What

- `README.md`: what Protos is in a few lines, install and build per OS, running a program and the
  REPL, a tiny example, links into `docs/product/` (tutorial first, then reference); contributor
  detail goes to `AGENTS.md`/`docs/dev.md`.
- `AGENTS.md`: domain, project outline by layer in plain words (no ADR or ticket references, no
  counts), build/test/run, conventions, code style, the doc map with `behaviour/` and `product/`,
  current sprint — present state only.
- `CLAUDE.md` still imports it correctly; no durable file points at the frozen docs.

## Links

ADR 0184, 0186; `T-105`, `T-106`, `T-107`.
