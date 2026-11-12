# T-068 — Find where the interpreter lost 4x since August

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** The same bubblesort program runs ~4x slower than in August, and the function form adds ~60 % on top; find the commits and mechanisms that cost it
- **Category:** bug
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

The `T-067` baseline (`artefacts/minimal-kernel/perf-baseline.md`) measured bubblesort at
n=100 in the August program shape (top-level `for`/`while`, no function) at 1.20 s. The August
notes put it at 0.21–0.36 s on the same machine. The `define`/`local` function form takes 1.95 s.
One bubblesort inner iteration now costs ~330 µs, roughly the cost of parsing a whole line. No
sprint since August set out to trade speed for anything, so the loss is unexplained. quicksort
also grows faster than n log n: 1000 → 3000 elements took 30 s → 276 s.

## What

- The commits (or sprints) that account for the loss, found by benchmarking old builds with
  `bench/bench.py`. Each build gets its own worktree, and all are measured in one session.
- For each, the mechanism, e.g. a loop body re-parsed per iteration or a nested `define`
  re-installing its rules on every call.
- Whether each cost is inherent to a design decision (then it is noted against that ADR) or
  is a fix, which becomes a ticket of its own. Read the result against `T-036` before the kernel
  model is chosen, since that choice moves the same paths.

## Links

`T-067`, `T-036`, `artefacts/perf-bubblesort.md`, `artefacts/minimal-kernel/perf-baseline.md`.
Result: `artefacts/minimal-kernel/perf-diagnosis.md`, found by counting and by an A/B against the
August build, not by a per-commit bisect. Its fixes are `T-069`, `T-070` and `T-071`.
