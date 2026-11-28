# Performance and size — after `coreutils`, against the state before `minimal-kernel`

Measured 2026-11-27 on LEOSLAPTOP (Ryzen 5 5500U, Windows 11), OCaml 5.5.0 mingw64 without
flambda. **Before** = `a7f3930` (`main` just before the `minimal-kernel` merge), **now** =
`5b1a4130` (`main` after the `coreutils` merge): 153 commits, ADR 0153–0183, five sprints apart.
Both sides were built and run in one session; earlier figures elsewhere are not comparable
(`artefacts/minimal-kernel/perf-baseline.md` says why).

## Benchmark

`bench/bench.py`, 3 runs per case, seed 42, every output checked against the Python reference,
median. The baseline ran the T-067 version of the script (`0a9da5d0`), which differs from today's
only in the line that loads `proscript.prs`. Both sides run today's `proscript.prs` shape, not
the optimised one (`T-071`).

| case | n | before | now | factor |
| --- | --- | --- | --- | --- |
| load | 0 | 0.238 s | 0.303 s | 0.79× |
| bubblesort | 50 | 0.661 s | 0.322 s | 2.1× |
| bubblesort | 100 | 1.898 s | 0.460 s | 4.1× |
| bubblesort | 200 | 6.802 s | 0.910 s | 7.5× |
| quicksort | 100 | 1.832 s | 0.539 s | 3.4× |
| quicksort | 300 | 6.137 s | 1.037 s | 5.9× |
| quicksort | 600 | 14.495 s | 1.910 s | 7.6× |
| matrix_mul | 30 | 0.507 s | 0.345 s | 1.5× |
| matrix_mul | 100 | 2.984 s | 0.838 s | 3.6× |
| parse | 1000 | 0.504 s | 0.519 s | 0.97× |
| parse | 3000 | 1.095 s | 0.960 s | 1.1× |

- Compute-bound cases are 3.6–7.6× faster; the factor grows with n as the fixed load share
  shrinks. Net of load, bubblesort n=200 went from 6.56 s to 0.61 s (10.8×).
- Load is 27 % slower: the prelude, coreutils and the notation modules now load as Protos code.
- Parsing is unchanged within noise. The run-to-run band reached 25 % on short cases today, so
  differences under ~10 % are not findings.

## Lines of code

Non-blank lines outside comments (`(* *)` in OCaml; `//`, `/* */` and `;`-led lines in `.prs`;
trailing `.prs` comments count as code).

| area | before | now | delta |
| --- | --- | --- | --- |
| interpreter (OCaml `lib/` + `bin/`) | 2 884 | 3 089 | +205 |
| ProScript + notations (`proscript`, `ebnf`, `regex`, `numbers`) | 1 016 | 765 | −251 |
| prelude, coreutils, REPL, test framework (`kernel/`) | — | 642 | +642 |
| example programs | 132 | 203 | +71 |
| unit tests (OCaml) | 4 863 | 6 584 | +1 721 |
| acceptance tests (`corpus/*/in.src` → `test/protos/`) | 1 884 | 3 116 | +1 232 |

Per module, before → now: `eval.ml` 801 → 661, `parse.ml` 700 → 626, `oracle.ml` 157 → 62,
`main.ml` 187 → 56, `native.ml` new at 574, `defaults.ml` new at 37. `proscript.prs` 360 → 390;
`ebnf.prs` + `regex.prs` + `numbers.prs` 656 → 375; `coreutils.prs` 400, `prelude.prs` 115.

## Tests

| | before | now |
| --- | --- | --- |
| unit tests (Alcotest) | 476 | 611 |
| acceptance | 141 golden-file corpus cases | 147 self-checking Protos tests in 10 files |

All green on both sides. The unit suite is its own test executable; `main.exe` links only `bin/`
and `lib/`.

## The binary

| variant | size |
| --- | --- |
| dev (`dune build`, `-g`) | 5.04 MB |
| release profile | 5.05 MB |
| `-unsafe -inline 200` | 5.28 MB |
| the same, `strip -s` | 2.14 MB |
| OCaml hello world, stripped (reference) | 0.73 MB |

More than half of the 5 MB is debug information (dune passes `-g` in every profile). Stripped,
~0.7 MB is the OCaml runtime and stdlib, ~1.4 MB Protos (1.15 MB text, 0.9 MB data).

Startup: `--bare` on an empty file 26 ms (Windows process start plus the OCaml runtime), with
the prelude 36 ms. The 0.29 s of `load` is interpreting ProScript and the notation modules.

## Compiler flags and GC

Median of 5 runs, variants run one after another:

| variant | bubblesort 200 | quicksort 600 | matrix_mul 100 |
| --- | --- | --- | --- |
| dev | 0.856 s | 1.908 s | 0.837 s |
| `-unsafe -inline 200` | 0.770 s | 1.702 s | 0.765 s |
| `-O3 -inline 200` | 0.769 s | 1.693 s | 0.764 s |
| stripped | 0.756 s | 1.650 s | 0.734 s |
| release | 0.802 s | 1.738 s | 0.803 s |

All of it is noise: dev and release pass ocamlopt the same flags yet differ by 6–9 %, and
stripping cannot speed up code. Without flambda `-O3` is ignored. `OCAMLRUNPARAM` (`s=1M`, `4M`,
`8M`, `o=200`) stayed within ±10 % with no direction. The cost is interpretive work, not machine
code: speed comes from fewer activations (`T-071`, `T-077`), not from the compiler.

Untried levers: a flambda switch (`ocaml-option-flambda`; typically 0–20 % on interpreters),
`-ccopt -Wl,--gc-sections` for size. OCaml has no PGO.

## A Rust rewrite — estimate, not measured

- **Size** ~0.3–1 MB stripped (no runtime; `lto`, `panic = "abort"`, `strip`), from an
  estimated 5–8 k lines.
- **Startup** ~8–15 ms, mostly the Windows process start.
- **Speed** ~1.5–3× with a careful design (interned symbols, enum values, arenas for frames and
  activations); about equal or slower with `Rc<RefCell<…>>` and clones, since OCaml's minor GC
  makes Protos' many short-lived values cheap. The persistent grammar map (konzept §3.1) needs a
  crate such as `im`, slower than OCaml's stdlib `Map`.
- The 147 Protos tests and every `.prs` file would carry over unchanged; the 611 unit tests would
  not. A factor 2–3 is small against `T-071`'s estimated ~30× fewer activations per bubblesort
  iteration, so a rewrite pays only once activations are optimised.
