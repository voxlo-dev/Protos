# ProScript rewrite — old against new source

Measured 2026-11-28 on LEOSLAPTOP (Ryzen 5 5500U, Windows 11), one session, one binary (`f0b9326a`,
with the `T-102` parser fix). **Old** = `examples/proscript.prs` at `30c68ce1` (the sprint's start),
**new** = the rewrite on core ops (`T-071`, `T-049`). Both run against today's `kernel/`. Script:
`bench/bench.py`'s cases, generated per side, 3 runs each interleaved old/new, median, every output
checked against the Python reference. Activations come from a throwaway counting build (one counter
in `Eval.activate`), not committed.

## Benchmark

| case | n | old | new | factor | activations old | new |
| --- | --- | --- | --- | --- | --- | --- |
| load | 0 | 0.359 s | 0.206 s | 1.7x | 23,855 | 6,086 |
| bubblesort | 50 | 0.343 s | 0.206 s | 1.7x | 105,158 | 25,312 |
| bubblesort | 100 | 0.449 s | 0.255 s | 1.8x | 335,335 | 79,489 |
| bubblesort | 200 | 0.898 s | 0.406 s | 2.2x | 1,242,489 | 289,643 |
| quicksort | 100 | 0.530 s | 0.239 s | 2.2x | 415,619 | 26,026 |
| quicksort | 300 | 1.013 s | 0.379 s | 2.7x | 1,187,385 | 80,252 |
| quicksort | 600 | 1.928 s | 0.620 s | 3.1x | 2,408,359 | 163,716 |
| matrix_mul | 30 | 0.353 s | 0.219 s | 1.6x | 74,139 | 16,458 |
| matrix_mul | 100 | 0.781 s | 0.597 s | 1.3x | 534,976 | 106,785 |
| parse | 1000 | 0.466 s | 0.388 s | 1.2x | 28,856 | 11,087 |
| parse | 3000 | 0.934 s | 0.860 s | 1.1x | 38,856 | 21,087 |

- Bubblesort: **60.7 → 14.1 activations per inner iteration** (4.3× fewer; difference of n=200 and
  n=100 over their inner iterations). `T-071` estimated 15–20.
- Load: 0.36 s → 0.21 s, 23,855 → 6,086 activations. The notations and literal rules are read last:
  every active lexical rule costs about 16 µs per token, and core notation has many tokens.
- Totals still carry the ≈0.1 s process start and the ≈0.1 s load; `matrix_mul` and `parse` are
  bound by list building and parsing, which the rewrite does not touch.

## Price list

Activations per execution, net of a `_while` loop around it, 500 repetitions (the Factor 1 table of
`artefacts/minimal-kernel/perf-diagnosis.md`, re-measured; its own figures are an older kernel).

| construct | old | new |
| --- | --- | --- |
| `_add a b` | 0 | 0 |
| `a + b` | 1 | 1 |
| `a - b` | 1 | 1 |
| `a * b` | 1 | 1 |
| `a < b` | 7 | 1 |
| `a > b` | 7 | 1 |
| `a >= b` | 11 | 1 |
| `a == b` | 7 | 1 |
| `not t` | 4 | 1 |
| `t and t` | 16 | 3 |
| `f or t` | 20 | 3 |
| `c = a` | 1 | 1 |
| `arr[2]` | 1 | 1 |
| `arr[2] = a` | 2 | 2 |
| `lengthof arr` | 1 | 1 |
| `++c` | 3 | 1 |
| `c++` | 7 | 1 |
| `c += a` | 3 | 3 |
| `if t then { a }` | 3 | 3 |
| `if t then { a } else { b }` | 4 | 4 |
| `while f do { a }`, zero iterations | 14 | 5 |
| `for x in arr do { a }`, 4 elements | 114 | 12 |
| `0 until 4` | 116 | 5 |
| `for i in 4 do { a }` | — | 13 |
| `switch b case 1 then { a } case 4 then { b }` | — | 16 |

- `define partition L to R = { L }`: 1,669 → 20 activations (one `_parse` cuts the pattern).
- `+` keeps one activation (ADR 0189: no native members); every comparison and `not` is one.
- `and`/`or` cost 3: the rule, the deferred operand, and the operand's own rule.
