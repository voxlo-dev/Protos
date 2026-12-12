# Spec — define and lexing speed

Date: 2026-12-12 · Status: approved · Tickets: `T-123`, `T-113`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

Two known slow spots of ProScript programs, measured on `65cda046` before this spec (one session,
instrumented build, reverted):

- **`define` against lambdas (`T-123`).** quicksort n=600: lambda 0.148 s, `define` at top level
  0.153 s, `define` nested (the bench copy) 0.364 s, ProScript load alone 0.095 s. A `define` call
  costs what a lambda call costs; the gap is the inner `define`s, installed and withdrawn on every
  call (1 201 times here). Of the ~210 ms extra, `Frame.propagate` takes ~127 ms: each install and
  each withdrawal is applied to every frame on the stack (88 597 frame updates), each recomputing
  the `run` head's active group. Fresh parses under a non-empty delta cost ~15 ms. Per install on
  a shallow stack: `DEFINE_M` cutting and building the pattern ~16 µs, coreutils filing ~10 µs,
  `_activate` plus withdrawal ~7 µs.
- **Rule install cost (`T-113`).** The ticket's premise does not hold: installing a rule costs
  microseconds, a top-level `_set _rule …` line evaluates in < 20 µs. The ~0.1–0.2 ms per line is
  lexing: when the lexical rules change, `Eval.rechunk_rest` re-chunks the whole unread stream, and
  under ProScript's lexical rules `Lex.tokenize` costs ~2 µs per char. Loading ProScript spends
  ~50 of ~85 ms in 24 such re-chunks of ~25k chars; every program pays the same rate on its own
  text. `Lex.matches` tries every lexical rule at every non-whitespace position.

## Scope

- **In:** a first-char prefilter for lexical rules; grammar changes reaching a suspended frame
  only when it resumes, with an install and its withdrawal cancelling in between; `DEFINE_M`'s
  pattern built once per pattern text; lambda cases and a `--exe` flag in `bench/bench.py`.
- **Out:** installing inner `define`s once (a language change, ADR 0203); lazy re-chunking of the
  stream (a follow-up if the prefilter leaves rechunking dominant); the growing ruleset lists
  (`T-127`); `T-077`/`T-125`/`T-126`.

## Approach

Four packages, each measured with `bench/bench.py` in one session against the build before it
(ADR 0202): the binary of the previous commit is copied to `.temp/bench-base.exe` before the
package changes code and run with `--exe`; no case may be slower beyond its run-to-run band, the
gains go into this spec's **Measurements**.

1. The bench first, so every later package is measured on both forms.
2. The lexer prefilter: each lexical rule gets the set of chars a non-empty match can start with
   (or "any"), computed once when the rule is built; `tokenize` skips a rule whose set excludes
   the char at the position. Same result by construction.
3. Deferred propagation (ADR 0204, amends 0112): a grammar change applies at once to the live
   grammar and the running (innermost) frame; the frames below get it when they run again. Each
   frame keeps a pending net change list keyed by rule identity; `Frame.pop` merges the popped
   frame's pending list into the frame below, where an add and a remove of the same rule cancel;
   a frame applies its pending list before its next parse. A rule installed and withdrawn while
   its caller is suspended never reaches the caller, so the caller's delta stays empty and its
   body cache stays in use.
4. `DEFINE_M` keeps the built pattern per pattern text in the dictionary and builds only the rule
   per call.

## Behaviour delta

None observable. Every unit still parses under the grammar it parses under today: a suspended
frame cannot parse, so deferring a change until it resumes changes no parse
([parsing](../../docs/behaviour/parsing.md#grammar-and-rules), "Grammar versions" holds). A
`--parse-dump` gv column may show an older version for a unit of a frame whose changes cancelled;
it is still the version of the grammar the unit was parsed under. Lexing yields the same tokens.
`define` keeps its semantics (ADR 0203).

## Components

- **`bench/bench.py`** — new cases `quicksort_lambda`, `bubblesort_lambda`, `matrix_mul_lambda`:
  frozen copies of the lambda bodies of today's `examples/quicksort.prs`, `bubblesort.prs`,
  `matrix_mul.prs` (adapted to the case's generated input like the `define` cases), same sizes as
  their `define` twins; `--exe PATH` runs another binary (and implies `--no-build`). The docstring
  says both forms are frozen; `docs/dev.md`'s benchmark section names the new cases and the flag.
- **`lib/types.ml`, `lib/lex.ml`** — the lexical rule carries its first-char set (`first : FAny |
  FSet of int list` or similar; codepoints, as `LChars` holds them), computed from `lpat` where the
  rule is built (`Build`/`Native` `_lexrule`/`_lexsplit`/`_lexskip`). Nullable prefixes (`LOpt`,
  `LRep`, `LBol`, `LEol`, `LCap` of a nullable) union with what follows; `LTill`, a negated
  `LChars` or anything unknown is `FAny`. `tokenize` checks it before `matches`.
- **`lib/frame.ml`, `lib/eval.ml`, `lib/native.ml`** — `Frame.propagate` applies to the running
  frame only and records the change on it as pending for the frames below; `Frame.pop` hands the
  pending list down with cancellation; `Eval.next_unit` applies a frame's pending list to its
  `Own` grammar (updating `added`/`removed` as today) before it parses. A `Live` frame ignores it.
  An unwinding pop (`Thrown`, errors) hands down too. The frame record gains the pending field.
- **`examples/proscript.prs`** — `DEFINE_M` looks up `_DEFINE_PAT <pattern text>` (any computed
  key name not a user could write); on a miss it cuts the pattern as today, checks the terminal and
  stores the built pattern value; then `_rule 95 <stored pattern> _catching RETURN_TAG BODY`.
  `proscript-demo.prs`'s define is out of scope.

## Strategy

- **Testing:** light-tdd · **e2e:** no
- **Test scope:** lexer prefilter (`test/unit/test_lex.ml`: tokens equal with and without the
  filter over rules with nullable prefixes, `_till`, negated classes, multi-byte chars); deferred
  propagation (`test/unit/test_frame.ml` / `test_eval.ml`: a caller resumes with an empty delta
  after a callee's scoped rule; a rule activated in a callee and left active reaches the caller; a
  throw unwinding through frames hands changes down; the caller's cache is used); `DEFINE_M` memo
  (`test/protos/proscript-fn.prs`: the same pattern defined twice and recursively yields working,
  distinct rules; the no-terminal error still raised on every define). The full unit and Protos
  suites guard "no behaviour change".
- **Smoke script:** —
- **Delegation:** delegated
- **e2e test case:** —

## Implement packages

1. **Bench: lambda cases and `--exe`** · ticket: `T-123` · files: `bench/bench.py`, `docs/dev.md`
   (benchmark section)
   - [ ] the three lambda cases run, check their output against the Python reference and print in
     the table beside the `define` cases
   - [ ] `--exe PATH` benches another binary without building
   - [ ] a full bench run of `HEAD` is recorded in **Measurements** as the baseline
2. **Lexer first-char prefilter** · ticket: `T-113` · files: `lib/types.ml` (lexrule), `lib/lex.ml`
   (`matches`, `tokenize`), where lexical rules are built (`lib/build.ml`, `lib/native.ml`),
   `test/unit/test_lex.ml`
   - [x] the core tests above written first and red for the missing set, then green
   - [x] unit and Protos suites green
   - [x] bench against the package-1 binary: no case slower, `load` and `parse` gains recorded
3. **Deferred grammar propagation** · ticket: `T-123` · files: `lib/types.ml` (frame),
   `lib/frame.ml` (`propagate`, `pop`), `lib/eval.ml` (`next_unit`, `withdraw`, `activate`),
   `lib/native.ml` (`op_activate`), `test/unit/test_frame.ml`, `test/unit/test_eval.ml`,
   `docs/architecture.md` ("Frames & activation")
   - [x] the core tests above written first and red, then green
   - [x] unit and Protos suites green
   - [x] bench against the package-2 binary: no case slower, the `quicksort` (`define`) gain
     recorded
4. **`DEFINE_M` builds each pattern once** · ticket: `T-123` · files: `examples/proscript.prs`
   (`DEFINE_M`), `test/protos/proscript-fn.prs`
   - [x] the Protos tests above written first and red, then green
   - [x] unit and Protos suites green
   - [x] bench against the package-3 binary: no case slower, gains recorded

## Acceptance criteria

- [x] No observable change: unit and Protos suites green after every package, all bench outputs
  checked
- [x] Every package measured against the build before it, no case slower, gains in
  **Measurements**
- [x] nested `define` quicksort n=600 closer to its lambda twin than 0.364 s vs 0.148 s, the
  remaining gap stated
- [x] ProScript `load` faster than 0.095 s on the same machine

## Measurements

<!-- one table per package: case, n, before, after (bench medians, same session) -->

### Package 1 — baseline, commit `b40ab854`

The interpreter of `b40ab854`; package 1 changes no `lib/`, `bin/`, `kernel/` or `examples/` file,
so its commit runs the same binary. 5 runs, seed 42, one session. Bands mostly 1–3 %, `load` 18 %
(one fast outlier), `matrix_mul` 30 and `parse` 1000 ~7 %; same-binary reruns differ up to ~10 %.

| case | n | median | min | max | band |
| --- | --- | --- | --- | --- | --- |
| load | 0 | 0.119 s | 0.100 s | 0.121 s | 17.6% |
| bubblesort | 50 | 0.103 s | 0.103 s | 0.106 s | 2.8% |
| bubblesort | 100 | 0.123 s | 0.122 s | 0.125 s | 2.3% |
| bubblesort | 200 | 0.198 s | 0.197 s | 0.198 s | 0.6% |
| bubblesort_lambda | 50 | 0.101 s | 0.100 s | 0.102 s | 1.6% |
| bubblesort_lambda | 100 | 0.116 s | 0.116 s | 0.117 s | 1.2% |
| bubblesort_lambda | 200 | 0.177 s | 0.176 s | 0.178 s | 1.5% |
| quicksort | 100 | 0.128 s | 0.127 s | 0.130 s | 2.2% |
| quicksort | 300 | 0.220 s | 0.218 s | 0.221 s | 1.6% |
| quicksort | 600 | 0.364 s | 0.361 s | 0.368 s | 2.1% |
| quicksort_lambda | 100 | 0.104 s | 0.102 s | 0.105 s | 2.7% |
| quicksort_lambda | 300 | 0.120 s | 0.119 s | 0.120 s | 0.8% |
| quicksort_lambda | 600 | 0.149 s | 0.148 s | 0.151 s | 2.3% |
| matrix_mul | 30 | 0.112 s | 0.109 s | 0.117 s | 7.1% |
| matrix_mul | 100 | 0.272 s | 0.271 s | 0.273 s | 0.6% |
| matrix_mul_lambda | 30 | 0.109 s | 0.108 s | 0.111 s | 2.4% |
| matrix_mul_lambda | 100 | 0.267 s | 0.264 s | 0.273 s | 3.6% |
| parse | 1000 | 0.172 s | 0.170 s | 0.182 s | 6.9% |
| parse | 3000 | 0.352 s | 0.349 s | 0.357 s | 2.1% |

### Package 2 — lexer first-char prefilter

`.temp/bench-base.exe` (the package-1 binary, `80d2caef`) against the package-2 build, back to
back in one session, 5 runs, seed 42; medians. Every case is faster, none slower. `load` falls by
~46 ms (−39 %), `parse` by 28–29 %; the other cases gain the same ~23–25 ms of ProScript load
plus their own lexing. The base side's `load` band was 37.5 % (one slow outlier); its median
matches the package-1 baseline.

| case | n | before | after | change |
| --- | --- | --- | --- | --- |
| load | 0 | 0.119 s | 0.073 s | −38.7% |
| bubblesort | 50 | 0.103 s | 0.080 s | −22.3% |
| bubblesort | 100 | 0.122 s | 0.100 s | −18.0% |
| bubblesort | 200 | 0.197 s | 0.174 s | −11.7% |
| bubblesort_lambda | 50 | 0.101 s | 0.078 s | −22.8% |
| bubblesort_lambda | 100 | 0.116 s | 0.094 s | −19.0% |
| bubblesort_lambda | 200 | 0.176 s | 0.152 s | −13.6% |
| quicksort | 100 | 0.128 s | 0.104 s | −18.8% |
| quicksort | 300 | 0.221 s | 0.195 s | −11.8% |
| quicksort | 600 | 0.363 s | 0.336 s | −7.4% |
| quicksort_lambda | 100 | 0.103 s | 0.078 s | −24.3% |
| quicksort_lambda | 300 | 0.120 s | 0.096 s | −20.0% |
| quicksort_lambda | 600 | 0.147 s | 0.122 s | −17.0% |
| matrix_mul | 30 | 0.110 s | 0.083 s | −24.5% |
| matrix_mul | 100 | 0.274 s | 0.203 s | −25.9% |
| matrix_mul_lambda | 30 | 0.109 s | 0.082 s | −24.8% |
| matrix_mul_lambda | 100 | 0.265 s | 0.199 s | −24.9% |
| parse | 1000 | 0.174 s | 0.124 s | −28.7% |
| parse | 3000 | 0.351 s | 0.255 s | −27.4% |

### Package 3 — deferred grammar propagation

`.temp/bench-base.exe` (the package-2 binary, `8b7b7013`) against the package-3 build, back to
back in one session, 5 runs, seed 42; medians. The nested-`define` `quicksort` gains 10–130 ms
(−11 to −39 %), growing with n: its inner `define`s no longer touch the waiting callers. Every
other case is within ±4 % of its base, inside the run-to-run band; interleaved 7- and 9-run
reruns of the lambda and `matrix_mul` cases put them within ~1 ms. `quicksort` n=600 now runs
0.206 s against its lambda twin's 0.121 s: the remaining ~85 ms gap is the inner `define`s
themselves, cut, built and filed on every call (package 4), and the body's fresh parses under
its own non-empty delta.

| case | n | before | after | change |
| --- | --- | --- | --- | --- |
| load | 0 | 0.072 s | 0.072 s | 0.0% |
| bubblesort | 50 | 0.078 s | 0.080 s | +2.6% |
| bubblesort | 100 | 0.098 s | 0.099 s | +1.0% |
| bubblesort | 200 | 0.173 s | 0.173 s | 0.0% |
| bubblesort_lambda | 50 | 0.077 s | 0.078 s | +1.3% |
| bubblesort_lambda | 100 | 0.092 s | 0.094 s | +2.2% |
| bubblesort_lambda | 200 | 0.150 s | 0.154 s | +2.7% |
| quicksort | 100 | 0.102 s | 0.091 s | −10.8% |
| quicksort | 300 | 0.194 s | 0.136 s | −29.9% |
| quicksort | 600 | 0.336 s | 0.206 s | −38.7% |
| quicksort_lambda | 100 | 0.078 s | 0.079 s | +1.3% |
| quicksort_lambda | 300 | 0.095 s | 0.095 s | 0.0% |
| quicksort_lambda | 600 | 0.122 s | 0.121 s | −0.8% |
| matrix_mul | 30 | 0.083 s | 0.084 s | +1.2% |
| matrix_mul | 100 | 0.200 s | 0.201 s | +0.5% |
| matrix_mul_lambda | 30 | 0.081 s | 0.082 s | +1.2% |
| matrix_mul_lambda | 100 | 0.196 s | 0.197 s | +0.5% |
| parse | 1000 | 0.124 s | 0.124 s | 0.0% |
| parse | 3000 | 0.250 s | 0.252 s | +0.8% |

### Package 4 — `DEFINE_M` builds each pattern once

The package changes only `examples/proscript.prs`, which `--exe` cannot isolate (both sides run
this tree's ProScript), so the base is a plain run on the clean package-3 tree (`6069f8a1`) and the
after a plain run with the change, back to back in one session, 5 runs, seed 42; medians. Only
the nested-`define` `quicksort` moves: −5 to −29 ms (−5 to −14 %), growing with n, as each inner
`define` now builds only its rule. Every other case is within ±3 % of its base, inside the
run-to-run band. `quicksort` n=600 now runs 0.176 s against its lambda twin's 0.123 s (from
0.364 s against 0.149 s at the baseline): the remaining ~53 ms is the per-call rule build,
coreutils filing, activation and withdrawal of the inner `define`s, and the body's fresh parses
under its own non-empty delta. `load` stays at ~0.09 s median in both runs of this session (bands
~21–24 %, one fast run each), below the 0.095 s criterion.

| case | n | before | after | change |
| --- | --- | --- | --- | --- |
| load | 0 | 0.089 s | 0.090 s | +1.1% |
| bubblesort | 50 | 0.079 s | 0.080 s | +1.3% |
| bubblesort | 100 | 0.100 s | 0.099 s | −1.0% |
| bubblesort | 200 | 0.176 s | 0.174 s | −1.1% |
| bubblesort_lambda | 50 | 0.080 s | 0.078 s | −2.5% |
| bubblesort_lambda | 100 | 0.094 s | 0.094 s | 0.0% |
| bubblesort_lambda | 200 | 0.153 s | 0.153 s | 0.0% |
| quicksort | 100 | 0.093 s | 0.088 s | −5.4% |
| quicksort | 300 | 0.139 s | 0.121 s | −12.9% |
| quicksort | 600 | 0.205 s | 0.176 s | −14.1% |
| quicksort_lambda | 100 | 0.078 s | 0.080 s | +2.6% |
| quicksort_lambda | 300 | 0.096 s | 0.097 s | +1.0% |
| quicksort_lambda | 600 | 0.123 s | 0.123 s | 0.0% |
| matrix_mul | 30 | 0.084 s | 0.083 s | −1.2% |
| matrix_mul | 100 | 0.201 s | 0.200 s | −0.5% |
| matrix_mul_lambda | 30 | 0.083 s | 0.084 s | +1.2% |
| matrix_mul_lambda | 100 | 0.200 s | 0.198 s | −1.0% |
| parse | 1000 | 0.126 s | 0.126 s | 0.0% |
| parse | 3000 | 0.254 s | 0.249 s | −2.0% |

## Open questions

None. ADR 0203 settles `T-123`, ADR 0204 the deferred propagation.
