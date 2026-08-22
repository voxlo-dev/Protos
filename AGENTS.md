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

`unit-boundaries` — **abgeschlossen und nach `main` gemerged** (2026-08-22, Merge `f1604af`); das
Board ist aufgelöst, die vier Ticketdateien sind dissolved. Der nächste Sprint wird mit
`open-sprint` eröffnet, das diesen Zeiger weitersetzt.

Die Unit-Grenze gehört der Grammatik. Alle vier Pakete gefahren, alle vier
Tickets `done`: `Lex.consume_to_eol` ist weg, eine Unit ist ein maximaler Pratt-Parse
(ADR 0079), EOL ist als Dict-Default `EOL` in Patterns schreibbar (0081), `_unit` markiert eine
Statement-Regel (0082), am Zeilenumbruch entscheiden drei Anwärter in fester Reihenfolge (0083),
ein Quote konsumiert einen schliessenden Umbruch nicht (0084), und `_bindbody` macht die
Body-Ebene strukturell (0085). `_delim` wurde nicht gebaut (0080) — `T-001`s Prämisse ist falsch
statt ungelöst. `T-012` lief mit `T-008` zusammen statt danach: sobald `//` aus dem Tokenizer
fällt, wird Kommentartext zu Tokens.

Frame, Entscheidungen und Board: `artefacts/unit-boundaries/sprint.md`, Spec
`artefacts/unit-boundaries/spec_unit-boundaries.md` (Status done).

Abnahmesignal erreicht: `lib/lex.ml` enthält nur noch den Tokenizer — kein `//`, keine
Delimiter-Liste, keine Segmentierung, und er kann nicht mehr fehlschlagen. Ein mehrzeiliges
`if … then { … } else { … }` parst mit einem Statement pro Zeile ohne `;`, ein Zeilenkommentar ist
eine Regel in `examples/proscript.prs`. 188 Unit-Tests, 61 Corpus-Fälle.

Nachlauf (kein Paket, kein Ticket): das Durchgehen der Beispiele auf die neue Syntax hat zwei Hälften
nachgereicht, die P1–P4 schuldig geblieben waren. `_unit` heisst jetzt wirklich Statement — eine markierte
Regel betritt `led_loop` nicht (0086) —, und eine wertlose Unit überschreibt das Ergebnisregister eines
Rumpfes nicht mehr (0087, Frame 0 macht das seit jeher so). Beides fiel an `brainfck.prs`/`bubblesort.prs`
auf, lag aber still auch in ProScripts eigenem `and`/`or`.

Bewusst offen geblieben: `T-004`/`T-005` (Grammatikwachstum innerhalb eines Rumpfes — der
Extent-Scan parst, evaluiert aber nicht, ADR 0080 steht). Alles nicht Gezogene bleibt in
`backlog/backlog.md` (23 Tickets).
