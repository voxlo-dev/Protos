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

---

# Re-measurement after `core-expressions` (2026-08-21)

Same machine, same script, same seed. Re-run at the close of the sprint that removed the implicit
write-back and replaced the prelude (ADR 0072/0073/0078).

**The script needed repair first:** its generator emitted `[ 1234 5678 … ]`, space-separated,
which the list rule has never accepted — it wants `,` between elements and a space before `]`.
The committed version was therefore broken, and the 2026-08-18 numbers below it were produced by
a version that is not in the history. Treat the cross-date comparison as indicative only.

## Numbers

| n | `main` (pre-sprint) | `0f72f38` (pre `not`-via-`if`) | HEAD | 2026-08-18 note |
| --- | --- | --- | --- | --- |
| 100 | 0.36 s | 0.35 s | 0.21 s | 0.16 s |
| 1000 | 11.17 s | 11.12 s | 11.34 s | 8.67 s |

Baseline (load the prelude, then `print 1`), HEAD: 0.104 / 0.112 / 0.106 s over three runs.

## Reading

- **The sprint is performance-neutral.** 11.17 → 11.34 s at n=1000 is inside the run-to-run band;
  three different builds land within 2% of each other. Removing the write-back neither cost nor
  bought measurable time — expected, since it removes a hashtable write per calculator but adds
  an explicit `_store` wherever the result was actually wanted.
- **Load got ~0.15 s cheaper**, visible in the n=100 column where load still dominates: the
  prelude shrank from 275 to 181 lines and installs fewer rules and macros. At n=1000 the
  quadratic sort swamps it and the columns converge.
- **`not` routing through `if`** (and so through `IF_ELSE_M`'s two `_whilenot0` activations
  instead of `NOT_M`'s one) costs nothing measurable: 11.12 s before, 11.34 s after. The
  hypothesis that it would show up in the inner loop was tested and rejected.
- The 2026-08-18 figures are ~30% faster across the board, including the parts this sprint did
  not touch. That points at the measurement environment, not the code; with the script's
  generator provably different back then, the two dates are not strictly comparable.

Verified: the n=10 run returns the array sorted ascending
(`[ 949 1713 2463 3961 5984 6187 7493 9380 9550 9649 ]`).
