# Spec — inline single-unit bodies

Date: 2026-12-12 · Status: done · Tickets: `T-077`, `T-125`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

`T-077` asked which step short of a JIT pays. A spike on `202c39fe` answered it with numbers (one
session, base and prototype alternating, two rounds each, `bench/bench.py --exe`):

- **A frame is cheap.** Running every unscoped single-unit rule body in its caller's frame removes
  205k of 280k frames from bubblesort n=200 but saves only ~8 % of its compute time (wall minus the
  ~0.073 s load): about 0.04 µs per frame, not the ~0.5 µs per activation the ticket assumed.
- **The cost of a reduction is the dynamic work per node.** `Gc.Memprof` sampling on bubblesort
  n=200 (~77 M words allocated past the load) puts it in closures and lists built on every
  `eval_node` (`plain_slots`' `List.exists` closure 5.6 %, the native fast path's `List.map`s
  ~7 %), a `Hashtbl.create` per bind (4.9 %), `find_cell`'s closure per lookup (4.2 %), a `Place`
  record per key read, persistent-map writes; name resolution walks 3.5 M cells for 1.1 M lookups.
  That is what `T-126` targets; this spec takes the cheap part of it.
- **matrix_mul** is dominated by lexing its 35 kB matrix literal; it hardly measures reductions.

Decided (ADR 0206): build `T-125` as inline single-unit bodies plus the allocation fixes the
profile names; keep `T-126`, retargeted at per-node work and slot access.

## Scope

- **In:** an unscoped rule or lambda body of exactly one unit reduces in its caller's frame
  (`T-125`); the allocation fixes in `plain_slots`, `Frame.find_cell` and `bind_generic`'s collect
  table; the bench comparison against `202c39fe`.
- **Out:** multi-unit and scoped bodies (`T-126`); compiled closures, slot indices (`T-126`); the
  lexing cost of large literals.

## Approach

A rule body of one unit is parsed under its macro's own capture only: its first unit is parsed
before anything in the activation can change the grammar, so the cached parse at position 0 is the
parse every activation would make. Such a body needs a frame for nothing but the environment
`act :: base`, and the frame chain.

- **Shape, once per macro value.** On its first reduction as a rule or lambda body, an unscoped
  macro's unit 0 is parsed under `cap` exactly as `next_unit` would (stored in the shared cache,
  logged for `--parse-dump` as unit 0 of the macro's id) and the body is classified: **single**
  when only newline tokens follow that unit, **multi** otherwise (or when the body is empty). The
  verdict sits beside the cache and is shared with it: a copy that shares the cache shares the
  verdict, the rule's private copy (`Build.build_rule`) gets a fresh one with its fresh cache. A
  `ParseError` from that parse leaves the verdict open and falls back to the ordinary activation,
  which raises it as before.
- **Inline reduction.** A single body with a frame on the stack runs in the running frame: the
  depth check and count of `Frame.push` apply (`Frame.enter` / `Frame.leave`), the frame's `env`
  is set to `act :: (site or the env it had)` for the evaluation of the unit (`eval_unit`) and
  restored on every exit, a throw included; a resulting place with a path into `act` is read
  through before the restore (the lifetime rule of `activate`). Everything that resolves a key or
  captures an environment — reads, writes, `_get` on a computed key, `_local`, `_lambda`, a site
  stamped on an inner bind, a grammar change's scope — sees exactly what it sees in a frame of its
  own. Without a frame on the stack (a direct `eval_node` in a unit test) the ordinary activation
  runs.
- **Allocation fixes**, no behaviour: `plain_slots` without a closure per call; `find_cell` as a
  top-level recursion; `bind_generic` creates its collect table only when a binding collects.

## Behaviour delta

Against the sprint's **Macros and activation** context (`docs/behaviour/machine.md`, Activation):

- A rule or lambda whose body is a macro of exactly one unit, without a scope, reduces without a
  frame: its slots bind in a fresh namespace, then its unit runs in the caller's frame with that
  namespace in front of the body's site or the caller's environment. Resolution, capture and
  scoping are those of a frame of its own.
- The depth limit counts activations, a frameless single-unit reduction included: the limit and
  its RunError are unchanged.
- A RunError's frame chain names no frame for such a reduction, as for a native body.
- Unchanged: results, evaluation order, bind coercion, the lifetime of places into the slot
  namespace, `--parse-dump` (unit 0 of the body is logged once, under the macro's id), every rule
  for multi-unit and scoped bodies.

## Components

- `lib/types.ml` — `macro` gets `shape : shape ref` (`Unknown | Single of node | Multi`), shared
  like `cache`; `frame.env` becomes mutable.
- `lib/build.ml` — `make_macro` and `build_rule`'s private copy create a fresh `shape` beside
  their fresh cache.
- `lib/frame.ml` — `enter ()` (the depth check and count `push` uses) and `leave ()`;
  `find_cell` without a closure.
- `lib/eval.ml` — `run_rule_body act m` (used by `bind_generic` and `apply_value`'s lambda
  case): classify on `Unknown`, inline on `Single`, else `activate ~mode:(Rule_body act)`;
  `inline_body`; `plain_slots` and the collect table per the fixes.
- Tests construct macros by record literal in `test/unit/helpers.ml`, `test_eval.ml`,
  `test_oracle.ml`: they get the new field.
- `docs/architecture.md` (Frames & activation) names the frameless path — sprint close.

## Strategy

- **Testing:** light-tdd · **e2e:** no
- **Test scope:** `test/unit/test_eval.ml` (rule activation, beside `t_native_rule_no_frame`):
  a single-unit body pushes no frame, a multi-unit or scoped one does; same results through both
  paths; a computed key named like a slot still hits it; a lambda built in a single-unit body
  captures the slot namespace; runaway recursion through a single-unit rule ends in the depth
  RunError; a RunError from a single-unit body names no frame for it; a place into the slot
  namespace is read through. `test/protos/kernel-depth.prs` if the depth case reads better there.
- **Smoke script:** —
- **Delegation:** inline
- **e2e test case:** —

## Implement packages

1. **Inline single-unit bodies** — shape classification, the frameless reduction, the allocation
   fixes, tests first · ticket: `T-125` · files: `lib/types.ml` (`macro`, `frame`),
   `lib/build.ml` (`make_macro`, `build_rule`), `lib/frame.ml` (`push`, `find_cell`),
   `lib/eval.ml` (`bind_generic`, `apply_value`, `activate`, `plain_slots`), `test/unit/`
   - [x] The core tests of **Test scope** are written first and seen red for the missing
         behaviour (frame counts, frame chain), then green.
   - [x] `dune test` green: unit suite and every `test/protos/` file.
   - [x] `bench/bench.py` against `202c39fe` (`.temp/bench-base.exe`), one session, alternating:
         no case slower beyond its band; the numbers go into **Measurements**.

## Acceptance criteria

- [x] A single-unit unscoped rule or lambda body reduces without a frame push, from its first
      reduction on; a multi-unit, scoped or catching body activates as before.
- [x] Dynamic resolution inside such a body is unchanged: computed keys hit its slots, lambdas
      and sites capture its slot namespace, `_local` lands where it did.
- [x] Recursion through single-unit bodies still ends in `stack depth limit N exceeded`.
- [x] A RunError raised in such a body carries no frame entry for it.
- [x] No bench case slower than `202c39fe`; the gain is recorded below.

## Measurements

Spike, `202c39fe` against the prototype, wall time medians (5 runs), two rounds:

| Case | base | inline | inline + fixes |
| --- | --- | --- | --- |
| bubblesort n=200 | 0.175–0.178 s | 0.166–0.167 s | 0.164 s |
| bubblesort_lambda n=200 | 0.155 s | 0.146–0.147 s | — |
| quicksort n=600 | 0.165 s | 0.160–0.163 s | — |
| quicksort_lambda n=600 | 0.123–0.125 s | 0.120–0.123 s | 0.120 s |
| matrix_mul n=100 | 0.201–0.203 s | 0.199–0.202 s | 0.199 s |
| load | 0.073–0.074 s | 0.072–0.074 s | 0.074 s |

Build `89c1187e` against `202c39fe`, one session, full bench alternating base · new · base · new
(medians of 5 runs; change of the summed medians; the first base `load` run, 0.091 s, is a cold start):

| Case | n | base | new | change |
| --- | --- | --- | --- | --- |
| load | 0 | 0.073 s | 0.072–0.073 s | −1 % |
| bubblesort | 50 / 100 / 200 | 0.081 / 0.099–0.100 / 0.175–0.176 s | 0.079 / 0.095–0.098 / 0.158–0.159 s | −3 / −3 / −10 % |
| bubblesort_lambda | 50 / 100 / 200 | 0.079–0.080 / 0.094–0.095 / 0.154–0.156 s | 0.077–0.078 / 0.089–0.090 / 0.137–0.139 s | −3 / −5 / −11 % |
| quicksort | 100 / 300 / 600 | 0.087 / 0.117 / 0.165–0.167 s | 0.085–0.086 / 0.113 / 0.155 s | −2 / −3 / −7 % |
| quicksort_lambda | 100 / 300 / 600 | 0.080 / 0.097–0.099 / 0.123 s | 0.078 / 0.094 / 0.117–0.119 s | −3 / −4 / −4 % |
| matrix_mul | 30 / 100 | 0.085–0.086 / 0.202–0.203 s | 0.083 / 0.193–0.196 s | −3 / −4 % |
| matrix_mul_lambda | 30 / 100 | 0.083–0.084 / 0.197–0.200 s | 0.082–0.083 / 0.190 s | −1 / −4 % |
| parse | 1000 / 3000 | 0.126–0.127 / 0.250 s | 0.124–0.126 / 0.243–0.244 s | −1 / −3 % |

No case slower. The build gains more than the spike: its first reduction is already frameless and
the allocation fixes are in.
