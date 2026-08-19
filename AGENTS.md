# AGENTS.md

Agent-agnostic project guide. Single source of truth for domain, structure, and code style. README.md is for users; this file is for contributors and AI agents.

## Domain

None (no matching domain master exists yet — see `~/.claude/domains/`). Standalone OCaml project; frameworks/toolchain are documented directly in `docs/dev.md`.

## Project outline

Protos — a self-extending rewriting language: a minimal dictionary-based core, grown at
runtime through a meta layer (`_word`/`_bind`/`_pattern`/`_macro`/`_rule`) into a user-extensible
surface syntax. This repo builds **Interpreter #1**, a from-scratch OCaml implementation
(no port of any prior prototype — see `docs/decisions.md` 0002).

- Language design & rationale: `docs/konzept.md` (v3 concept paper)
- Interpreter implementation spec: `artefacts/spec-interpreter1.md`
- Bootstrap program: `examples/proscript.prs` — **ProScript** (`.prs` = Protos source), explained
  layer by layer in `docs/proscript.md`. Not part of the interpreter: a program loads it itself
  (ADR 0058)
- Entry point: `bin/main.ml`; core modules under `lib/` (see `docs/architecture.md` for the
  module map — implemented; 146 unit tests + a 48-case `corpus/` acceptance suite, all via `dune test`)

## Build / test / run

- Build: `dune build`
- Test:  `dune test`
- Run:   `dune exec bin/main.exe`

See `docs/dev.md` for the Windows PATH setup needed before these work.

## Conventions

Solo dev project. Conventional Commits (`feat`/`fix`/`docs`/`refactor`/`test`/`chore`),
simple one-branch-per-sprint workflow — see global CLAUDE.md.

### Code style

- OCaml: exhaustive pattern matching (no wildcard `_` catch-alls on ADTs central to the
  interpreter — the whole point of the ADT-heavy design in `artefacts/spec-interpreter1.md`
  is that missing element×role×type combinations become compile errors).
- Module boundaries follow `artefacts/spec-interpreter1.md` §12 exactly — don't merge or
  split modules ad hoc; if the boundary is wrong, that's a decision (`docs/decisions.md`),
  not a refactor.
- Comments: short and precise; skip restating what the type/name already says.

## Doc map

Docs are split by **lifespan**: `docs/` is DURABLE (truth about the shipped system, versioned with the code); `artefacts/` is EPHEMERAL (process/working memory, frozen per sprint). Work items are neither — they live on the kanban (`backlog.md` + `tickets/`).

| Doc | Tier | Audience | Form | Content |
| --- | --- | --- | --- | --- |
| `README.md` | — | user | single | user-facing entry point |
| `AGENTS.md` | — | coding agent | single | this file: domain, structure, code style, conventions |
| `Projektdokumentation.md` | — | examiner | single | German course write-up (THM). A snapshot of the project, not a maintained doc — never a source of truth |
| `backlog.md` | board | agent · developer | single | the index of everything open: Draft · Backlog, one line per ticket |
| `tickets/` | board | agent · developer | per-ticket files | `T-NNN-{slug}.md` — one unit of work in full, written once then frozen. IDs match the old "BACKLOG N" numbering |
| `docs/konzept.md` | durable | agent · developer | single | language design & semantics — fills the SSOT/rulebook role of `behaviour.md` for this project |
| `docs/decisions.md` | durable | agent · developer | append-only index | one line per settled decision, grouped by the sprint that took it |
| `docs/decisions/{sprint}.md` | durable | agent · developer | append-only, one file per sprint | the ADR bodies: context, decision, consequences |
| `docs/architecture.md` | durable | developer · agent | self-splitting | planned/implemented software structure |
| `docs/proscript.md` | durable | agent · developer | single | guided reading of `examples/proscript.prs` — every layer in source order, why it sits there, and the nesting limits |
| `docs/dev.md` | durable | developer · agent | self-splitting | setup, env, build/debug workflows, dependency quirks |
| `corpus/` | durable | agent · developer | per-case dirs | §9 acceptance suite: `in.src` + hand-approved `out.*`; `dune test` gate. Regenerate with `--bless` (see `docs/dev.md`) |
| `artefacts/spec-interpreter1.md` | ephemeral (frozen spec) | agent · developer | single | Interpreter #1 implementation spec, referenced by architecture.md |
| `artefacts/{sprint}/` | ephemeral | agent · developer | stacking | workflow run artifacts (plan/spec/e2e/impl-report/…) and the sprint board, bound to their sprint |

Deliberately absent: `docs/behaviour.md` (that role is `konzept.md`), `CHANGELOG.md` (no releases — the git history is the record), `ASSETS.md` and `docs/design/` (no frontend).

## Current sprint

None. Last closed: `file-io-names`, merged to `main` — file I/O, the `_exec`-driven import, the
core-instruction rename, plus an unplanned ProScript list-access layer (ADR 0051–0063). Since
then, maintenance only: two REPL-found bugs on branch `proscript-fixes` (ADR 0064).

Open work is on the board — `backlog.md`, 17 tickets. Next step is `open-sprint`.

<!-- The only living pointer that belongs in AGENTS.md. Other living state has a lifespan-correct
     home: goals → the sprint's `sprint.md`; open work and open decisions → `backlog.md` +
     `tickets/`; settled decisions → `docs/decisions.md`; gotchas/learnings → project memory
     (`maintain-memory`). -->
