# Benchmark at close — kernel-prep

Measured 2026-11-18 on LEOSLAPTOP, one session, 5 runs each, every output checked. Builds:
pre-sprint `d484a31` (= `usable-speed` close), close `96efe13`.

## `python bench/bench.py`, median

| case | n | pre-sprint | close | change |
| --- | --- | --- | --- | --- |
| load | 0 | 0.211 s | 0.214 s | ±0 % |
| bubblesort | 50 | 0.296 s | 0.278 s | −6 % |
| bubblesort | 100 | 0.518 s | 0.475 s | −8 % |
| bubblesort | 200 | 1.426 s | 1.157 s | −19 % |
| quicksort | 100 | 0.501 s | 0.435 s | −13 % |
| quicksort | 300 | 1.095 s | 0.909 s | −17 % |
| quicksort | 600 | 2.051 s | 1.627 s | −21 % |
| matrix_mul | 30 | 0.285 s | 0.281 s | −1 % |
| matrix_mul | 100 | 0.997 s | 0.851 s | −15 % |
| parse | 1000 | 0.416 s | 0.413 s | −1 % |
| parse | 3000 | 0.904 s | 0.930 s | +3 % |

The gain grows with run length, i.e. with macro activations: it is `T-073`'s uncopied body array.
Load and parse are unchanged, as expected from refactorings that leave the parser's work alone.

Bands 3–13 %, except pre `load` 76 %, pre `bubblesort 50` 31 %, pre `quicksort 300` 34 %,
close `bubblesort 50` 27 %, close `bubblesort 100` 54 % and close `matrix_mul 30` 23 % (single
outliers; the minimum agrees with the median).
