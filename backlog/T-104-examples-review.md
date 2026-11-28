# T-104 — Review and improve the example programs

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Go through every program in `examples/` against the efficient ProScript: each one runs, shows one idea cleanly, and reads as a program a newcomer would want to copy; trim, fix or replace the ones that don't
- **Category:** refactor
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-071`, `T-049`

## Why

`examples/` grew in steps: the early algorithms (`bubblesort`, `quicksort`, `matrix_mul`,
`fakultaet`), the DSL takeover (`brainfck`), and the corpus programs `T-097` promoted (`return`,
`mixfix`, `struct`, `ebnf-demo`). They were written against older ProScript surfaces, some still
drop to raw `_`-instructions or work around limits the rewrite removes, and the reference and the
tutorial will point readers at them.

## What

- Every example runs green on the efficient `proscript.prs` and uses its current surface
  (`for … of`, `for i in n`, `switch` where they fit), no workaround for a fixed bug left.
- Each file shows one idea, with a one-line header saying which; overlaps merged, a missing
  showcase (e.g. a DSL on coreutils without ProScript) added if the set lacks one.
- Comments follow the terse `.prs` convention; English like the rest of the sources it touches.
- The benchmark cases still find the programs they time.

## Links

`T-071`, `T-049`, `T-106`, `T-107`.
