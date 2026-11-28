# T-105 — `docs/behaviour.md`: the rulebook, and `konzept.md` as an artefact

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Write `docs/behaviour.md` to the workspace schema — the declarative rulebook of the shipped language, split per layer under `docs/behaviour/` (kernel, prelude, coreutils, notation modules, ProScript) — and freeze `docs/konzept.md` into `artefacts/docs-rewrite/`, with 2–3 earlier milestone versions from the git history filed in their sprints' artefacts (ADR 0184)
- **Category:** chore
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-071`, `T-049`

## Why

`konzept.md` plays the rulebook today, but it is a concept paper: 1,400 lines of German prose that
mixes rules with rationale, history, ADR references and interpreter structure. The workspace
schema expects `docs/behaviour.md` — present-tense rules only, read whole by `shape`, folded into by
`close-sprint` — and the coreutils sprint left its Behaviour context unfolded for this rewrite.

## What

- `docs/behaviour.md` as the index, one file per layer under `docs/behaviour/`, English, rules and
  invariants only: the kernel machine (dict, frames, tokens, units, eval order, types, catch/throw),
  the parsing layer (grammar, patterns, slots, lexical rules), the prelude, coreutils, the notation
  modules, the ProScript language including `T-049`'s forms. Rationale stays in `decisions.md`,
  structure in `architecture.md`.
- `docs/konzept.md` moves unchanged to `artefacts/docs-rewrite/konzept.md`, frozen with the sprint.
- 2–3 milestone versions of `konzept.md`, picked from its git history (e.g. the first v3 draft,
  the rewrite to the shipped state, the state before the kernel sprints), are extracted unchanged
  as `artefacts/{sprint}/konzept.md` into the sprint each one closed. No history narrative: v1 and
  v2 are the original concepts, kept by the user outside the repo.
- Every pointer into `konzept.md` is re-homed: `AGENTS.md`, `README.md`, `docs/`, `lib/` and
  `test/unit/` comments, open tickets.
- `AGENTS.md`' doc map shows `behaviour.md` and drops the "deliberately absent" note for it.

## Links

ADR 0184; `artefacts/coreutils/sprint.md` (Behaviour context), `T-106`.
