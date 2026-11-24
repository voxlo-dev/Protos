# T-071 — An optimised ProScript written in core Protos

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `int + int` costs one activation, `a == b` 6, `a < b` 6 and the other operators one each; write ProScript a second time, directly on core ops with `_if` and `_sign`, as the implementation programs load, and keep today's `proscript.prs` as the demo of the language growing itself
- **Category:** refactor
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-076`, `T-049` (written once the surface is complete, ADR 0162)

## Why

The interpreter is not usable at its present speed, and most of the cost is in `proscript.prs`:
the same bubblesort needs 431 activations per inner iteration.

- `+` joins sequences too, so `PLUS_M` tests `typeof A >= T_SEQ` and branches through `if`,
  which `T-076` put on `_if`. `EQUAL_M` pays the same several times.
- `not`, the comparisons and `if` already stand on `_if`/`_sign` (`T-076`). `not` and the six
  comparisons go through the internal helper rules `_is0`/`_less0`, one activation each; writing
  the `_sign` formulas inline instead measured 1–7 % faster, and `!=`/`>=`/`<=` negate through
  `not` where `_xor … 1` measured another 1–7 % faster (bench.py, 2026-11-17); both kept for
  readability in the demo source.
- Every rule body is a `{ }` block, which opens a scope per activation, and reaches `_local` and
  `_exec` through the `local` and `run` rules.
- `START until LIMIT` builds its list with `RANGE += START++`, one `PLUS_M` per element.
- `define` splits its pattern text character by character: 7,543 activations for three words.
- Loading costs 0.23 s (36,550 activations), since ProScript loads `ebnf.prs`, `regex.prs` and
  `numbers.prs` and writes its own rules in their notation.

`proscript.prs` is written to show the language growing its own surface, layer by layer. That
goal and speed pull apart, so they get one source each.

## What

- A second ProScript source, hand-written on core ops: each rule on `_if`/`_sign` with the
  `_is0`/`_less0` formulas inline rather than as helper rules and `_xor … 1` for negating a
  known `0`/`1`, raw `_macro`
  bodies where no scope is needed, `_local`/`_exec` directly, `until` and `define` without
  `PLUS_M`. Same surface, same behaviour.
- `+` gets its int and float dispatch-group members back, so `int + int` costs no activation
  again (`T-090` had that; `T-091` dropped it, since no `__X__` name leaves the prelude).
- The corpus runs green against it. `proscript.prs` stays loadable and keeps its own smoke test,
  maintained as a demo.
- Estimated from the price list, to be measured: 15–20 activations per bubblesort inner iteration
  (about 30x fewer), and a load near the August figure of 0.03 s.
- The price list of `perf-diagnosis.md` re-measured for it.

Open: whether the optimised source still loads the EBNF and regex notations for user programs, or
offers them as imports; which of the two `docs/proscript.md` explains.

## Links

`artefacts/minimal-kernel/perf-diagnosis.md` (Factor 1), `T-068`, `T-076`, ADR 0155, ADR 0058.
