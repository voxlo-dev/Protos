# T-071 — An optimised ProScript written in core Protos

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Rewrite `proscript.prs` as the efficient implementation programs load, hand-written on core ops with `_if` and `_sign`, same surface and behaviour; the tutorial's simpler `proscript-demo.prs` is written fresh in `T-107` (ADR 0179, 0185)
- **Category:** refactor
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-076`, `T-053`

## Why

The interpreter is not usable at its present speed, and most of the cost is in `proscript.prs`:
the same bubblesort needs 431 activations per inner iteration.

- `+` joins sequences too, so `PLUS_M` tests `typeof A >= T_SEQ` and branches through `if`,
  which `T-076` put on `_if`. `EQUAL_M` pays the same several times.
- `not` and the six comparisons go through the internal helper rules `_is0`/`_less0`, one
  activation each; writing the `_sign` formulas inline measured 1–7 % faster, and `!=`/`>=`/`<=`
  negating through `_xor … 1` instead of `not` another 1–7 % (bench.py, 2026-11-17).
- Every rule body is a `{ }` block, which opens a scope per activation, and reaches `_local` and
  `_exec` through the `local` and `run` rules.
- `START until LIMIT` builds its list with `RANGE += START++`, one `PLUS_M` per element.
- `define` splits its pattern text character by character: 7,543 activations for three words.
- Loading costs 0.23 s (36,550 activations), since ProScript loads `ebnf.prs`, `regex.prs` and
  `numbers.prs` and writes its own rules in their notation.

`proscript.prs` is written to show the language growing its own surface, layer by layer. That
goal and speed pull apart, so they get one source each.

## What

- A new `examples/proscript.prs`, hand-written on core ops: each rule on `_if`/`_sign` with the
  `_is0`/`_less0` formulas inline and `_xor … 1` for negating a known `0`/`1`, raw `_macro`
  bodies where no scope is needed, `_local`/`_exec` directly, `until` and `define` without
  `PLUS_M`, standing on the coreutils rulesets and modules (`T-053`). Same surface, same
  behaviour; `T-049` then completes it.
- `+` gets its int and float dispatch-group members back, so `int + int` costs no activation
  again (`T-090` had that; `T-091` dropped it, since no `__X__` name leaves the prelude).
- The corpus and the examples run green against the new `proscript.prs`.
- Estimated from the price list, to be measured: 15–20 activations per bubblesort inner iteration
  (about 30x fewer), and a load near the August figure of 0.03 s; the price list of
  `perf-diagnosis.md` re-measured for it.
- `T-101` and `T-102`, the two ProScript parse bugs, are fixed in the new source.
- The surface it keeps or changes is recorded in its spec; `T-105` writes the ProScript rulebook
  from it. The demo is not this ticket's: `T-107` writes it fresh (ADR 0185).

Open: whether the new source still loads the EBNF and regex notations for user programs, or
offers them as imports.

## Links

`artefacts/minimal-kernel/perf-diagnosis.md` (Factor 1), `T-068`, `T-076`, `T-049`, ADR 0155,
0058, 0162, 0179, 0185; `T-101`, `T-102`, `T-107`.
