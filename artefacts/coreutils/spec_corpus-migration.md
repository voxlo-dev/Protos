# Spec — Corpus migration into the Protos tests

Date: 2026-11-27 · Status: done · Tickets: `T-097`

Feature spec for a custom subagent-driven run (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`):
packages 1–6 go one at a time to a fresh `package-worker`, package 7 and the docs run inline.

## Goal / problem

152 corpus cases still pin golden files beside the self-checking tests of ADR 0183. Rewrite each one
worth keeping as tests in `test/protos/`, then remove the corpus and its OCaml runner, so `dune test`
has one acceptance suite.

## Scope

- **In:** every remaining corpus case (lists below); tests for every program in `examples/`; removing
  `corpus/`, `--corpus`/`--bless`, the corpus dune rule and what of `lib/oracle.ml` only the corpus uses.
- **Out:** interpreter or kernel changes (a bug found is reported, not fixed); the benchmark (`T-098`);
  the OCaml unit tests.

## Approach

Each layer file follows `test/protos/coreutils.prs`, the pilot: header (`_coreutils`, `test.prs` imported in
ruleset `tests`, `;` notes in ruleset `notes`), then one section per case or merged group — the case's
program at the top level, a `_test` right after pinning what its `notes` say it checks, `_report` at the
end. Read the memory note `protos-tests-share-one-process` (project memory) before writing a file.

## Components

- **Framework** (`kernel/test.prs`, read-only): `_test NAME M` · `_expect ACTUAL EXPECTED` (by `_eq`) ·
  `_expect_error KIND M` (yields `[KIND, MESSAGE, WHERE]`) · `_report NAME` · `<<<TEXT>>>` a string
  literal with blanks and line breaks · kernel `_output M` yields what M printed. Errors are values through
  `_catch ERROR` (ADR 0166). `_list`/`_text` collect to the line end: an `_expect` with one goes last on
  its line, or the list is stored first.
- **Layer files** under `test/protos/`, each with its own `runtest` rule in the root `dune`, deps the
  kernel and example files it loads; module fixtures in `test/protos/fixtures/`, named apart per file.
- **Under coreutils `_print` is coreutils'** (adds a line break, formats via `_string`); a case that pins
  the kernel's own printing captures through `_output` and says so in its note.
- **Files a test writes** end in `.tmp` and are removed by the test; add `test/protos/**/*.tmp` to
  `.gitignore` in the first package that writes one.
- A case needing a CLI flag (`args`) goes to a file of its own whose dune rule passes the flag.

### Rules for every package (the worker's standing brief)

1. Write a test from the case's `notes` and `in.src`; read its `out.*` only for a value the notes do not
   give. Pin the point, never a dump. Comment one line above a test: what it pins, the case it came from.
2. Merge overlapping cases into one test; drop a case only when another test pins all of it, or its
   subject is gone — each named in the report with its reason.
3. A case that fails under the framework but passed in the corpus is a finding: report it, never bend
   the expectation; never edit `kernel/`, `lib/`, `bin/` or `examples/` (except package 6's additions).
4. Delete each migrated case's `corpus/` directory in the same commit.
5. Before committing: `dune test` green (unit tests, the remaining corpus, every test file); mutate ≥3
   expected values in a scratch copy of your file and see each go red; `git status` shows only your files.
6. Commit `test: T-097 <layer> into test/protos`, then write the report to `.temp/t097/report-<n>.md`:
   a case → test table, merged/dropped with reasons, findings, suite numbers. Return ≤10 lines.

## Strategy

- **Testing:** core — the migrated files are the tests · **e2e:** no
- **Test scope:** every listed case's point, every `examples/` program's output
- **Delegation:** delegated (packages 1–6), inline (package 7, docs)

## Implement packages

1. **kernel** → `test/protos/kernel.prs`; `catch-unwind`, `depth-limit`, `error-depth-caught` (their
   `args` pass `--max-depth`) → `test/protos/kernel-depth.prs` (one dune rule with the flag, or one per
   depth if they differ and cannot share one) — one file at `--max-depth 50`: at 12 loading `test.prs` overflows · cases: alt-element bindin-host-led catch-throw-core
   catch-throw-miss catch-unwind core-op-nests countdown-core depth-limit error-caught error-depth-caught
   f-opcode-gone grammar-capture list-expr-element live-body-core notword-alt-slot notword-quote
   numeric-coercion pattern-layer-error pattern-one-value quote-literal quote-reserved quote-whitespace
   recursion rep-adjacent-atom rep-trailing rule-headless-error rule-unrule-syntax-gone rule-unrule-twice
   rule-unrule scope-core sequence-core-by-hand sequence-nests-in-itself string-as-chars
   token-groups-unrule word-not-a-target word-operand
   - [x] each case mapped or merged/dropped with reason; its directory gone; `dune test` green
2. **notations** → `test/protos/notations.prs` · cases: ebnf-nested ebnf regex-anchors-till
   regex-notation regex-proscript number-literals number-text-error
   - [x] as package 1
3. **ProScript expressions** → `test/protos/proscript-expr.prs` · cases: arith-precedence assign-chain
   bindin-slot bit-shift canonicalize char-compare comma-list comment-at-eof comment-last-line
   comment-lexical compare-matrix compound-assign convert-surface core-op-in-expression delete-surface
   eq-sequences expr-bool-nesting list-literal list-set list-trailing-comma neg-prefix operand-is-one-atom
   paren parse-op place-writers plus-concatenates plus-mixed-error plus-seq-value quote-comment-rules
   quote-flat-comment quote-proscript sequence-access sequence-core string-lexical string-unterminated
   token-groups-surface typeof word-expression
   - [x] as package 1
4. **ProScript control flow** → `test/protos/proscript-control.prs` · cases: block-define-local
   block-error-activation block-error-lazy block-local body-passthrough-newlines cond-clobber cond-inline
   expr-block for-loop-variable-local for-rule-for for-scalar-error if-writes-outer inline-loop
   local-reads-outer loop-break macro-result exec-macro multiline-units nested-for nested-loop-slots
   nested-while plus-in-for return-dead-tag seq-iteration string-iteration short-circuit stmt-sequence
   stmt-sequence-trailing try-catch until-step until-step-zero while-loop valueless-trailing-unit
   writer-hygiene increment
   - [x] as package 1
5. **ProScript functions and modules** → `test/protos/proscript-fn.prs` · cases: fn-factorial
   fn-fibonacci fn-getter fn-glued-pattern fn-local-helper-gone fn-local-helper-scoped-gone
   fn-local-helper-scoped fn-local-helper fn-local-recursive fn-local fn-mixfix fn-mutual-blocks
   fn-no-terminal fn-recursive-outer-helper fn-return fn-two-calls fn-unload-keeps-functions
   recursive-local import-error import-grammar import-proscript import-relative file-missing
   file-roundtrip file-surface proscript-unload proscript-unload-syntax-gone rule-group-setter
   rule-inline-macro rule-result-is-key word-selfload struct-fields follow-gate-slot live-block-rule
   pattern-string-terminal
   - [x] as package 1
6. **examples** → `test/protos/examples.prs`: every program in `examples/` (`proscript.prs` aside) run
   once, its printed output pinned with `_output` and `<<<…>>>`; the last case `brainfck` migrates here.
   Corpus programs from packages 1–5 that read as a demonstration are proposed in the report (name, why),
   not moved — the orchestrator decides
   - [x] every example's output pinned; `brainfck` gone from `corpus/`; `dune test` green
7. **Retire the corpus** (inline) — remove `corpus/`, the corpus rule in `dune`, `--corpus`/`--bless` and
   `run_case`/`run_corpus` from `bin/main.ml`, the `.gitignore` corpus line, and what of `lib/oracle.ml`
   only those used (the unit tests keep theirs)
   - [x] `dune test` runs the unit tests and the Protos tests only, green

## Acceptance criteria

- [x] every case of the 152 is a test, merged into one, or dropped with a reason in a report
- [x] `corpus/` and the OCaml corpus runner are gone; `dune test` green
- [x] each `examples/` program's output is pinned
