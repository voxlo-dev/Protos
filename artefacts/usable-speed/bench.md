# Benchmark at close — usable-speed

Measured 2026-11-17 on LEOSLAPTOP, one session, 5 runs each, every output checked. Builds:
August `efc1938` (on its own `proscript.prs`), pre-sprint `c4d1df4`, close `8134db5`.

## ADR 0160's program: bubblesort n=200, August shape

The loop of `artefacts/perf-bubblesort.md`, same data on all three builds (generator:
`artefacts/minimal-kernel/perf-spike/gen_ab.py`).

| | August | pre-sprint | close | close vs pre | close vs August |
| --- | --- | --- | --- | --- | --- |
| load ProScript, `print 1` | 0.022 s | 0.253 s | 0.225 s | −11 % | 10x slower |
| total | 0.484 s | 3.632 s | 0.894 s | 4.1x faster | 1.85x slower |
| net of load | 0.462 s | 3.379 s | 0.669 s | 5.1x faster | 1.45x slower |

The August figure (≈0.47 s, ADR 0160) is missed by 1.9x; a quarter of the remaining time is the
load, which ADR 0162 leaves to the kernel build.

## `python bench/bench.py`, median

The August build cannot run the bench-form programs.

| case | n | pre-sprint | close | factor |
| --- | --- | --- | --- | --- |
| load | 0 | 0.231 s | 0.207 s | −10 % |
| bubblesort | 50 | 0.646 s | 0.289 s | 2.2x |
| bubblesort | 100 | 1.852 s | 0.511 s | 3.6x |
| bubblesort | 200 | 6.660 s | 1.405 s | 4.7x |
| quicksort | 100 | 1.803 s | 0.493 s | 3.7x |
| quicksort | 300 | 6.114 s | 1.078 s | 5.7x |
| quicksort | 600 | 14.463 s | 1.992 s | 7.3x |
| matrix_mul | 30 | 0.490 s | 0.279 s | 1.8x |
| matrix_mul | 100 | 2.969 s | 0.969 s | 3.1x |
| parse | 1000 | 0.480 s | 0.387 s | −19 % |
| parse | 3000 | 1.078 s | 0.907 s | −16 % |

Bands 1–7 %, except pre `load` 13.8 %, pre `parse 1000` 29.3 %, close `bubblesort 50` 12.8 % and
close `parse 3000` 25.0 % (single outliers; the minimum agrees with the median).
