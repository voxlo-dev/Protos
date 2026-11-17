# Performance diagnosis — where the time goes (T-068)

Measured 2026-11-12 on LEOSLAPTOP during the `T-066` review, at commit `1f27fc5`. Every figure
below comes from one session. The August side is the build at `efc1938` (merge of
`core-expressions`, 2026-08-21), run on its own `examples/proscript.prs`. Counts come from a
throwaway instrumented copy of `lib/`; no instrumentation is committed.

## Result

The slowdown since August is the product of two independent factors, and neither is re-parsing.

| | August | now | factor |
| --- | --- | --- | --- |
| bubblesort n=200, August program shape, total | 0.468 s | 3.610 s | 7.7x |
| load ProScript, `print 1` | 0.026 s | 0.231 s | 8.9x |
| per inner iteration, net of load | 22 µs | 170 µs | 7.6x |
| activations per inner iteration | 64 | 231 | **3.6x** |
| time per activation | 0.35 µs | 0.73 µs | **2.1x** |

- **3.6x more activations for the same program** is policy cost in `proscript.prs`.
- **2.1x per activation** is mechanism cost in the interpreter.
- `T-067`'s "4x" compared totals at n=100, where load still hides part of the gap.

The body cache holds. Bubblesort at n=100 parses 262 body units for 2.17 million activations, and
units parsed under a non-empty grammar delta stay at 357 regardless of n.

## Factor 1: what ProScript constructs cost

Activations per execution, net of the measuring loop (500 repetitions each).

| construct | activations | core ops | namespace probes |
| --- | --- | --- | --- |
| `_add a b` | 0 | 1 | 0 |
| `a - b`, `a * b` | 1 | 1 | 4 |
| `a + b` | 88 | 63 | 390 |
| `a < b` | 12 | 8 | 69 |
| `a > b` | 8 | 5 | 35 |
| `a >= b` | 49 | 34 | 223 |
| `a == b` | 379 | 265 | 1881 |
| `not t` | 37 | 26 | 140 |
| `t and t` | 97 | 67 | 393 |
| `f or t` | 133 | 92 | 532 |
| `c = a`, `local q = a`, `arr[2]`, `lengthof arr` | 1 | 1 | 2–6 |
| `arr[2] = a` | 2 | 2 | 14 |
| `++c` | 3 | 3 | 14 |
| `c += a` | 90 | 65 | 436 |
| `if t then { a }` | 19 | 13 | 64 |
| `if t then { a } else { b }` | 36 | 26 | 124 |
| `while f do { a }`, zero iterations | 5 | 4 | 8 |
| `for x in arr do { a }`, 4 elements | 124 | 91 | 713 |
| `0 until 4` | 808 | 574 | 4320 |
| `run id a`, a `define`d call | 1 | 0 | 2 |
| `define partition L to R = { L }` | 7543 | | |

- **`+` costs 88 activations where `-` costs 1.** Since `+` also joins sequences, `PLUS_M` asks
  `typeof A >= T_SEQ` and branches with `if … else`. `>=` is `not _isneg`, `not` is an
  `if … else`, an `if` is a one-shot `while`, and `while` is `WHILE_M` over `_whilenot0`. The type
  switch of one numeric addition therefore runs four loops. `==` pays the same price several times
  in `EQUAL_M`. In August `+` was `{ _add ACC OP }`.
- **`if` rides the `while` rule**, not `_whilenot0` directly, so every branch pays for a deferred
  condition, two `local`s and two block literals.
- **`0 until n` builds its list with `RANGE += START++`**, one `PLUS_M` and ~200 activations per
  element. This is the
  "`define`/`local` function form adds 60 %" of the baseline: the benchmark's function form loops
  with `for j in 0 until …`, the August shape with `while`. The function call itself costs one
  activation.
- **`define` is a program.** It splits its pattern text character by character in ProScript
  (`WORDS_M`, `TOKENS_M`, each `WORD += CHAR` a `PLUS_M`), 7,543 activations for a three-word
  pattern.

All of this is inherent to "type dispatch and control flow are policy" only as long as the
kernel's one conditional is a loop. ADR 0155 (`_if`, `_sign`) removes that reason.

## Factor 2: what an activation costs

- **Key resolution is 27–30 % of all run time.** `Frame.find_ns` probes every namespace of the
  env with `Hashtbl.mem`, which hashes the key string again per namespace, and `lookup` then
  hashes once more to read. A rule body adds two namespaces (its `Act`, and a `Scope` since every
  `{ }` body is scoped), so the env is 10–14 deep on average in bubblesort, 20–30 in the recursive
  quicksort and 38–51 in its nested form. Spike: namespaces as short association lists compared
  with `String.equal`.

  | case | before | after | change |
  | --- | --- | --- | --- |
  | bubblesort n=200, August shape | 3.879 s | 2.841 s | −27 % |
  | bubblesort n=200, bench form | 7.181 s | 5.062 s | −30 % |
  | quicksort n=1000, hoisted defines | 2.336 s | 1.686 s | −28 % |

- **The rest of the 2.1x is not broken down by measurement.** After the spike an activation
  still costs ~0.56 µs against 0.35 µs. Candidates, from reading: a unit cursor with one cache
  lookup per unit where August iterated a pre-parsed unit array (ADR 0108, 0112), a fresh `Scope`
  table per scoped activation (ADR 0105), the site stamp copying a macro record per macro slot,
  and `Array.of_list macro.toks` per activation (31 million tokens copied at n=200, an estimated
  3 %).

The env depth is inherent to ADR 0101: a rule body sees its caller's namespaces. The hashing is
not.

## Quicksort: nested `define`

The benchmark's quicksort nests `define partition` and `define swap` inside the functions that
call them. The same algorithm with the three helpers defined once at top level:

| n | nested | hoisted | factor |
| --- | --- | --- | --- |
| 100 | 2.17 s | 0.39 s | 5.6x |
| 300 | 7.09 s | 0.81 s | 8.8x |
| 600 | 17.05 s | 1.48 s | 11.6x |
| 1000 | 36.55 s | 2.34 s | 15.6x |

Hoisted grows as n log n. Two mechanisms separate the columns:

- **A `define` in a function body runs on every call**, at ~7,500 activations each. At n=100 the
  nested form does 1.71 million activations against 0.19 million.
- **Its rule is never withdrawn.** `_activate` installs into the global grammar, so after
  `run outer 4` a nested `inner` is callable from top level. Every further call adds a rule of the
  same shape on the head `run`, which all `define`d functions share. `Grammar.active` re-walks the
  head's whole history on each install, and `Frame.propagate` repeats that for every macro frame
  on the stack. The history reaches 2,014 rules at n=1000, and the rules walked grow quadratically:
  0.4 million at n=100, 40 million at n=1000. This is the superlinear part.

## Load

ProScript's load went from 142 to 36,550 activations: it now loads `ebnf.prs`, `regex.prs` and
`numbers.prs` and writes its own rules in the EBNF notation those define, and it builds the eight
compound assignments from source text. The cost is paid once per run and is ~0.2 s.

## What follows

| finding | kind | goes to |
| --- | --- | --- |
| key resolution rehashes per namespace | fix, low risk | `T-069` |
| a rule activated in a function body outlives it, and the head history is re-walked per install | decision, then fix | `T-070` |
| `+`, `==`, `not`, `if`, `until`, `define` in ProScript | rework once `_if`/`_sign` exist | `T-071` |
| a native primitive behind a rule costs a full activation | constraint on the calling convention | `T-036` |
| residual per-activation cost | unmeasured | open, see above |

For `T-036`: a policy moved from OCaml into Protos costs at least one activation per rule it
uses, ~0.5–0.7 µs each, and the costs multiply through every construct it is written with. A
rule whose macro *is* the primitive, applied without a frame, would make `a - b` cheaper than
it is today.

## Reproducing

`python bench/bench.py` gives the bench-form timings. The August-shape program is the loop of
`artefacts/perf-bubblesort.md` in today's syntax (`{ }` blocks, `array[j] = …`), with the same
data on both builds. The counters (activations, cache hits, namespace probes, rules walked by
`Grammar.active`) were `incr` lines in `Eval.activate`, `Eval.next_unit`, `Frame.find_ns` and
`Grammar.active`, printed at exit.

The spike scripts (program generators, `pricelist.py`, the `patch_ns.py` rehash spike) are in
`perf-spike/` beside this file.
