# Spec — ProScript `return` over `_catching`

Date: 2026-11-23 · Status: done · Tickets: `T-086`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

A `define`d function can leave early only through a flag and a nested `if`. ADR 0154 puts
`return` in ProScript over a fresh tag per activation. ADR 0167 deferred it: `define` cannot wrap
its body in a `_catch`. A wrapper as the rule body cannot reach the function's body at run time,
because a rule body runs in `Act :: caller env` and `_rule` drops the body's site. Even if it could,
the body would have no self-sight (ADR 0113), so recursion would break. The kernel needs a way to
make a rule's own body a catch target.

## Scope

- **In:** a kernel op `_catching K M`; ProScript `return V`, bare `return`, and `define` built
  over `_catching`; unit tests and two corpus cases.
- **Out:** moving `break` onto `_catching` (its tag lives in the caller's scope, not the loop's).
  Lexical rule bodies, rejected after a measurement (corpus 54/150, see ADR 0172). A recapture op.

## Approach

`_catching K M` yields a copy of macro M that is a catch target on every activation, the way
`_scope M` yields a scoped copy. The flag rides on the macro, so `build_rule`'s private self-sight
copy keeps it and recursion works with no wrapper. Each activation opens a fresh scope, declares K
in it holding a fresh kernel tag, and runs the body under a catch of that tag: a `_throw` to it
ends the activation with the payload as its result. When the activation ends, the tag leaves the
catch list, so a later throw to it is the existing RunError "no matching _catch is running".

ProScript: `define` builds `_rule 95 … _catching RETURN_TAG BODY` instead of `_scope BODY`.
`return V` throws V to `RETURN_TAG`, bare `return` throws `NIL`. `RETURN_TAG = NIL` at top level,
so a `return` outside any function is that RunError too. Blocks written in a function are stamped
with the function's env when they bind to a sorted slot (ADR 0104), so a block passed to another
function finds its own function's `RETURN_TAG`.

## Behaviour delta

Against the sprint's Behaviour context, §6.2/§6.3 and §3 (functions):

- **`_catching K M`** yields M as a catching macro. Every activation of it opens a fresh scope,
  declares K there holding a fresh tag, and activates the body. A `_throw T V` whose T equals that
  tag, while the activation runs, ends it with V as its result. A catching macro is scoped; `_scope`
  on it leaves it catching. K is a bare key; M must be a macro.
- **Fresh tags** are the strings `"catch#1"`, `"catch#2"`, … from one kernel counter, reset with
  the interpreter. A string never equals ProScript's integer `break` tags.
- **ProScript `return V`** leaves the innermost running `define`d function with V; **bare
  `return`** leaves it with `NIL`. A recursive call's `return` leaves only its own activation.
- **A block returns from the function it was written in**, also when another function runs it.
- **A `return` with no live target** (outside every function, or from a sited block run after its
  function ended) is a RunError at the `return`.

## Components

- `lib/types.ml` — `macro.scoped : bool` becomes `scope : scope_kind` with
  `type scope_kind = Unscoped | Scoped | Catching of string` (the key K). Exhaustive at every use.
- `lib/eval.ml` — `activate`: a `Scoped`/`Catching` macro opens a fresh `Scope`; `Catching k`
  also declares k in it with `fresh_catch_tag ()`, pushes the tag on `catching`, and turns a
  matching `Thrown` into the activation's result after popping its frame and closing its scope.
  `fresh_catch_tag : unit -> value` and its counter, reset in `reset`.
- `lib/native.ml` — prim `_catching` (`OPlace`, `OValue`): bare key, macro, else RunError.
  `_scope` keeps a `Catching` macro as it is.
- `lib/build.ml` — the macro constructor takes `scope = Unscoped`.
- `kernel/prelude.prs` — `_catching` as a rule over `__CATCHING__`.
- `examples/proscript.prs` — `RETURN_TAG = NIL`, the two `return` rules, `DEFINE_M` over
  `_catching RETURN_TAG BODY`.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `_catching` in `test/test_eval.ml` (yield, early throw, fresh tag per activation
  under recursion, dead tag, self-sight kept through `_rule`, `_scope` on a catching macro, operand
  errors). ProScript `return` through new corpus cases `fn-return` and `return-dead-tag`.
- **Smoke script:** —
- **Delegation:** inline

## Implement packages

1. **Kernel `_catching`** — the flag, the activation, the prim and its prelude rule · ticket:
   `T-086` · files: `lib/types.ml` (`macro`), `lib/eval.ml` (`activate`, `reset`), `lib/native.ml`
   (`op_scope`, new `op_catching`), `lib/build.ml` (macro constructor), `kernel/prelude.prs`,
   `test/test_eval.ml`
   - [x] `_exec _catching K _macro _throw K 7 _print 1 _end` yields 7 and prints nothing
   - [x] a recursive rule over a `_catching` body returns from each level separately
   - [x] a throw to a tag captured from an ended activation is a RunError
   - [x] unit suite green; corpus blessed for grammar-version weather only (a new prelude rule)
2. **ProScript `return`** — `return` rules and `define` over `_catching`, two corpus cases ·
   ticket: `T-086` · files: `examples/proscript.prs` (`break` section, `DEFINE_M`), new
   `corpus/fn-return/`, `corpus/return-dead-tag/`
   - [x] `fn-return`: early return from a nested `if` and from a loop, a bare `return`, a recursive
     function, a block passed to another function that returns from its own
   - [x] `return-dead-tag`: a block kept in a list and run after its function ended → RunError
   - [x] every existing corpus case passes; changed `out.dict` files reviewed, no `out.trace` moved

## Acceptance criteria

- [x] `_catching K M` behaves as in the Behaviour delta (package 1 tests)
- [x] `return V` and bare `return` leave the innermost `define`d function; recursion works
- [x] a block returns from the function it was written in, wherever it runs
- [x] a `return` with no live target is a RunError
- [x] `break` inside a function inside a loop still leaves the loop, `return` inside a loop leaves
  the function
- [x] full suite green; bubblesort not measurably slower than before the run
