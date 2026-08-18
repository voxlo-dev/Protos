# Perf note — bubblesort (2026-08-18)

Ad-hoc measurement on branch `proscript-fixes`, not tied to a sprint. Machine: Ryzen 5 5500U,
Windows 11. Script: `scripts_perf.sh` (generates the array with a fixed seed, runs
`_build/default/bin/main.exe`, measures wall clock).

Program: `examples/bubblesort.prs` with the literal array replaced by `n` pseudo-random values
(seed 42). The Python reference is the same algorithm written the same way (`for i` / inner
`while j`, index reads, tuple swap) — not `list.sort`.

## Numbers

| n | Protos, total | Protos, minus load | Python | factor |
| --- | --- | --- | --- | --- |
| 10 | 0.07 s | ~0.00 s | 0.0000 s | — |
| 100 | 0.16 s | 0.08 s | 0.0012 s | ~65x |
| 1000 | 8.67 s | 8.59 s | 0.155 s | ~55x |

Baseline (load `examples/proscript.prs`, then `print 1`): **0.078 s**. That is the whole
measurement at n=10, so the sort itself is invisible there. Python timings are measured inside
the process and exclude interpreter startup, so both columns are sort-only.

## Reading

- Scaling is cleanly quadratic on both sides: 100 → 1000 is 100x the comparisons and ~107x the
  time. `lengthof` and `a [ i ]` do not degrade with list length in a way that shows up here.
- ~17 µs per bubble iteration in Protos vs ~0.3 µs in CPython. One iteration is an `if` with two
  indexed reads, up to three assignments, `++ j`, and the `while` condition — in Protos each of
  those is rule rewriting through `_macro` bodies, so a single iteration is a few hundred rewrite
  steps.
- **~50–65x slower than CPython** is the headline. For a rewriting interpreter with no caching,
  no compiled dispatch, and a surface syntax that is itself defined in the language, that is the
  expected order of magnitude — the cost is one rewrite pass per surface construct, not one
  bytecode op.
- Practical ceiling for interactive work is around n = 1000 (~9 s). n = 3000 would be ~80 s.

Verified: the n=10 run returns the array sorted ascending.
