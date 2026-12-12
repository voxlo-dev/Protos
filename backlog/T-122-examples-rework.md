# T-122 — Rework the example programs for the new ProScript

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** This sprint gave ProScript lambdas, `continue`, lexical `rule` forms and rulesets, but most programs in `examples/` predate them; rework the examples together so each shows one idea in today's idiom and the new features have a home
- **Category:** chore
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-050`, `T-110`, `T-111`, `T-112`

## Why

The examples are what a newcomer copies. Since `0.1.0` the language moved under them: loops yield
1/0 and know `continue`, functions are values (`(A, B) => { … }`, `F(…)`), `rule token|split|skip`
replaces the core lexing ops, rulesets can be written without activation, `_cat`/`_print` sit on new
natives. Some examples now show a workaround the language no longer needs, and the new features are
spread over one or two files.

## What

- Review every program in `examples/` (not `proscript.prs` and `proscript-demo.prs`, which are the
  language and the tutorial's source): does it show one clear idea, in today's idiom, with clean
  comments that cite no ticket or ADR.
- Rewrite, merge, split or drop examples where that serves a reader; where a new feature has no
  good example yet, add one.
- Done together with the user, step by step in the diff (cowork-workflow).
- `test/protos/examples.prs` pins every example's output; the product docs that point at an example
  stay right.
