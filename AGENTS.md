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
- Interpreter structure & module contract: `docs/architecture.md`
- Bootstrap program: `examples/proscript.prs` — **ProScript** (`.prs` = Protos source), explained
  layer by layer in `docs/proscript.md`. Not part of the interpreter: a program loads it itself
  (ADR 0058)
- Entry point: `bin/main.ml`; core modules under `lib/` (see `docs/architecture.md` for the
  module map — implemented; 171 unit tests + a 59-case `corpus/` acceptance suite, all via `dune test`)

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
  interpreter — the whole point of the ADT-heavy design is that missing element×role×type
  combinations become compile errors).
- Module boundaries follow the **Module map** in `docs/architecture.md` exactly — don't merge or
  split modules ad hoc; if the boundary is wrong, that's a decision (`docs/decisions.md`),
  not a refactor.
- Comments: short and precise; skip restating what the type/name already says.

## Doc map

Docs are split by **lifespan**: `docs/` is DURABLE (truth about the shipped system, versioned with the code); `artefacts/` is EPHEMERAL (process/working memory, frozen per sprint). Work items are neither — they live on the kanban in `backlog/` (the board `backlog.md` plus one file per ticket).

| Doc | Tier | Audience | Form | Content |
| --- | --- | --- | --- | --- |
| `README.md` | — | user | single | user-facing entry point |
| `AGENTS.md` | — | coding agent | single | this file: domain, structure, code style, conventions |
| `Projektdokumentation.md` | — | examiner | single | German course write-up (THM). A snapshot of the project, not a maintained doc — never a source of truth |
| `backlog/backlog.md` | board | agent · developer | single | the index of everything not yet pulled into a sprint: Draft · Backlog, one line per ticket |
| `backlog/T-NNN-*.md` | board | agent · developer | per-ticket files | one unit of work in full, written once then frozen; dissolves at `close-sprint`. IDs match the old "BACKLOG N" numbering |
| `docs/konzept.md` | durable | agent · developer | single | language design & semantics — fills the SSOT/rulebook role of `behaviour.md` for this project |
| `docs/decisions.md` | durable | agent · developer | append-only index | one flat line per settled decision, newest on top, linking the sprint that settled it |
| `docs/architecture.md` | durable | developer · agent | self-splitting | planned/implemented software structure |
| `docs/proscript.md` | durable | agent · developer | single | guided reading of `examples/proscript.prs` — every layer in source order, why it sits there, and the nesting limits |
| `docs/dev.md` | durable | developer · agent | self-splitting | setup, env, build/debug workflows, dependency quirks |
| `corpus/` | durable | agent · developer | per-case dirs | §9 acceptance suite: `in.src` + hand-approved `out.*`; `dune test` gate. Regenerate with `--bless` (see `docs/dev.md`) |
| `artefacts/{sprint}/sprint.md` | ephemeral | agent · developer | one per sprint | the sprint file: frame (goal, non-goals, decisions) above, board below |
| `artefacts/{sprint}/sprint-decisions.md` | ephemeral (frozen with the sprint) | agent · developer | append-only, one per sprint | the reasoning behind each decision `docs/decisions.md` indexes |
| `artefacts/{sprint}/` | ephemeral | agent · developer | stacking | specs and the rest of a sprint's run artifacts, bound to their sprint |
| `artefacts/interpreter-init/` | ephemeral (frozen) | agent · developer | stacking | the phase before the sprint cycle: `spec-interpreter1.md` (the original Interpreter #1 sketch) and ADR 0001–0012. A **historical snapshot** — it describes modules that were never built (`cache.ml`) and names that are gone (`unit_parse`, `eval_build`); nothing durable may cite it |

Deliberately absent: `docs/behaviour.md` (that role is `konzept.md`), `CHANGELOG.md` (no releases — the git history is the record), `ASSETS.md` and `docs/design/` (no frontend).

## Current sprint

`core-expressions` — es gibt nur noch Ausdrücke. Die Kategorie-Trennung `UCore`/`UMeta`/`UExpr`
fällt: Kern-Ops und die Meta-Ebene werden Nuds im Pratt-Parser (ADR 0071, 0074), der implizite
Write-Back aus konzept §1.4 fällt (ADR 0072/0078), und ein Makro liefert den Wert seiner letzten Unit
(ADR 0073). Tragender Befund: `arg` ist ein Duplikat von `node` + `coerce` — Wert- und
Target-Position fallen seit ADR 0065 von selbst aus dem Slot-Sort-Guard. Frame, Entscheidungen
und Board: `artefacts/core-expressions/sprint.md`, sechs Tickets (T-025 · T-003 · T-027 ·
T-026 · T-007 · T-028).

Abnahmesignal, erfüllt: `examples/brainfck.prs` läuft mit inline geschriebenen Regeln —
`_rule 3 _pattern " + " _end { … }`, ohne die benannten Zwischenmakros — und gibt unverändert
`4 2 3 4 6 8` aus.

**Abgeschlossen 2026-08-21.** Alle sechs Tickets sind `done` und aufgelöst; das Board in
`artefacts/core-expressions/sprint.md` ist eingefroren und hält sie als Record. Ergebnis:
`build.ml` 342 → 143 Zeilen (der zweite, grammatikblinde Leser ist weg), die Prelude 275 → 181,
171 Unit-Tests und 59 Corpus-Fälle grün. Der Interpreter als Ganzes blieb dabei gleich gross
(2335 → 2318 Zeilen) — gespart wurde in der Sprache, nicht im Code. Performance-neutral
(`artefacts/perf-bubblesort.md`).

Der Vorgänger `pattern-slots` ist geschlossen und in `main` gemerged. Alles nicht Gezogene bleibt
in `backlog/backlog.md` (15 Tickets).
