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

## Linux reference run, and what it says about the machine

Measured 2026-12-02 on Linux Mint 22 (kernel 7.0), Ryzen 7 7800X3D, OCaml 5.5.0, `main` at
`8dc5cf94` (release 0.1.0). `bench/bench.py`, 5 runs per case, seed 42, outputs checked against
the Python reference. The Windows column is the **new** column of
`artefacts/docs-rewrite/perf-proscript.md` (LEOSLAPTOP, Ryzen 5 5500U, Windows 11, `f0b9326a`,
3 runs): the first run with the efficient `proscript.prs`, so the same workload as today.

| case | n | Windows | Linux | min | max | band | factor |
| --- | --- | --- | --- | --- | --- | --- | --- |
| load | 0 | 0.206 s | 0.105 s | 0.090 s | 0.106 s | 14.5% | 2.0× |
| bubblesort | 50 | 0.206 s | 0.093 s | 0.090 s | 0.094 s | 4.4% | 2.2× |
| bubblesort | 100 | 0.255 s | 0.112 s | 0.112 s | 0.113 s | 1.3% | 2.3× |
| bubblesort | 200 | 0.406 s | 0.184 s | 0.184 s | 0.189 s | 2.6% | 2.2× |
| quicksort | 100 | 0.239 s | 0.110 s | 0.109 s | 0.113 s | 3.3% | 2.2× |
| quicksort | 300 | 0.379 s | 0.185 s | 0.184 s | 0.187 s | 1.6% | 2.0× |
| quicksort | 600 | 0.620 s | 0.305 s | 0.301 s | 0.317 s | 5.2% | 2.0× |
| matrix_mul | 30 | 0.219 s | 0.100 s | 0.098 s | 0.103 s | 4.9% | 2.2× |
| matrix_mul | 100 | 0.597 s | 0.259 s | 0.257 s | 0.265 s | 3.0% | 2.3× |
| parse | 1000 | 0.388 s | 0.162 s | 0.160 s | 0.164 s | 2.8% | 2.4× |
| parse | 3000 | 0.860 s | 0.336 s | 0.333 s | 0.341 s | 2.2% | 2.6× |

**The machine factor is 2.0–2.6×, flat across cases.** It is not 3–5×: that figure appears only
when today's Linux numbers are set against the *earlier* table of this file (`5b1a4130`, before
the `proscript.prs` rewrite), which mixes the machine with the 2–3× the rewrite brought.

Plausible for the hardware, as an estimate rather than a measurement:

- **Core:** Zen 4 against Zen 2 is roughly +30–40 % IPC; the 7800X3D boosts to ~5 GHz, the
  5500U to ~4 GHz and rarely holds it in a laptop's power limit. Together about 1.7–2.2×.
- **Cache:** 96 MB L3 (3D V-Cache) against 8 MB. The interpreter chases pointers through
  dictionary, frames and GC heap, which is cache-bound work; this is likely the rest of the gap,
  and why the compute cases land slightly above the clock-and-IPC estimate.
- **OS:** a process start and the file reads of the prelude are cheaper on Linux; `load`, mostly
  start-up and prelude, shows the same 2.0× rather than a larger one, so this is minor.
- **Noise:** the Windows figures are 3-run medians from another session and commit; the
  `parse` rows (2.4–2.6×) sit slightly high, the only ones outside the band of the others. A
  clean answer needs both machines on one commit, which this does not have.
