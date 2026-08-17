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

Docs are split by **lifespan**: `docs/` is DURABLE (truth about the shipped system, versioned with the code); `artefacts/` is EPHEMERAL (process/working memory, frozen per sprint).

| Doc | Tier | Audience | Form | Content |
| --- | --- | --- | --- | --- |
| `README.md` | — | user | single | user-facing entry point |
| `AGENTS.md` | — | coding agent | single | this file: domain, structure, code style, conventions |
| `docs/backlog.md` | durable | agent · developer | single | deliberately deferred work that outlives a sprint — why it waits and what it is entangled with |
| `docs/konzept.md` | durable | agent · developer | single | language design & semantics — fills the SSOT/rulebook role of `behaviour.md` for this project |
| `docs/decisions.md` | durable | agent · developer | append-only ledger | ADR-lite decision log |
| `docs/architecture.md` | durable | developer · agent | self-splitting | planned/implemented software structure |
| `docs/proscript.md` | durable | agent · developer | single | guided reading of `examples/proscript.prs` — every layer in source order, why it sits there, and the nesting limits |
| `docs/dev.md` | durable | developer · agent | self-splitting | setup, env, build/debug workflows, dependency quirks |
| `corpus/` | durable | agent · developer | per-case dirs | §9 acceptance suite: `in.src` + hand-approved `out.*`; `dune test` gate. Regenerate with `--bless` (see `docs/dev.md`) |
| `artefacts/spec-interpreter1.md` | ephemeral (frozen spec) | agent · developer | single | Interpreter #1 implementation spec, referenced by architecture.md |
| `artefacts/{sprint}/` | ephemeral | agent · developer | stacking | future workflow run artifacts (plan/spec/e2e/impl-report/…), bound to their sprint |

## Current sprint

`file-io-names` — file I/O (`_read`/`_write` on whole files), an import bootstrap (`_exec` on a
string, driven live), and the core-instruction rename pass. Scope in
`artefacts/file-io-names/sprint-plan.md`, decisions ADR 0051–0063.

- **Spec 1 done** — `artefacts/file-io-names/spec_file-io-import.md`: `_read`/`_write`, `_input`,
  `_exec` on a string, `import` as a ProScript rule, source identity in errors (ADR 0051–0054, 0057).
- **Spec 2 done** — `artefacts/file-io-names/spec_rename-word.md`: the rename pass (`_del`,
  `_whilenot0`, `_whileneg`, `_rule`, `_ruleright`, `_bind*`, `_word`), `Term`/`TTerm` out of the
  value model, `_word` in operand and expression position, and the prelude → ProScript move with
  `--prelude` deleted (ADR 0055/0056, 0058–0060; resolves BACKLOG 7, opens BACKLOG 13).

- **Unplanned, after the specs** — a ProScript layer the sprint plan never named, driven by
  writing real programs against it: reading and writing list access (`lengthof`, `a [ i ]`,
  `a ( i ) = v`), the precedences that go with them, `WBODY_M` so a `while` survives an `if` in
  its body, and `LSEQ` so reading does not coerce (ADR 0062/0063, opens BACKLOG 14).
  `examples/bubblesort.prs` runs; guided reading in `docs/proscript.md`.

**Sprint closed** — scope check green (both specs done, 145 unit tests + 48 corpus cases, docs
current). No `CHANGELOG.md` in this project, so the git history is the record. The merge to
`main` is the user's (28 commits, clean fast-forward); the next sprint is not planned yet, so
this pointer stays here until `sprint-cycle` moves it.
Previous sprint `sequences-types` is closed and merged to `main`.

**Maintenance since, branch `proscript-fixes`** (no sprint — two REPL-found bugs): `OR_M` set its
default before `_exec NOT_M` clobbered the shared `RES` scratch, so `or` computed `(not L) and R`;
and the static bind guard rejected every rule expression from a non-value slot, which made
`{ … }` unusable in `if`/`while`/`for` (ADR 0064, hotfix — BACKLOG 9 stays open, reduced).

<!-- The only living pointer that belongs in AGENTS.md. Other living state has a lifespan-correct
     home: goals → the sprint's `sprint-plan.md`; open decisions → `docs/decisions.md` (Status
     `proposed`); gotchas/learnings → project memory (`maintain-memory`). -->
