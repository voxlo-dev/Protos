# Performance and size — from the state before `minimal-kernel` to `compiled-bodies`

**Before** is `main` just before the `minimal-kernel` merge: `a7f3930`, whose `lib/`, `bin/` and
`examples/` are identical to `0a9da5d0` (the commit that added `bench/bench.py`, T-067). It is
measured against three later states:

| state | commit | what it brought |
| --- | --- | --- |
| after `coreutils` | `5b1a4130` | the minimal kernel, prelude and coreutils in Protos (ADR 0153–0183) |
| `0.1.0` | `8dc5cf94` | the efficient `proscript.prs` (`T-071`) |
| after `compiled-bodies` | `822d196a` | cheaper `define`, lexing and reductions (ADR 0202–0207), on `0.2.0`'s lambdas |

Two machines were used: LEOSLAPTOP (Ryzen 5 5500U, Windows 11, OCaml 5.5.0 mingw64) until
`coreutils`, a desktop (Ryzen 7 7800X3D, Linux Mint 22, OCaml 5.5.0) since `0.1.0`; neither build
uses flambda. **Only two comparisons are clean**, both sides built and run in one session on one
machine: before → `coreutils` on Windows (2026-11-27) and before → `compiled-bodies` on Linux
(2026-12-12). Every other cross-column reading mixes sessions or machines.

## Benchmark

`bench/bench.py`, seed 42, every output checked against the Python reference, median. Each side
ran the script of its own tree on the same algorithms: frozen copies of the examples in the
syntax of that tree, so editing an example never moves the numbers.

### Before → `compiled-bodies`, Linux

2026-12-12, two rounds of 5 runs per case, the sides interleaved (before, now, before, now); the
rounds agree within 1–2 % except the baseline's `load` (0.118 / 0.096 s). Net = minus `load`.

| case | n | before | now | factor | net factor |
| --- | --- | --- | --- | --- | --- |
| load | 0 | 0.107 s | 0.072 s | 1.5× | — |
| bubblesort | 50 | 0.260 s | 0.078 s | 3.3× | 25× |
| bubblesort | 100 | 0.757 s | 0.089 s | 8.5× | 38× |
| bubblesort | 200 | 2.716 s | 0.130 s | 21× | 45× |
| quicksort | 100 | 0.775 s | 0.083 s | 9.3× | 61× |
| quicksort | 300 | 2.731 s | 0.107 s | 26× | 75× |
| quicksort | 600 | 6.432 s | 0.143 s | 45× | 89× |
| matrix_mul | 30 | 0.198 s | 0.083 s | 2.4× | 8× |
| matrix_mul | 100 | 1.192 s | 0.187 s | 6.4× | 9.4× |
| parse | 1000 | 0.187 s | 0.126 s | 1.5× | — |
| parse | 3000 | 0.391 s | 0.243 s | 1.6× | — |

- **Computation is 40–90× cheaper** where it is dominated by calls and loops (bubblesort,
  quicksort); `matrix_mul`, mostly list indexing, gained 9×. At small n the 72 ms of `load` is
  now most of the total.
- **Loading and parsing gained least**, 1.5×: the prelude, coreutils and the notation modules load
  as Protos code, and no sprint aimed at the parser.
- Today's bench also runs larger sizes (bubblesort n=400 0.297 s, quicksort n=1200 0.224 s,
  matrix_mul n=200 0.551 s, parse n=10000 0.766 s) and lambda twins of the sort cases, which the
  baseline script does not have.

### The path, bubblesort n=200 and quicksort n=600

| state | machine | bubblesort 200 | quicksort 600 | source |
| --- | --- | --- | --- | --- |
| before | Linux | 2.716 s | 6.432 s | the table above |
| before | Windows | 6.802 s | 14.495 s | clean A/B with `coreutils`, below |
| after `coreutils` | Windows | 0.910 s | 1.910 s | clean A/B with before, below |
| `0.1.0` | Windows | 0.406 s | 0.620 s | `artefacts/docs-rewrite/perf-proscript.md` |
| `0.1.0` | Linux | 0.184 s | 0.305 s | the machine run, below |
| `0.2.0` | Linux | ≈ 0.19 s | ≈ 0.35 s | `lambdas-types` acceptance, `T-123` |
| after `compiled-bodies` | Linux | 0.130 s | 0.143 s | the table above |

Per step, on bubblesort n=200: the minimal kernel and coreutils 7.5×, the efficient ProScript
2.2×, `compiled-bodies` about 1.5× over `0.2.0` (deferred grammar propagation, the lexer
prefilter, frameless single-unit bodies, compiled cached units). Quicksort profits more from
`compiled-bodies` (≈ 2.5×), since its nested `define`s were what deferred propagation and
`_set`'s filing rule (ADR 0204, 0205) made cheap. The product of the steps (≈ 24×) matches the
clean 21× within the cross-session noise.

### Before → `coreutils`, Windows

2026-11-27, 3 runs per case. The baseline ran the T-067 script (`0a9da5d0`), which differs from
that day's only in the line that loads `proscript.prs`; both sides ran the then-current
`proscript.prs`, before the efficient rewrite.

| case | n | before | after `coreutils` | factor |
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

Net of load, bubblesort n=200 went from 6.56 s to 0.61 s (10.8×). Load was 27 % slower: the
prelude, coreutils and the notation modules had become Protos code. The run-to-run band reached
25 % on short cases that day, so differences under ~10 % there are not findings.

## The machine factor

**Windows to Linux is 2.0–2.6×, flat across cases.** Two independent readings agree:

- At **before**, the Windows runs of `perf-baseline.md` (6.635 s) and of the `coreutils` A/B
  (6.802 s) against the Linux A/B (2.716 s) give 2.4–2.5× on bubblesort n=200.
- At **`0.1.0`**, the Windows run of `perf-proscript.md` (`f0b9326a`, 3 runs) against a Linux run on
  2026-12-02 (`8dc5cf94`, 5 runs, outputs checked):

| case | n | Windows | Linux | factor |
| --- | --- | --- | --- | --- |
| load | 0 | 0.206 s | 0.105 s | 2.0× |
| bubblesort | 50 | 0.206 s | 0.093 s | 2.2× |
| bubblesort | 100 | 0.255 s | 0.112 s | 2.3× |
| bubblesort | 200 | 0.406 s | 0.184 s | 2.2× |
| quicksort | 100 | 0.239 s | 0.110 s | 2.2× |
| quicksort | 300 | 0.379 s | 0.185 s | 2.0× |
| quicksort | 600 | 0.620 s | 0.305 s | 2.0× |
| matrix_mul | 30 | 0.219 s | 0.100 s | 2.2× |
| matrix_mul | 100 | 0.597 s | 0.259 s | 2.3× |
| parse | 1000 | 0.388 s | 0.162 s | 2.4× |
| parse | 3000 | 0.860 s | 0.336 s | 2.6× |

A figure of 3–5× appears only when Linux numbers are set against the `coreutils` column, which
mixes the machine with the 2–3× of the ProScript rewrite. Plausible for the hardware, as an
estimate rather than a measurement:

- **Core:** Zen 4 against Zen 2 is roughly +30–40 % IPC; the 7800X3D boosts to ~5 GHz, the
  5500U to ~4 GHz and rarely holds it in a laptop's power limit. Together about 1.7–2.2×.
- **Cache:** 96 MB L3 (3D V-Cache) against 8 MB. The interpreter chases pointers through
  dictionary, frames and GC heap, which is cache-bound work; likely the rest of the gap.
- **OS:** a process start and the prelude's file reads are cheaper on Linux; `load` shows the same
  2.0× as the rest, so this is minor.

## Lines of code

Non-blank lines outside comments (`(* *)` in OCaml, nested; `//`, `/* */` and `;`-led lines in
`.prs`; trailing `.prs` comments count as code), counted by one script over all three trees.

| area | before | after `coreutils` | after `compiled-bodies` |
| --- | --- | --- | --- |
| interpreter (OCaml `lib/` + `bin/`) | 2 885 | 3 090 | 3 429 |
| ProScript + notations (`proscript`, `ebnf`, `regex`, `numbers`) | 1 016 | 765 | 853 |
| prelude, coreutils, REPL, test framework (`kernel/`) | — | 642 | 760 |
| example programs | 132 | 203 | 445 |
| unit tests (OCaml) | 4 380 | 5 970 | 6 263 |
| acceptance tests (`corpus/*/in.src` → `test/protos/`) | 1 881 | 3 114 | 3 876 |

Per module, before → `coreutils` → now: `eval.ml` 801 → 661 → 841, `parse.ml` 700 → 626 → 654,
`native.ml` — → 574 → 612, `frame.ml` 50 → 67 → 99, `lex.ml` 186 → 186 → 221, `oracle.ml`
157 → 62 → 62, `main.ml` 187 → 56 → 56, `defaults.ml` — → 37 → 37. `proscript.prs` 360 → 390 → 397,
`coreutils.prs` — → 400 → 490, `prelude.prs` — → 115 → 124.

- The interpreter is 19 % larger than before, the growth since `coreutils` almost all speed:
  compiled units and frameless bodies in `eval.ml`, deferred propagation in `frame.ml`, the first-char
  prefilter in `lex.ml`. The policy the minimal kernel moved out stays out: `parse.ml`, `oracle.ml`
  and `main.ml` are below their before size.
- The example programs doubled with the lambda rewrites and the mixed-language examples of
  `lambdas-types`.

## Tests

| | before | after `coreutils` | after `compiled-bodies` |
| --- | --- | --- | --- |
| unit tests (Alcotest) | 476 | 611 | 632 |
| acceptance | 141 golden-file corpus cases | 147 Protos tests in 10 files | 192 Protos tests in 11 files |

All green on every side. The unit suite is its own test executable; `main.exe` links only `bin/`
and `lib/`.

## The binary

| variant | Windows, `coreutils` | Linux, `compiled-bodies` |
| --- | --- | --- |
| dev (`dune build`, `-g`) | 5.04 MB | 4.09 MB |
| release profile | 5.05 MB | — |
| `-unsafe -inline 200` | 5.28 MB | — |
| dev, `strip -s` | — | 1.99 MB |
| `-unsafe -inline 200`, `strip -s` | 2.14 MB | — |
| OCaml hello world, stripped (reference) | 0.73 MB | — |

More than half of the dev binary is debug information (dune passes `-g` in every profile).
Stripped, ~0.7 MB is the OCaml runtime and stdlib, the rest Protos.

Startup, empty file: Windows `--bare` 26 ms and 36 ms with the prelude (Windows process start plus
the OCaml runtime); Linux 1.2 ms and 10.7 ms. Of today's 72 ms `load`, ~60 ms is interpreting
ProScript and the notation modules.

## Compiler flags and GC

Windows, at `coreutils`, median of 5 runs, variants run one after another:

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
code: the speed came from fewer activations (`T-071`) and less work per node and per grammar change
(`compiled-bodies`), never from the compiler.

Untried levers: a flambda switch (`ocaml-option-flambda`; typically 0–20 % on interpreters),
`-ccopt -Wl,--gc-sections` for size. OCaml has no PGO.

## A Rust rewrite — estimate, not measured

- **Size** ~0.3–1 MB stripped (no runtime; `lto`, `panic = "abort"`, `strip`), from an
  estimated 5–8 k lines.
- **Startup** a few ms on Linux, ~8–15 ms on Windows, mostly the process start.
- **Speed** ~1.5–3× with a careful design (interned symbols, enum values, arenas for frames and
  activations); about equal or slower with `Rc<RefCell<…>>` and clones, since OCaml's minor GC
  makes Protos' many short-lived values cheap. The persistent grammar map (konzept §3.1) needs a
  crate such as `im`, slower than OCaml's stdlib `Map`.
- The 192 Protos tests and every `.prs` file would carry over unchanged; the 632 unit tests would
  not. With activations cut (`T-071`) and per-node work compiled (`T-126`), a factor 1.5–3 is no
  longer small against what is left in the interpreter: the remaining cost is name resolution
  through namespaces and dict keys (ADR 0207), which a rewrite would have to solve the same way.
