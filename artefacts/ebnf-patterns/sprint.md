# Sprint — ebnf-patterns

Date: 2026-10-11 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**EBNF patterns, and a test setup that doesn't know ProScript.** The sprint frames the run already
on this branch: patterns written in an EBNF notation defined in Protos itself (`examples/ebnf.prs`,
[spec](spec_ebnf-patterns.md), done). That run made ProScript one step more an ordinary program.
The rest of the sprint does the same on the test side: the corpus runner stops privileging
ProScript (`T-013`), the unit tests stop reading it (`T-047`), and the 3,200-line unit test file
is split up (`T-046`).

**Acceptance signal:** nothing under `bin/`, `lib/` or `test/` names `examples/proscript.prs`.
Every former `+proscript` case loads ProScript itself, and `test/` holds one file per suite.
`dune test` stays green, and no test is lost without a named reason.

## Non-goals

- **Changes to ProScript or the language.** Cases change how they load ProScript, not what it does.
- **The pattern open questions** `T-044` (alternation) and `T-045` (grammar-scoped slot) stay in
  the backlog.
- **A new test framework or corpus format.** The `in.src`/`out.*` layout and Alcotest stay.
- **Rewriting `docs/proscript.md`** for the EBNF ProScript. That belongs to the sprint-close docs pass.

## Behaviour context

No `behaviour.md`; `konzept.md` §9 (the acceptance corpus) is the slice. A case is a directory
with `in.src` and hand-approved `out.dict`/`out.trace`/`out.parse`/`out.error`, regenerated only by
`--bless`, which writes whatever the case produced. The runner `chdir`s into the case, so relative
`_read` paths resolve against it (ADR 0051/0099). What shall change: a case's prelude is part of its
own `in.src`, not a runner feature (`T-013`).

## Decisions

- [0095](sprint-decisions.md) A list splices and a key value is a slot as pattern element; `_bindraw` binds without deref
- [0096](sprint-decisions.md) `_bind* _get X` names a slot at eval time
- [0097](sprint-decisions.md) A `_rep` body may be terminals only; a terminal-led body iterates only on its lead terminal
- [0098](sprint-decisions.md) The EBNF scope lives in Protos, not in the core
- [0099](sprint-decisions.md) A relative `_read`/`_write` path resolves against the running file's directory
- [0100](sprint-decisions.md) A corpus case loads ProScript itself; the runner knows no prelude

---

## Board

### Tickets

- [`T-013`](../../backlog/T-013-corpus-proscript-path.md) The corpus runner's wired ProScript path — `bin/main.ml` holds `proscript_path = "examples/proscript.prs"` as a constant — the last place where one program is privileged · to test · [spec](spec_test-setup.md)
- [`T-047`](../../backlog/T-047-proscript-tests-to-corpus.md) ProScript unit tests move to the corpus — The unit suite `proscript` runs programs against `examples/proscript.prs` and `brainfck.prs` — move those tests into the corpus so the unit tests reference no ProScript at all · to test · [spec](spec_test-setup.md)
- [`T-046`](../../backlog/T-046-split-unit-tests.md) Split `test_protos.ml` — `test/test_protos.ml` is one 3,200-line file holding every unit suite — split it into one file per suite, still one `dune test` executable · to test · [spec](spec_test-setup.md)
