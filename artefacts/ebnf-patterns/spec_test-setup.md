# Spec — Test setup without ProScript

Date: 2026-10-11 · Status: approved · Tickets: `T-013`, `T-047`, `T-046`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

ProScript is a program, not part of Protos (ADR 0058), yet the test setup still knows it. The
corpus runner prepends it to every `+proscript` case through a hard-coded path. The unit suite
`proscript` reads `examples/proscript.prs` and `examples/brainfck.prs` directly. And every unit
suite lives in one 3,200-line `test/test_protos.ml`. After this spec nothing in `bin/`, `lib/` or
`test/` loads ProScript. It is a fixture that corpus cases load themselves, and the unit tests are
split one file per suite.

## Scope

- **In:** self-loading corpus cases and the removal of the runner's prelude plumbing (`T-013`); the
  12 tests of the `proscript` unit suite moving to the corpus (`T-047`); splitting the unit test
  file (`T-046`).
- **Out:** any change to ProScript, to the language or to the corpus format; `corpus/word-selfload`
  (it already self-loads and deliberately dumps the read string; leave it as is); `docs/proscript.md`.

## Approach

**Load idiom (ADR 0100).** A case that speaks ProScript starts its `in.src` with:

```
_read PRS _word ../../examples/proscript.prs
_exec PRS
_del PRS
```

ADR 0099 resolves the path against the case's own directory, so this works both from the repo
root and from dune's `_build` copy. `_del PRS` keeps the source text out of `out.dict`. A trial on
`seq-iteration` and `import-proscript` left every `out.*` **byte-identical**, so the expected files
of all 48 cases should not change at all. The three extra lines shift the case's line numbers,
but the corpus compares only the error class.

**Unit tests → corpus.** Each `proscript`-suite test becomes a case written in the load idiom.
Where an existing case already asserts the same thing, it maps to that case and no new case is
added. The cases are blessed and then reviewed by hand against the unit test's assertions.

**Split.** Each Alcotest suite registered in `Alcotest.run` today gets its own module in `test/`.
Each module exposes `suite`. `test_protos.ml` shrinks to the runner, and everything shared goes
into a helpers module. It stays one dune `test` executable, because every `.ml` in `test/` belongs
to it.

## Components

- **`bin/main.ml`** — `run_source` loses `?proscript`, `run_case`/`run_corpus` lose `~proscript`.
  `proscript_name`, `proscript_path`, `prelude_dir`, the `+proscript` check and the T-013 comments
  are removed. Comments that still describe a prepended prelude are updated to describe the present.
- **`corpus/*/`** — the 48 `+proscript` markers are deleted and the idiom is prepended to their
  `in.src`. A `notes` file that mentions the marker is updated. New cases for `T-047`, named for
  what they show (kebab-case like the existing ones).
- **`dune` (root)** — the corpus rule's deps keep `examples/proscript.prs` and `examples/ebnf.prs`
  as fixtures and add `examples/brainfck.prs`. The comment no longer says "against ProScript".
- **`test/`** — `test_protos.ml` (runner only), one `test_<suite>.ml` per suite (`lex`, `grammar`,
  `parse`, `build`, `groups`, `frame`, `eval`, `quote`, `oracle`), and `helpers.ml`. `test/dune`
  loses its `deps` on `examples/`.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** the existing unit suite and corpus are the gate. `T-047`'s new corpus cases are
  its tests. `T-013`/`T-046` must leave the outputs and the counts unchanged (unit count drops only
  by the tests `T-047` moves).
- **Smoke script:** —
- **Delegation:** packages 1–2 inline, package 3 delegated (user call: only the split goes to a
  subagent, since it has to read the whole file).

## Implement packages

1. **Self-loading corpus** — ticket: `T-013` · files: `bin/main.ml`, `dune`, `corpus/*/+proscript`,
   `corpus/*/in.src`, `corpus/*/notes`
   - [ ] no `+proscript` file remains; each former marker case starts with the three-line idiom
   - [ ] `bin/main.ml` contains no `proscript`/`prelude` identifier or path; `grep -rni proscript bin/ lib/` hits only comments that describe the language, not the runner
   - [ ] `dune exec bin/main.exe -- --corpus corpus --bless` changes **no** `out.*` file (`git status corpus/` shows only `in.src`/`notes`/deleted markers); a diff that does appear is explained before it is accepted
   - [ ] `docs/dev.md` describes the corpus without the marker; ADR 0100 recorded (`sprint-decisions.md` + `docs/decisions.md`, superseding 0008)
2. **ProScript tests to the corpus** — ticket: `T-047` · files: `test/test_protos.ml`, `test/dune`, `corpus/`, `dune`
   - [ ] each of the 12 `proscript`-suite tests maps to a corpus case (new, or an existing one that asserts the same); the commit message or the case `notes` record the mapping
   - [ ] brainfck runs as a case that `_read`s and `_exec`s `examples/brainfck.prs` itself (no copy of the program), so ADR 0099's nested relative load is exercised
   - [ ] the line-comment-at-EOF tests become cases whose `in.src` has **no trailing newline**
   - [ ] `for` over a scalar becomes an `out.error` case (`RunError`). The unit test's reason check ("expected a sequence") is covered by a core unit test without ProScript; add one if `eval` doesn't have it yet
   - [ ] `proscript_suite`, `real_proscript`, `run_proscript`, `brainfck_body` and `test/dune`'s `deps` are gone; no code in `test/` opens a file under `examples/`
   - [ ] every new case's `out.*` was read and matches the asserted values of the unit test it replaces
3. **Split the unit test file** — ticket: `T-046` · files: `test/*.ml`, `test/dune`
   - [ ] one module per suite as in Components, plus `helpers.ml`; `test_protos.ml` only calls `Alcotest.run` with the same suite names in the same order
   - [ ] each test sits in the file of the suite that registers it; a mini prelude or helper used by one suite only lives in that suite's file
   - [ ] the same number of unit tests, with the same names, all green; no test body changed
   - [ ] `AGENTS.md`'s test count and the layout in `docs/dev.md` match the new structure

## Acceptance criteria

- [ ] `dune test`: all unit tests and the whole corpus green (`N/N passed` checked explicitly, see `docs/dev.md`)
- [ ] `grep -rn "examples/" bin/ lib/ test/` finds no file access, only comments
- [ ] no `+proscript` marker and no `proscript_path` anywhere; the runner treats every case alike
- [ ] `test/` holds one file per suite and a runner
