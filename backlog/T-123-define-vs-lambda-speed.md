# T-123 — Lambdas run faster than `define`: find out why, speed up `define`, settle the bench

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** The examples rewritten on lambdas sort faster than their frozen `define` copies (quicksort n=600: 0.147 s against 0.343 s); find where `define` loses the time, whether it can be cut by building on what makes lambdas fast, and decide which forms the benchmark runs
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

When the example programs moved to lambdas, a side-by-side run in one session (5 runs, seed 42,
outputs checked) showed:

| case | n | `define` | lambda |
| --- | --- | --- | --- |
| bubblesort | 200 | 0.195 s | 0.173 s |
| quicksort | 600 | 0.343 s | 0.147 s |
| matrix_mul | 100 | 0.268 s | 0.265 s |

The gap grows with recursion and nesting: quicksort's old body defines `swap` and `partition`
inside a function that calls itself, so a likely cause is that every call installs its inner
`define` rules anew. Not verified. `define` is the form that gives a call its own shape
(`run clamp X from LO to HI`), so programs keep using it, and a slow `define` makes it the
costly choice.

The benchmark (`bench/bench.py`) runs frozen `define` copies of the examples, so its numbers stay
comparable with `0.1.0`, but it no longer measures what the examples look like.

## What

- Find where a `define` call spends its time compared with a lambda call: rule install per
  call, pattern matching on `run …`, scope setup or something else. Measure it, don't guess.
- Decide whether `define` can be made faster on top of what lambdas do, for example a `define`
  that compiles to a lambda behind its call shape, or inner `define`s installed once. If so,
  capture the build as a ticket of its own.
- Decide what the benchmark runs: the frozen `define` copies, the lambda bodies of today's
  examples, or both as separate cases. Record the trade-off between comparing with history and
  measuring current idiom.
- Related: `T-113` (rule install cost) may share the cause; `T-098` (the benchmark timing the real
  examples) is one answer to the benchmark question.
