# AGENTS.md

Agent-agnostic project guide. Single source of truth for domain, structure, and code style. README.md is for users; this file is for contributors and AI agents.

## Domain

None (no matching domain master exists yet — see `~/.claude/domains/`). Standalone OCaml project; frameworks/toolchain are documented directly in `docs/dev.md`.

## Project outline

Protos — a self-extending rewriting language: a minimal dictionary-based core, grown at
runtime through a meta layer (`_word`/`_bind`/`_pattern`/`_macro`/`_rule`) into a user-extensible
surface syntax. This repo builds **Interpreter #1**, a from-scratch OCaml implementation
(no port of any prior prototype — see `docs/decisions.md` 0002).

- Language rules: `docs/behaviour.md`, one file per layer under `docs/behaviour/`; rationale in
  `docs/decisions.md`
- Interpreter structure & module contract: `docs/architecture.md`
- Prelude: `kernel/prelude.prs` installs the reader forms through `__bootstrap__`, the parser's only
  word, then binds every kernel op `_name` as a rule over its `__NAME__` native; the binary drives
  it before every program; its `_coreutils` loads coreutils once (ADR 0161, 0170, 0173, 0177, 0182)
- coreutils: `kernel/coreutils.prs`, the layer a language or program loads on demand with `_coreutils` — list and
  string utilities, named blanks, rulesets by handle, `_import` of modules (each read in isolation), `_comment`/`_tokengroup`/`_tokensingle`,
  what `_print` streams (`_string`), `_keys`/`_dump`; the notation modules
  `kernel/ebnf.prs`, `kernel/regex.prs`, `kernel/numbers.prs` (number literals beyond `digit+`) sit on
  it (ADR 0123, 0140, 0180, 0181, 0182)
- REPL: `kernel/repl.prs`, a program on coreutils — `dune exec bin/main.exe -- kernel/repl.prs` (ADR 0181)
- Bootstrap program: `examples/proscript.prs` — **ProScript** (`.prs` = Protos source), built on
  coreutils and the notation modules, explained layer by layer in `docs/proscript.md`. Not part of
  the interpreter: a program loads it itself (ADR 0058)
- Entry point: `bin/main.ml`; core modules under `lib/` (see `docs/architecture.md` for the
  module map — implemented; 612 unit tests (one module per suite in `test/unit/`) and the self-checking Protos tests in `test/protos/` (one file
  per layer, on `kernel/test.prs`, ADR 0183), all via `dune test`)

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

Docs are split by **lifespan**, and every fact has exactly one home:

- **durable** — `docs/`, truth about the shipped system, versioned with the code. Stands on its own: no durable doc links into `artefacts/`, the one exception being `docs/decisions.md`
- **living** — `backlog/`, open work, carried across sprints, editable throughout, dissolved once shipped
- **ephemeral** — `artefacts/`, process memory: live for the running sprint, frozen when `close-sprint` closes it

| Doc | Tier | Audience | Form | Content |
| --- | --- | --- | --- | --- |
| `README.md` | — | user | single | user-facing entry point |
| `AGENTS.md` | — | coding agent | single | this file: domain, structure, code style, conventions |
| `Projektdokumentation.md` | — | examiner | single | German course write-up (THM). A snapshot of the project, not a maintained doc — never a source of truth |
| `backlog/backlog.md` | living | agent · developer | single | the index of everything not yet pulled into a sprint: Draft · Backlog, one line per ticket; carries the `Next ticket` counter |
| `backlog/T-NNN-*.md` | living | agent · developer | per-ticket files | one unit of work in full (*what* and *why*), sharpened as understanding improves; stays put until `close-sprint` dissolves it. IDs match the old "BACKLOG N" numbering |
| `docs/behaviour.md` | durable | agent · developer | index | the rulebook of the shipped language: the layer stack, running a program, one link per layer |
| `docs/behaviour/*.md` | durable | agent · developer | one file per layer | declarative rules per layer — machine, parsing, prelude, coreutils, notations, ProScript; present tense, no rationale |
| `docs/decisions.md` | durable | agent · developer | append-only index | one flat line per settled decision, newest on top, linking the sprint that settled it; carries the `Next decision` counter |
| `docs/architecture.md` | durable | developer · agent | self-splitting | planned/implemented software structure |
| `docs/proscript.md` | durable | agent · developer | single | guided reading of `examples/proscript.prs` and the `kernel/ebnf.prs` and `kernel/regex.prs` it loads — every layer in source order, why it sits there, and its limits |
| `docs/dev.md` | durable | developer · agent | self-splitting | setup, env, build/debug workflows, dependency quirks |
| `test/protos/` | durable | agent · developer | one file per layer | self-checking Protos tests on `kernel/test.prs`: a green file prints only its `N/M passed` line; module fixtures in `test/protos/fixtures/` |
| `artefacts/{sprint}/sprint.md` | ephemeral | agent · developer | one per sprint | the sprint file: frame (goal, non-goals, decisions) above, board below |
| `artefacts/{sprint}/sprint-decisions.md` | ephemeral (frozen with the sprint) | agent · developer | append-only, one per sprint | the reasoning behind each decision `docs/decisions.md` indexes |
| `artefacts/{sprint}/` | ephemeral | agent · developer | stacking | specs and the rest of a sprint's run artifacts, bound to their sprint |
| `artefacts/interpreter-init/` | ephemeral (frozen) | agent · developer | stacking | the phase before the sprint cycle: `spec-interpreter1.md` (the original Interpreter #1 sketch), ADR 0001–0012 and the concept papers `konzept-v1.md`–`konzept-v3.md`. A **historical snapshot** — it describes modules that were never built (`cache.ml`) and names that are gone (`unit_parse`, `eval_build`); nothing durable may cite it |
| `.temp/` | ephemeral | agent | scratch | the one gitignored scratch root (e2e output, dispatch briefs/reports), cleared at `close-sprint`; nothing durable may point into it |

Deliberately absent: `CHANGELOG.md` (no releases — the git history is the record), `ASSETS.md` and `docs/design/` (no frontend).

## Current sprint

`docs-rewrite` — `artefacts/docs-rewrite/sprint.md`.
