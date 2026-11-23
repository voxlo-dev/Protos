# Spec — Native macros: a rule with a native body reduces without a frame

Date: 2026-11-23 · Status: approved · Tickets: `T-084`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

Every op is a parser word plus an arm of the `opcode` type plus an arm in `Eval.eval_core`. That
arm reads its operand nodes and chooses per operand between `value_of`, `target_of` and
`eval_node`. ADR 0157/0161 turn an op into a rule whose body is a **native macro**, a value that
the interpreter pre-fills in the dict and that reduces without an activation. `T-038` moves the op
set onto `core.prs` rules. This ticket builds the mechanism that move needs: the native value,
one calling convention over values, the frame-free reduction, and the δ-set and the dict defaults
as modules of their own (ADR 0159). It does not change how a program writes any op.

## Spike: `_macro` as a rule

Measured on `kernel-build` at `dc0f608` with a rule `mac BODY end` (`_bindbody b`, body
`_macro b _end`), called three times in a `_while` body, with `--parse-dump`:

- **Built once with its parse cache: yes.** The slot's macro keeps one identity across the
  iterations, and its body parses once, the same as an inline `_macro … _end`. The slot's `NBuild`
  is memoised in the `NRule` node, and that node sits in the enclosing body's cache.
- **Nesting: no, as `body_slice` stands.** A rule `mac2 BODY _end` cuts its body at the first
  `_end` of a nested `_pattern … _end`: `trailing token "_print"`. A body slot balances only the
  terminal in front of it (its own head), not the other openers that close on the same `_end`.

So `T-038` can make `_macro` a `core.prs` rule only if a body slot closing on `T` counts every
opener that also closes on `T`. Otherwise `__macro__` stays visible, which is the fallback ADR
0161 names. This spec builds neither (ADR 0169).

## Scope

- **In:** the `Native` value form and the `prim` record that replaces the `opcode` type. Every op
  is rewritten as a function over values in `lib/native.ml`. `NCore` and a native-bodied rule share
  one calling convention. A native-bodied rule reduces without a frame. `lib/defaults.ml` holds the
  dict defaults and pre-fills one `__NAME__` native per δ-op. `_typeof`, the dict dump and `_rule`
  learn the new value. `T-075` closes.
- **Out:** `core.prs` and every rename of a parser word (`T-038`). `_macro` as a rule and the
  body-slot balance (`T-038`, see the spike). `__KEYS__` and `__STR__` (moved to `T-053`). Dispatch
  by slot sort (`T-080`). The `__NIL__`/`__EOL__`/`__ERROR__` constants and the `core.prs` aliases
  (`T-038`). Error messages that name the `core.prs` rule instead of the native (`T-038`).

## Approach

**One record per op.** The `opcode` type goes. `types.ml` gets

```ocaml
and operand = OValue | OPlace | ORaw
and prim = { word : string; name : string; operands : operand list option; run : value list -> value }
```

`word` is the parser word (`"_add"`) and `name` the dict key (`"__ADD__"`; `""` for a syntax-only
prim). `operands` is `None` for a variadic one (the pattern blocks). `value` gains `Native of prim`
and `node` becomes `NCore of prim * node list`. An operand is resolved the way `eval_core`
resolves it today. `OValue` is `value_of` (`coerce TNil`, one deref), `OPlace` is `target_of`
(`coerce TPlace`), and `ORaw` is `eval_node`, the value as it is (`_bindin`/`_collect`/`_mkslot`
operands, `_nth`'s first operand, which keeps a place as a place).

**`native.ml` holds the δ-set.** Every arm of today's `eval_core`, `seq_op`, `arith`,
`eval_pattern`, `eval_lexrule`, `eval_rule`, `do_*`, `exec`, `eval_text_op`, `parse_lexical` and the
file I/O becomes one `prim` whose `run` takes the resolved values. The checks and error messages
stay as they are, with the arity error arms gone, since the resolver checks the count once.
`native.ml` sits above `eval.ml` and calls what it needs from it (`activate`, `exec`'s macro
activation, `drive_in`, `eval_node` for `_parse`'s units, `coerce`, places). `eval.ml` keeps the
evaluator, activation, the driver and key resolution. Its `NCore (p, args)` arm resolves `args` by
`p.operands` and calls `p.run`, so it needs no reference to `native.ml`. The pure helpers
`native.ml` shares with `eval.ml` (`as_seq`, `coerce`, place reads/writes, `sort_name`, value
formatting) stay in `eval.ml`, ahead of the recursive cluster.

**The parser finds a word's prim through a table** that `native.ml` fills at module
initialisation: `Parse.register : prim -> arity:int option -> unit`, or an equivalent table in
`parse.ml`. The special nud arms (`_rule`/`_ruleright`, pattern blocks, `_bind* _get`, `_bindin`)
look up their prim the same way. A test or the binary that parses must have `native.ml` linked and
initialised. Calling `Defaults.preload` guarantees that, so every entry point goes through it.

**A native-bodied rule.** `_rule`/`_ruleright` accept a `Native` as the body. `Build.build_rule`
keeps it as is, with no private copy and no `cap`, and raises a `BuildError` unless the pattern
binds exactly as many distinct `dst`s as the prim takes operands (a variadic prim is never a rule
body). `eval_node (NRule (r, bs))` runs phases 1–2 unchanged (evaluate all, coerce per slot, stamp
sites, merge collects), then:

- `Macro m` → today's path (an `Act` namespace, `activate`).
- `Native p` → the coerced values in order of first `dst` appearance, each coerced once more by
  the prim's own operand sort (`OPlace` → `coerce TPlace`, `OValue` → `coerce TNil`, `ORaw` →
  unchanged), and then `p.run`. There is no namespace, no frame and no `Frame.push`. A slot sort
  that cannot meet the prim's operand sort (a `_bind` slot for `__STORE__`'s target) is the
  prim's RunError. This second coercion is where `T-080`'s slot sorts later meet the prim's.

**Where a native is not a rule body.** `_exec` of a `Native`, a `Native` in a `TMacro` slot, and a
`Native` as a lexical action are RunErrors (`a native macro runs only as a rule body`).
`_typeof` gives it id 9. `sort_name` calls it `native macro`. `value_str` prints `native __ADD__`.

**`defaults.ml` holds the dict defaults.** `preload ()` writes today's `NIL`, `EOL`, `BOL` (with
`bol_string`), `EMPTY_STRING`, `EMPTY_LIST` and `ERROR`, and one `Native` per δ-prim under its
`name`. `Eval.preload_defaults` and every caller of it move there. `Build.mem` stays the dict
store. `Oracle.dump_dict` skips a `__`-prefixed key that holds a `Native`, so no `out.dict`
changes.

**δ-prims pre-filled (44):** `__STORE__ __DEL__ __ADD__ __SUB__ __MUL__ __DIV__ __MOD__ __AND__
__OR__ __XOR__ __LSHIFT__ __RSHIFT__ __WHILE__ __IF__ __SIGN__ __EXEC__ __EVAL__ __PRINT__
__INPUT__ __READ__ __WRITE__ __LEN__ __NTH__ __APPEND__ __TYPEOF__ __ACTIVATE__ __DEACTIVATE__
__CHARS__ __NOTCHARS__ __NOTWORD__ __CAP__ __TILL__ __LEXRULE__ __LEXSPLIT__ __LEXSKIP__ __PARSE__
__GET__ __SCOPE__ __LOCAL__ __CATCH__ __THROW__ __FLOAT__ __INT__ __CHAR__`. The syntax-only prims
(`_rule`, `_ruleright`, `_pattern`, `_opt`, `_rep`, `_alt`, `_bind* _get`, `_bindin`, `_collect`)
are prims in `NCore` but carry no `name` and get no dict key.

## Behaviour delta

Against the sprint's Behaviour context, §1.4, §5.3 and §10:

- **A native macro** is a value. The interpreter pre-fills one under `__NAME__` per δ-op. It runs
  only as a rule body. Anywhere else it is a RunError. `_typeof` of one is 9.
- **A rule whose body is a native macro** binds its slots as any rule does (all slots evaluated
  before any is bound, coerced per slot sort, collects merged), then runs the native on the slot
  values in pattern order **without an activation**. No frame, no namespace, no depth count. A
  rule whose distinct slots do not match the native's operand count is a BuildError at `_rule`.
- **Operands are values** (ADR 0157). `_while K M` reads M once and K, a place, before every
  iteration. Today it re-evaluates M's node each iteration. `_if V T E` evaluates both branch
  operands before it activates one. Today it evaluates only the taken one. Every other op already
  evaluates each operand once.
- **Everything else is unchanged:** words, arities, error messages, dumps, the corpus.

## Components

- `lib/types.ml`: `operand`, `prim`, `Native of prim`, `NCore of prim * node list`. The `opcode`
  and `numcast` types go (`numcast` folds into three prims).
- `lib/native.ml` (new): the δ-set and the syntax-only prims as `prim` records, and the parser
  table fill. It is the only home of an op's semantics.
- `lib/defaults.ml` (new): `preload`, the dict defaults and the pre-filled natives.
- `lib/eval.ml`: the evaluator, activation, the driver, key resolution and places. `NCore` resolves
  by `operands`. `NRule` branches on `Macro`/`Native`. No op semantics left.
- `lib/parse.ml`: `core_ops` becomes the registered table. The nud arms build `NCore (prim, …)`.
- `lib/build.ml`: `build_rule` accepts a `Native` body with the arity check. `bol_string` moves to
  `defaults.ml` if nothing below it needs it.
- `lib/oracle.ml`: `opcode_str` becomes `p.word`. `dump_dict` skips pre-filled natives. The value
  printer handles `Native`.
- `bin/main.ml`, `test/*.ml`: `Defaults.preload` in place of `Eval.preload_defaults`. Tests that
  build `NCore (Add, …)` by hand use the prim.
- `docs/architecture.md`: the module map gets `native.ml` and `defaults.ml` (docs step).

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** the frame-free reduction and the `Native` value in `test/test_eval.ml` (rule over
  a native: result, slot order, place operand, no frame pushed, collect slot, operand-sort mismatch
  RunError, `_exec`/TMacro/lexical-action RunErrors, `_typeof` 9). The arity BuildError in
  `test/test_build.ml`. The dump skip in `test/test_oracle.ml`. The refactor itself is guarded by
  the existing 515 unit tests and 150 corpus cases, which stay green with no case re-blessed
  except for a reviewed laziness change.
- **Smoke script:** —
- **Delegation:** delegated

## Implement packages

1. **Prim calling convention and `native.ml`** — replace `opcode` by `prim`, move every op into
   `native.ml` as a function over values, resolve `NCore` operands by sort, and register the parser
   table · ticket: `T-084` · files: `lib/types.ml`, `lib/eval.ml` (`eval_core` and everything it
   dispatches to), `lib/parse.ml` (`core_ops`, the nud arms building `NCore`), `lib/oracle.ml`
   (`opcode_str`), `lib/dune`, `test/*.ml` (hand-built `NCore` nodes, `opcode` references)
   - [ ] `opcode` and `numcast` are gone. `grep -n "eval_core\|seq_op\|eval_pattern" lib/eval.ml`
         finds no op semantics. Every op's `run` is in `lib/native.ml`.
   - [ ] `dune build` is clean with no warnings, and no wildcard arm is added on `value`/`node`.
   - [ ] `dune test` is green: 515 unit tests and 150/150 corpus. Any corpus case that changes is
         a `_while`/`_if` laziness case. It is reviewed and blessed in this package and named in
         the report with its diff. A change of any other kind is a defect, not a bless.
   - [ ] bubblesort n=200 on the ProScript load (`docs/dev.md`, perf) is measured before and after
         the package in one session, and both figures are in the report.
2. **Native values, frame-free rules, `defaults.ml`** — pre-fill the natives, accept them as rule
   bodies and reduce them without an activation, and move the dict defaults · ticket: `T-084` ·
   files: `lib/defaults.ml` (new), `lib/native.ml`, `lib/eval.ml` (`NRule` arm, `preload_defaults`,
   `type_id`, `sort_name`, `value_str`, `exec`'s arms), `lib/build.ml` (`build_rule`, `bol_string`),
   `lib/oracle.ml` (`dump_dict`), `bin/main.ml`, `test/test_eval.ml`, `test/test_build.ml`,
   `test/test_oracle.ml`
   - [ ] `_activate _rule 0 _pattern _word plus _bind a _bind b _end __ADD__` then `plus 2 3`
         yields 5, with no frame pushed during the reduction (asserted in a test).
   - [ ] A rule over `__STORE__` with a `_bindplace` target writes the key. With a `_bind` target
         it is a RunError. A slot-count mismatch is a BuildError at `_rule`.
   - [ ] `_exec __ADD__`, a native in a `_bindmacro` slot, and a native lexical action are
         RunErrors. `_typeof __ADD__` is 9.
   - [ ] `Defaults.preload` is the one preload, and `Eval.preload_defaults` is gone. The 44
         `__NAME__` keys exist after it. No `out.dict` changes.
   - [ ] `dune test` green, with the new tests listed in the report.

## Acceptance criteria

- [ ] A native macro value exists per δ-op under `__NAME__` and runs only as a rule body.
- [ ] A rule with a native body reduces without an activation (test), with its slot values in
      pattern order, each coerced by the native's operand sort.
- [ ] `lib/native.ml` holds every op's semantics and `lib/defaults.ml` the dict defaults. Both are
      in `docs/architecture.md`'s module map.
- [ ] The `opcode` type is gone and `T-075` is closed.
- [ ] Unit tests and corpus are green. Every changed corpus case is reviewed and blessed per
      package.
- [ ] bubblesort n=200 is not slower than before package 1, within noise, both builds measured in
      one session.
