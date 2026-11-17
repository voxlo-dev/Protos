# Performance baseline — before the kernel moves (T-067)

Measured 2026-11-12 on LEOSLAPTOP (Ryzen 5 5500U, Windows 11) with `python bench/bench.py`
(5 runs per case, seed 42; how to run it: `docs/dev.md` → Benchmark). Commit `323995c`
(`minimal-kernel`), whose `lib/`, `bin/` and `examples/` are identical to `main` at `a7f3930`.
This baseline is what `T-036` compares against. The comparison must re-run both sides in one
session, not quote these figures.

| case | n | median | min | max | band |
| --- | --- | --- | --- | --- | --- |
| load | 0 | 0.234 s | 0.231 s | 0.237 s | 2.6% |
| bubblesort | 50 | 0.644 s | 0.640 s | 0.654 s | 2.1% |
| bubblesort | 100 | 1.828 s | 1.822 s | 1.843 s | 1.1% |
| bubblesort | 200 | 6.635 s | 6.548 s | 6.691 s | 2.2% |
| quicksort | 100 | 1.811 s | 1.793 s | 1.879 s | 4.8% |
| quicksort | 300 | 6.185 s | 6.154 s | 6.476 s | 5.2% |
| quicksort | 600 | 14.708 s | 14.515 s | 14.795 s | 1.9% |
| matrix_mul | 30 | 0.485 s | 0.481 s | 0.489 s | 1.7% |
| matrix_mul | 100 | 2.958 s | 2.933 s | 2.981 s | 1.6% |
| parse | 1000 | 0.473 s | 0.459 s | 0.483 s | 5.1% |
| parse | 3000 | 1.069 s | 1.052 s | 1.128 s | 7.1% |

## Reading

- **Run-to-run band: 1–7 %**, under 3 % for the arithmetic-bound cases. The short `parse` and
  `quicksort` runs are noisier. A later difference below ~5 % is not a finding.
- **Cost per unit:** one bubblesort inner iteration costs ~330 µs, scaling quadratically and flat
  across n. One `parse` line costs ~280 µs net of load. These are the same order of magnitude, which
  fits a loop body being re-run as rewriting work on every iteration.
- **quicksort grows faster than n log n** (100 → 600 is 8x the time for ~8x the comparisons, but
  1000 took 30 s and 3000 took 276 s in a one-off run). Every recursive call re-runs the nested
  `define partition` / `define swap`, so each call installs rules anew.
- **Much slower than the August measurements** (`artefacts/perf-bubblesort.md`: n=1000 in
  ~11 s; here a one-off run took 161 s). An A/B at n=100 splits the gap. The old program
  shape (top-level `for`/`while`, no function) takes 1.20 s against 0.21–0.36 s then, so the
  interpreter itself is ~4x slower. The `define`/`local` function form adds another ~60 % (1.95 s).
  Not diagnosed here. The sprints since August (block segmentation, grammar values, `numbers.prs`)
  are the candidates.
