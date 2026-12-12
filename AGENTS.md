# AGENTS.md

Agent-agnostic project guide: domain, structure, code style, conventions, where each doc lives.
`README.md` is for users; this file is for contributors and AI agents.

## Domain

None — no domain master fits. A standalone OCaml project; its toolchain is in `docs/dev.md`.

## Project outline

Protos is a self-extending rewriting language: a small kernel of natives over a dictionary and a
frame stack, grown at runtime through rules into surface languages of the program's choosing. This
repo is its OCaml interpreter, written from scratch.

A program runs on a stack of layers, each ordinary Protos code over the one below:

- **Kernel** — `lib/`, entered from `bin/main.ml`: tokeniser, unit boundary, runtime grammar,
  parser, evaluator and the natives. The parser knows one word, `__bootstrap__`; every other form
  is installed by a layer.
- **Prelude** — `kernel/prelude.prs`, driven before every program (`--bare` skips it): installs the
  reader forms and binds each kernel op `_name` as a rule over its native.
- **coreutils** — `kernel/coreutils.prs`, loaded on demand with `_coreutils`: rulesets by handle,
  modules through `_import`, comments and token groups, list and string utilities, value
  formatting for `_print`.
- **Notation modules** — `kernel/ebnf.prs`, `kernel/regex.prs`, `kernel/numbers.prs`: EBNF and
  regex patterns, number literals; imported by the languages that use them.
- **Languages and programs** — `examples/proscript.prs` (ProScript, the efficient surface language
  programs load), `examples/proscript-demo.prs` (the small ProScript the tutorial builds),
  `kernel/repl.prs` (the REPL), `kernel/test.prs` (the test framework) and the example programs.

## Build / test / run

- Build: `dune build`
- Test: `dune test` — the unit suite in `test/unit/` (one module per suite) and the
  self-checking Protos tests in `test/protos/` (one file per layer, one process per file)
- Run: `dune exec bin/main.exe -- FILE`; the REPL is `kernel/repl.prs`

`docs/dev.md` has the Windows PATH setup these need, the CLI flags and the benchmark.

## Conventions

Solo project. Conventional Commits (`feat`/`fix`/`docs`/`refactor`/`test`/`chore`), one branch
per sprint, merged to `main` at sprint close — see the global `AGENTS.md`.

### Code style

- OCaml: exhaustive pattern matching — no wildcard `_` catch-all on an ADT central to the
  interpreter, so a missing element×role×type combination is a compile error.
- Module boundaries follow the module map in `docs/architecture.md`; moving one is a decision
  (`docs/decisions.md`), not a refactor.
- Comments: English, short, one level above the code — what a part is for and why, nothing the
  name already says. In `.prs` programs no ticket, ADR or sprint references.

## Doc map

Docs are split by **lifespan**, and every fact has exactly one home:

- **durable** — `docs/`, truth about the shipped system, versioned with the code. No durable doc
  links into `artefacts/`, except `docs/decisions.md`
- **living** — `backlog/`, open work carried across sprints, dissolved once shipped
- **ephemeral** — `artefacts/`, process memory: live for the running sprint, frozen at its close

| Doc | Tier | Audience | Form | Content |
| --- | --- | --- | --- | --- |
| `README.md` | — | user | single | the entry point: what Protos is, install, run, links into the product docs |
| `AGENTS.md` | — | coding agent | single | this file |
| `docs/product/` | durable | user | index + pages | the user docs: `index.md`, a reference page per layer under `reference/`, the ProScript tutorial under `tutorials/` |
| `docs/behaviour.md` | durable | agent · developer | index | the rulebook of the shipped language: the layer stack, running a program, one link per layer |
| `docs/behaviour/*.md` | durable | agent · developer | one file per layer | declarative rules per layer — machine, parsing, prelude, coreutils, notations, ProScript; present tense, no rationale |
| `docs/architecture.md` | durable | developer · agent | self-splitting | the interpreter's structure and module map |
| `docs/decisions.md` | durable | agent · developer | append-only index | one line per settled decision, newest on top, linking the sprint that settled it; carries the `Next decision` counter |
| `docs/dev.md` | durable | developer · agent | self-splitting | setup, environment, build/debug workflows, CLI flags, benchmark, dependency quirks |
| `test/protos/` | durable | agent · developer | one file per layer | self-checking Protos tests on `kernel/test.prs`: a green file prints only its `N/M passed` line; module fixtures in `fixtures/` |
| `backlog/backlog.md` | living | agent · developer | single | the roadmap and the index of every ticket not on a sprint: Draft · Backlog; carries the `Next ticket` counter |
| `backlog/T-NNN-*.md` | living | agent · developer | per-ticket files | one unit of work (*what* and *why*); stays put until `close-sprint` dissolves it |
| `artefacts/{sprint}/sprint.md` | ephemeral | agent · developer | one per sprint | the sprint file: frame (goal, non-goals, decisions) above, board below |
| `artefacts/{sprint}/sprint-decisions.md` | ephemeral | agent · developer | append-only, one per sprint | the reasoning behind each decision `docs/decisions.md` indexes |
| `artefacts/{sprint}/` | ephemeral | agent · developer | stacking | specs and the other run artifacts of a sprint; frozen concept papers (`konzept*.md`) and course write-ups are historical snapshots that nothing durable cites |
| `.temp/` | ephemeral | agent | scratch | the gitignored scratch root, cleared at `close-sprint`; nothing durable points into it |

Deliberately absent: `CHANGELOG.md` (the git history and the sprint boards are the record),
`ASSETS.md` and `docs/design/` (no frontend).

## Current sprint

`compiled-bodies` — `artefacts/compiled-bodies/sprint.md`
