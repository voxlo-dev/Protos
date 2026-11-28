# T-104 — Review the programs and clean their comments

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Every `.prs` program (`kernel/`, `examples/`, `test/protos/`) gets clean, general English comments with no ticket or ADR references; the examples are brought up to the efficient ProScript, each showing one idea a newcomer would want to copy
- **Category:** refactor
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-071`, `T-049`

## Why

`examples/` grew in steps: the early algorithms (`bubblesort`, `quicksort`, `matrix_mul`,
`fakultaet`), the DSL takeover (`brainfck`), and the corpus programs `T-097` promoted (`return`,
`mixfix`, `struct`, `ebnf-demo`). They were written against older ProScript surfaces, some still
drop to raw `_`-instructions or work around limits the rewrite removes, and the reference and the
tutorial will point readers at them. Across all `.prs` sources the comments are German or English,
many cite tickets and ADRs — process history a reader of the program cannot use and that goes
stale.

## What

- **Comments, every `.prs` program** — `kernel/` (prelude, coreutils, notation modules, repl,
  test), `examples/`, `test/protos/`: English, one level above the code, saying what a part is for
  and why it exists; no ticket, ADR or sprint references, no history.
- Every example runs green on the efficient `proscript.prs` and uses its current surface
  (`for … of`, `for i in n`, `switch` where they fit), no workaround for a fixed bug left.
- Each file shows one idea, with a one-line header saying which; overlaps merged, a missing
  showcase (e.g. a DSL on coreutils without ProScript) added if the set lacks one.
- The benchmark cases still find the programs they time.

## Links

`T-071`, `T-049`, `T-106`, `T-107`.
