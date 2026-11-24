# Spec — Constant operands

Date: 2026-11-24 · Status: done · Tickets: `T-088`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

A native-bodied prelude rule maps its slots 1:1 onto its native's operands (ADR 0161), so every
surface variant of an op needs a native of its own (`__SCOPE__`/`__CATCHING__`,
`__RULE__`/`__RULERIGHT__`, `__LEXRULE__`/`__LEXSPLIT__`/`__LEXSKIP__`). A native with some operands
fixed to constants lets one native per family serve all its words, the spelling moves into
`kernel/prelude.prs`, and `_parse` can split by purpose. The same form serves `T-089`'s bootstrap
lines (`_bindbody X` = `__BINDIN__ NIL X`, ADR 0174). Decided in ADR 0175.

## Scope

- **In:** `_fix N I V`; one native per family (scope, rule, lexical rule); `_parse` split into
  `_match`/`_parse` over one `__PARSE__`; the int mode keys in the prelude; examples, corpus,
  unit tests and `konzept.md` §1.4 follow.
- **Out:** `__bootstrap__` and `__BINDIN__` (`T-089`); slot words (`T-080`); `_fix` over a place
  constant (V is always a value).

## Approach

`_fix` is partial application on values: it derives a new `prim` whose `operands` drop position I
and whose `run` inserts V there before calling the base. A prelude rule names the derived native
as its body exactly like a plain one, so `Build.build_rule`'s operand-count check and `eval_node`'s
fast path for plain raw slots apply unchanged: no activation. Modes are ints stored under
`_`-keys right after the first `_store` line, the way `_OP_PREC` is; `_fix` takes V as a value, so
the key derefs to the int when the line runs.

## Behaviour delta

- **`_fix N I V`** — N a native taking a fixed operand list, I an int with 0 ≤ I < N's operand
  count, V any value. Yields a native taking N's operands without position I; running it runs N
  with V at position I. **A fixed operand bypasses operand coercion**: V reaches `run` as `_fix`
  resolved it (one deref, `OValue`). Anything else for N or I is a RunError naming `_fix`. A fixed
  native's dump form is `native <base> <I>=<V>` (V in dump form), e.g. `native __SCOPE__ 0=nil`;
  nested fixes stack (`native __LEXRULE__ 0=2 1=nil`, I relative to the operand list at that
  step). Two natives are equal when word and name are.
- **`__SCOPE__ K M`** — K `OPlace`, M `OValue`. A fixed Nil K yields M scoped (today's `_scope`);
  a place K yields M catching at K (today's `_catching`). Prelude: `_scope M` = `_fix __SCOPE__ 0
  __NIL__`, `_catching K M` = `__SCOPE__`. A Nil K only ever arrives fixed: `_catching` coerces its
  K to a place (a raw `NIL` is the key `NIL`, as before).
- **`__RULE__ ASSOC PREC PAT M`** — ASSOC `_ASSOC_LEFT` 0 / `_ASSOC_RIGHT` 1, else RunError.
  `_rule` = `_fix __RULE__ 0 _ASSOC_LEFT`, `_ruleright` = `_fix __RULE__ 0 _ASSOC_RIGHT`. The parser
  words `__rule__`/`__ruleright__` run the same family through prims derived in OCaml (no dict
  name), until `T-089` removes them.
- **`__LEXRULE__ KIND PAT M`** — KIND `_LEX_CHUNK` 0 / `_LEX_SPLIT` 1 / `_LEX_SKIP` 2, else
  RunError; KIND skip with a non-Nil M is a RunError. `_lexrule` = `_fix __LEXRULE__ 0 _LEX_CHUNK`,
  `_lexsplit` = `… _LEX_SPLIT`, `_lexskip P` = `_fix (_fix __LEXRULE__ 0 _LEX_SKIP) 1 __NIL__`.
- **`__PARSE__ MODE R S`** — MODE `_PARSE_LEX` 0 / `_PARSE_GRAMMAR` 1, else RunError.
  `_match L S` (= `… 0 _PARSE_LEX`): L must be a lexical rule, today's lexical branch of `_parse`.
  `_parse G S` (= `… 0 _PARSE_GRAMMAR`): G must be a syntax rule or a list, today's grammar branch.
  The wrong kind is a RunError naming the surface word (`_match: expected a lexical rule, got a
  rule`, `_parse: expected a grammar, got a lexical rule`).
- **Natives: 44** — `__CATCHING__`, `__RULERIGHT__`, `__LEXSPLIT__`, `__LEXSKIP__` go, `__FIX__`
  comes. Every surface word keeps one prelude rule; `_match` is new.
- Every other observable behaviour is unchanged, error messages included: a family native names
  the surface word its mode stands for (`_scope:` / `_catching:`), or the joined words as today.

## Components

- `lib/native.ml`
  - `fix : ?word:string -> ?name:string -> prim -> int -> value -> prim` — the derivation; default
    word = base word, default name = `"<base name> <I>=<value_str V>"`. Base with
    `operands = None` or I out of range → RunError. Used by `op_fix` and by the parser prims.
  - `op_fix` — `op3 "_fix" (OValue, OValue, OValue)`, name `__FIX__`.
  - `op_scope` (2 operands, family) replaces `op_scope`/`op_catching`.
  - `op_rule` (4 operands, family, name `__RULE__`) in `ops`; `syntax` holds
    `fix ~word:"_rule" ~name:"" op_rule 0 (Val (Int 0))` and the `_ruleright` twin.
  - `op_lexrule` (3 operands, family) replaces `op_lexrule`/`op_lexsplit`/`op_lexskip`.
  - `op_parse` (3 operands) with the mode check.
- `lib/eval.ml` — `Native` equality compares word and name; dump form uses the name (already).
- `kernel/prelude.prs` — the mode `_store`s after line 2; the rule lines above; a `_fix` rule
  before the first line that uses `_fix`; a `_match` line.
- `examples/numbers.prs:149`, `examples/proscript.prs:465` (+ its comment at 449) → `_match`;
  any other `_parse` over a lexical rule in `examples/`, `docs/`, `test/`.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `_fix` (derivation, nested fixes, range/sort RunErrors, dump form, equality, a
  fixed body keeps the no-activation path); each family over its fixed and unfixed words
  (`_scope`/`_catching`, `_rule`/`_ruleright`, the three lexical words, bad mode RunErrors);
  `_match`/`_parse` including the wrong-kind RunErrors; the natives count (44) and the prelude
  coverage test — extend `test/test_eval.ml` (`t_preload_fills_the_natives`,
  `t_prelude_rule_per_native` rewritten as: every prelude nud rule with a native body binds one
  slot per operand of that body, every named native is the body or the base of a body of ≥1
  rule), `test/test_oracle.ml` for the word names; corpus reviewed case by case and blessed per
  package.
- **Smoke script:** —
- **Delegation:** inline

## Implement packages

1. **`_fix` and the three families** — `fix`, `op_fix`, family `__SCOPE__`/`__RULE__`/`__LEXRULE__`,
  parser prims for `__rule__`/`__ruleright__`, native equality, prelude lines and mode keys, tests
  · ticket: `T-088` · files: `lib/native.ml`, `lib/eval.ml` (equality), `kernel/prelude.prs`,
  `test/test_eval.ml`, `test/test_oracle.ml`
   - [x] `Native.all` has 44 named natives; the four sibling natives are gone, `__FIX__` exists
   - [x] `_scope`, `_catching`, `_rule`, `_ruleright`, `_lexrule`, `_lexsplit`, `_lexskip` behave as
     before; `dune test` green with every corpus change reviewed and blessed
   - [x] `_fix` tests cover derivation, nesting, RunErrors, dump form, equality, no activation
2. **`_match` / `_parse` split** — `__PARSE__ MODE R S`, `_match` and `_parse` prelude lines, call
  sites in examples, corpus and tests · ticket: `T-088` · files: `lib/native.ml` (`op_parse`),
  `kernel/prelude.prs`, `examples/numbers.prs`, `examples/proscript.prs`, `corpus/parse-op`,
  `corpus/regex-anchors-till`, `corpus/regex-notation`, `test/`
   - [x] `_match` over a lexical rule and `_parse` over a rule or list yield what `_parse` yielded;
     the wrong kind is the named RunError
   - [x] no `_parse` over a lexical rule remains in `examples/`, `corpus/`, `test/`, `docs/`
   - [x] `dune test` green, corpus changes reviewed case by case and blessed

## Acceptance criteria

- [x] 44 natives
- [ ] `konzept.md` §1.4 lists them completely, with `_fix` and `_match` — folded in at `close-sprint`
- [x] Each family is one native; its surface words are prelude rules, constant operands spelled
  with `_fix` and the `_`-mode keys
- [x] A fixed native as a rule body runs without an activation
- [x] `_match`/`_parse` split by rule kind, wrong kind a RunError
- [x] Unit tests and corpus green; every corpus change reviewed case by case
