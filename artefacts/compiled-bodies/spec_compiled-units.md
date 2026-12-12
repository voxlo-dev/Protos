# Spec — compiled units

Date: 2026-12-12 · Status: done · Tickets: `T-126`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

After `T-125` a reduction still redoes per-node work on every evaluation (ADR 0206): whether a
rule's slots are plain, which operand sorts apply, the callee's shape, a `Place` per key, lists
and options along the way. A spike on `b5a68910` compiled every cached unit to closures that
take these decisions once (one session, base and spike alternating, medians of 5 runs, two
rounds):

| Case | base | spike |
| --- | --- | --- |
| load | 72–73 ms | 72–73 ms |
| bubblesort n=200 | 158 ms | 128–129 ms |
| bubblesort_lambda n=200 | 138 ms | 116 ms |
| quicksort n=600 | 155–157 ms | 145–147 ms |
| quicksort_lambda n=600 | 117–119 ms | 105 ms |
| matrix_mul n=100 | 195 ms | 188 ms |
| parse n=3000 | 241–243 ms | 243–244 ms |

A lookup histogram on bubblesort n=200 (960k lookups, 4.5 M cells walked) shows where name
resolution spends: the slots of the running activation (`A`/`B` of `>`, `SEQ`, `INDEX`) are
found within 1–2 cells; the walks are the program's outer keys (`A` at a mean depth of 2.5
namespaces, `j` 1.5) and dict keys such as `NIL` that cross the whole environment. Slot access
by index, which reaches only the running activation's slots, has nothing to save there.
Decided (ADR 0207): build the closures, drop the slot index.

## Scope

- **In:** compiled code per cached unit, the interpreter kept for everything uncached; the
  option-free key read and the arithmetic table the spike measured; the bench comparison against
  `b5a68910`.
- **Out:** slot access by index (ADR 0207); caching outer-key lookups; frameless `_exec` of
  single-unit blocks; prim calling conventions without an operand list (`run`'s list stays);
  the value representation.

## Approach

A unit cached under its macro's capture with an empty delta is final (ADR 0112, 0206), so code
compiled from it is final too: it hangs off the cache entry and is shared wherever the cache is
shared (`{ m with site }` copies, scope copies), since it reads nothing of the macro but the
node. It is made on the unit's first run from the cache and reused from then on.

- **Cache entries carry code.** A cache entry is `{ unode; uend; mutable ucode }`; `code_of`
  compiles on first use. `run` takes the next unit as code: with an empty delta and an owner, a
  cache hit runs the entry's code; a miss parses through `next_unit`, which stores the entry,
  and runs its code; any other cursor (frame 0, a non-empty delta) evaluates the node as today.
  The parse log is untouched: a hit logs nothing, a parse logs as before.
- **Shape holds the entry.** `Single` carries the unit 0 cache entry, so `run_rule_body` runs a
  single-unit body's code through `inline_body` without a table lookup; the interpretive and the
  compiled reduction share `run_rule_body`.
- **What compiles.** A literal yields its value; a key yields one `Place` made at compile time,
  and in a value position (a unit, an `OValue` operand) reads the key directly; a core op
  resolves its operands by sort, specialised for 0–2 operands; a rule over a native with plain
  slots and matching arity (1–3) and a rule over a macro with plain slots (1–3) evaluate all
  operands, then coerce and stamp each slot, then coerce operands or build the slot namespace,
  in the order of the interpreter's three phases. Everything else — dispatch, collect and
  absent slots, `NSeq`, `NBuild`, other arities — compiles to a call of `eval_node`.
- **Allocation fixes**, no behaviour: `deref1` walks the environment without an option per
  step; `_arith` takes its operation from a table built once instead of a closure per call.

## Behaviour delta

None. Against the sprint's **Evaluation** and **Macros and activation** context: results,
evaluation and coercion order, the error raised and when, site stamping, resolution, the depth
count, frame chains and `--parse-dump` are those of the interpreter.

## Components

- `lib/types.ml` — `centry` (`unode : node; uend : int; mutable ucode : (unit -> value) option`);
  `macro.cache : (int, centry) Hashtbl.t`; `shape = Unknown | Single of centry | Multi`.
- `lib/eval.ml` — `deref1` option-free; `shape_of`, `next_unit` read and store entries;
  `run_rule_body` runs `Single e` via `code_of e`; `inline_body` takes code; `run` drives
  `next_code`; the compile cluster `code_of`, `compile_unit`, `compile`, `compile_operand`,
  `compile_core`, `compile_native`, `compile_rule`, sharing `slot_conv` (a slot's coercion and
  site stamp) with `eval_node`'s native fast path and `bind_generic`.
- `lib/native.ml` — `arith_tbl` beside `arith_op`.
- `docs/architecture.md` (Evaluator) names compiled units — sprint close.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `test/unit/test_eval.ml`: a unit run from a macro's cache carries compiled
  code after its first run, a unit parsed under a non-empty delta does not; compiled and
  interpreted runs agree on operand aliasing (a later operand writing the key an earlier one
  names), on which coercion error a rule with two bad operands raises, on site stamping of a
  macro passed through a sorted slot, on raw slots binding a bare word as its place, and on a
  place into a single-unit body's slot namespace being read through. The existing unit suite
  and every `test/protos/` file are the regression net.
- **Smoke script:** —
- **Delegation:** inline
- **e2e test case:** —

## Implement packages

1. **Compiled units** — cache entries with code, the compile cluster, the allocation fixes,
   tests · ticket: `T-126` · files: `lib/types.ml` (`macro`, `shape`), `lib/eval.ml`
   (`deref1`, `shape_of`, `run_rule_body`, `inline_body`, `run`, `next_unit`, the compile
   cluster), `lib/native.ml` (`op_arith`), `test/unit/test_eval.ml`
   - [x] Every unit served from a macro's cache runs compiled; frame 0 and non-empty-delta units
         run interpreted.
   - [x] The **Test scope** tests written and green; `dune test` green: unit suite and every
         `test/protos/` file.
   - [x] `bench/bench.py` against `b5a68910` (`.temp/bench-t126-base.exe`), one session,
         alternating: no case slower beyond its band; the numbers go into **Measurements**.

## Acceptance criteria

- [x] A cached unit runs as compiled code from its first run from the cache on; no observable
      difference to the interpreter (the existing suite unchanged and green).
- [x] Operand aliasing, coercion error order, site stamping, raw slots and place read-through
      agree between compiled and interpreted runs.
- [x] No bench case slower than `b5a68910`; the gain is recorded below.

## Measurements

Build against `b5a68910`, one session, full bench alternating base · new · base · new (medians of
5 runs; change of the summed medians; the first base `load` run, 0.091 s, is a cold start). The
benched build differs from the committed one in a comment and the collect path's shared
`slot_value`, which no case reaches.

| Case | n | base | new | change |
| --- | --- | --- | --- | --- |
| load | 0 | 0.073 s | 0.072–0.073 s | −1 % |
| bubblesort | 50 / 100 / 200 | 0.080 / 0.095 / 0.158–0.159 s | 0.077–0.079 / 0.089–0.090 / 0.130–0.131 s | −3 / −6 / −18 % |
| bubblesort_lambda | 50 / 100 / 200 | 0.077–0.078 / 0.089–0.090 / 0.138–0.139 s | 0.077–0.078 / 0.085 / 0.116–0.117 s | 0 / −5 / −16 % |
| quicksort | 100 / 300 / 600 | 0.085–0.088 / 0.112–0.113 / 0.156–0.163 s | 0.083–0.085 / 0.107–0.109 / 0.143–0.144 s | −3 / −4 / −10 % |
| quicksort_lambda | 100 / 300 / 600 | 0.079–0.080 / 0.095 / 0.120–0.122 s | 0.077–0.078 / 0.087–0.089 / 0.105–0.107 s | −3 / −7 / −12 % |
| matrix_mul | 30 / 100 | 0.084–0.085 / 0.195–0.197 s | 0.082–0.084 / 0.189–0.191 s | −2 / −3 % |
| matrix_mul_lambda | 30 / 100 | 0.083 / 0.188–0.198 s | 0.082 / 0.182–0.184 s | −1 / −5 % |
| parse | 1000 / 3000 | 0.123–0.128 / 0.245–0.249 s | 0.125 / 0.245–0.246 s | 0 / −1 % |

No case slower. The gain grows with the work per run: about a third of bubblesort n=200's compute
time (wall minus load), a fifth of quicksort's.
