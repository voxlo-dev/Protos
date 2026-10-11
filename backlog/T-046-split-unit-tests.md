# T-046 — Split `test_protos.ml`

Template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

- **Summary:** `test/test_protos.ml` is one 3,200-line file holding every unit suite — split it into one file per suite, still one `dune test` executable
- **Category:** refactor
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-047` (do it first, so the split doesn't move tests that are about to leave)

## Why

Every suite (lex, grammar, parse, build, groups, frame, eval, quote, oracle) and its helpers and
mini preludes sit in one file. Finding a test, or seeing which helpers a suite uses, takes a search.
Diffs touch a single file whichever area they test.

## What

- One file per Alcotest suite registered in `Alcotest.run` today, plus a shared helpers module
  for what several suites use. Mini preludes that only one suite uses move into that suite's file.
- It stays one test executable: `dune test` runs everything, and the same suite names appear in
  the output.
- Behaviour-neutral: the same tests and the same count (minus whatever `T-047` moved out), still green.
- The 245-tests figure in `AGENTS.md` and the test layout in `docs/dev.md` describe the new
  structure.

## Links

Sprint `ebnf-patterns`. `T-047`.
