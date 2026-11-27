# Spec — Protos test framework

Date: 2026-11-27 · Status: done · Tickets: `T-094`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

The corpus pins every case as golden files; `out.dict` is 28,574 of ~32,800 fixture lines, so a
change to a layer's private keys rewrites dozens of cases, needs `--bless` and hides the real failure.
Tests that check themselves, written in Protos, pin only a case's point: a green run is silent, a red
test is one line.

## Scope

- **In:** the native `_output`; the module `kernel/test.prs`; the `test/protos/` directory with its dune
  rule; a self-test of the framework; the pilot — the 8 coreutils corpus cases (`comment-quote-core`,
  `coreutils-format`, `coreutils-once`, `dsl-after-unload`, `import-isolation`, `module-core`,
  `quote-comment-rules`, `ruleset-core`) rewritten as tests and their corpus directories removed.
- **Out:** every other corpus case, the removal of `corpus/`, `--bless` and the OCaml runner (`T-097`);
  the benchmark (`T-098`); one output native (`T-099`); the OCaml unit tests.

## Approach

A test file is an ordinary Protos program: it loads coreutils, imports `test.prs` by a path relative
to itself (ADR 0099), runs `_test` blocks and ends with `_report`. Assertions compare values with
coreutils' `_eq` and render them with `_string`. Errors are already values: the kernel throws every
interpreter error to `ERROR` as `[KIND, MESSAGE, WHERE]` (ADR 0166), so `_catch ERROR` is all a test
needs to pin one, a ParseError included (`_eval` over a source string). Printed text is captured by
the native `_output`, which reroutes the interpreter's print hook (`Eval.emit`) while its macro runs,
so it sees every printer. The dune rule runs each file under `test/protos/` as its own process (one fresh
dictionary per file); a red file exits non-zero through the fallback printer, so the gate needs no
OCaml of its own. The old corpus keeps running beside it until `T-097`.

## Behaviour delta

- **`_output M`** (kernel op, `__OUTPUT__`): runs the macro M and yields, as a string, the text
  everything in M printed, in order; nothing of it reaches stdout. Nested `_output`s capture
  innermost-first. An error or throw out of M restores the previous print hook and passes on.
- **`test.prs`** (coreutils module, imported): `_test NAME M` · `_expect ACTUAL EXPECTED` ·
  `_expect_error KIND M` · `_report NAME`. A passing test prints nothing. Each failed check prints one
  line `NAME: expected E, got A` (E and A through `_string`); an error escaping a test's body fails it
  with one line `NAME: KIND MESSAGE` and the file goes on with the next test. `_report NAME` prints
  `NAME: P/T passed` and throws to `ERROR` when any test failed, ending the run with exit code 1.
- **Acceptance gate (§9):** `dune test` runs, beside the unit tests and the corpus, every file under
  `test/protos/` as its own run; a file shares one dictionary among its tests.

## Components

- **`lib/native.ml` — `op_output`:** `op1 "_output" OValue` over a macro: saves `!Eval.emit`, installs
  a collector that appends what the stream would have printed (`Eval.trace_line` of the value), runs
  the macro like `op_catch` does (`exec_value`), restores the hook on every exit path (`Fun.protect`),
  yields the text with `seq_of_string`. Listed in `all`.
- **`kernel/prelude.prs`:** binds `_output` at `_OP_PREC` over `__OUTPUT__`, next to `_print`
  (`_bindraw A`).
- **`kernel/test.prs`:** a coreutils module (coreutils conventions: `_`-words, values as operands,
  private keys `_TS_*`), with a `<<<TEXT>>>` literal for expected text. State: the current test name, counters for tests run and failed, a flag for
  the current test. `_test NAME M` runs M under `_catch ERROR`, turns an escaping error triple into a
  failure line; `_expect A E` compares with `_eq`; `_expect_error KIND M` runs M under `_catch ERROR`,
  passes when the result is an error triple whose kind is KIND, and yields the triple, so a test can
  check the message too; `_report NAME` as above. Failure lines go through the kernel printer, so a
  test of the framework can capture them with `_output`.
- **`test/protos/`:** one file per layer, named after it — this spec adds `test/protos/test.prs` (the self-test)
  and `test/protos/coreutils.prs` (the pilot); module fixtures the pilot imports sit in `test/protos/fixtures/`.
  A comment above a test says in one line what it pins (from the case's `notes`).
- **`dune` (root):** a second `runtest` rule beside the corpus rule, one `run` per test file, deps
  `(source_tree tests)` plus the kernel and example files the tests load.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `_output` — one Alcotest case in `test/unit/test_eval.ml` (captures kernel `_print`,
  nests, restores the hook after an error); `test.prs` — `test/protos/test.prs` checks a pass is silent, a
  failed `_expect` gives its one line, an escaping error fails only its test, `_expect_error` matches
  kind and yields the triple, `_report` throws on a failure (each checked under `_output`/`_catch
  ERROR`, the counters saved and restored around them); the pilot is its own acceptance test.
- **Smoke script:** —
- **Delegation:** inline
- **e2e test case:** —

## Implement packages

1. **`_output` and the framework** — the native, its prelude binding and unit test; `kernel/test.prs`;
   `test/protos/test.prs`; the dune rule · ticket: `T-094` · files: `lib/native.ml` (`op_catch`, `op_print`,
   `all`), `lib/eval.ml` (`emit`, `trace_line`), `kernel/prelude.prs`, `kernel/coreutils.prs`
   (conventions, `_eq`, `_string`), `test/unit/test_eval.ml`, `dune`
   - [x] `_output _macro _print 1 _print 2 _end` yields `12` and prints nothing; the hook is restored after an error in M
   - [x] `test/protos/test.prs` runs green, silently except its `_report` line, and every self-test check above holds
   - [x] a deliberately failing `_expect` in a scratch file makes `dune test` red with one readable line
2. **Pilot: the coreutils cases** — `test/protos/coreutils.prs` (+ `test/protos/fixtures/`) covering what the 8
   cases' `notes` say they check; the 8 corpus directories removed · ticket: `T-094` · files:
   `corpus/{the 8}/` (`in.src`, `notes`, fixture `.prs`), `test/protos/`, `dune`
   - [x] every point a removed case's `notes` names maps to a test (listed in the run's report, case → tests)
   - [x] `dune test` green: unit tests, the remaining 152 corpus cases, both test files

## Acceptance criteria

- [x] `_output` captures every printer and restores the hook on every exit path (unit test)
- [x] a green test file prints only its `_report` line; a red one prints one line per failed check and exits 1
- [x] an interpreter error is pinned by kind through `_expect_error`, a ParseError from a source string included
- [x] each file under `test/protos/` runs as its own process from `dune test`
- [x] the coreutils cases live as tests; `corpus/` holds 152 cases, all green — 7 of the 8 moved, `quote-comment-rules`
  pins ProScript surface (`comment "#"`, `quote`) and moves with the ProScript layer in `T-097`
