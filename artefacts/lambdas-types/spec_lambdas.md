# Spec — Lambdas: functions as values

Date: 2026-12-10 · Status: done · Tickets: `T-050`, `T-114`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

A function exists only as a rule (ADR 0103, 0106): it can be called through `run`, never passed,
stored or returned. Higher-order code — `map`, callbacks, a function that builds a function — needs
a function as a value. A value has no arity at parse time, so applying one needs a delimited
argument list. Mixfix `define` patterns cannot take that role: a lambda is an ordinary function with
comma-separated arguments.

## Scope

- **In:** a kernel value form *lambda* (`_typeof` 10) with natives `__LAMBDA__` and `__APPLY__` and
  the prelude words `_lambda`, `_apply`, `_T_LAMBDA`; capture of the defining environment (closures);
  `_apply` also takes a macro (no arguments) and a native; ProScript's arrow literal
  `(A, B) => { … }`, the call `F(…)`, a trailing block `F(…) { … }` and `F { … }`; the parser fix that
  lets the first element of a separated `_rep` list be a full expression (`[1 + 1]`).
- **Out:** `define` stays as it is; libraries (`map`/`filter` appear only as tests and an example,
  `T-055`); user types (`T-061`); a lambda with parameters as a trailing block; a lambda as a slot
  sort (`_bindtype _T_LAMBDA`).

## Approach

The kernel gets one new value form, `Lam`, holding the parameter names, the body macro and the
environment it captured. `_apply F ARGS` binds the parameters in a fresh activation namespace in front
of that environment and runs the body like a rule body — the existing `Rule_body` activation, with its
base taken from the macro's site when it has one. Lambdas resolve lexically: the body sees its
parameters, then the namespaces in view where the literal was evaluated, then the dict. A namespace
is a GC'd record, so keeping one alive costs nothing; ADR 0104's accepted limit turns into the rule.

ProScript gets the JS arrow form. `(` stays one nud: a comma list `( a, b, … )` with an optional
`=> { BODY }` tail — with `=>` the items are the parameter names, without it the one item is a bracketed
expression. The call is a led `(` at 96, `x => { … }` a led `=>` at 96. Verified in scratch: every form parses, and the
three leds (`F(…)`, `F(…) { … }`, `F { … }`) leave the whole suite green.

Decisions 0196 (value form), 0197 (capture), 0198 (ProScript surface) in `sprint-decisions.md`.

## Behaviour delta

- **Values and types (machine):** id 10 is *lambda*: parameter names, a body macro and a captured
  environment. It is an ordinary value (storable, an element of a list, a result). Tag equality is
  identity. Its kernel form is `lambda(A, B)`; `_string`/`_print` show it so.
- **`_lambda PARAMS M`** (`__LAMBDA__`): PARAMS a list of names or one name — a name is a string or a
  place with an empty path, which names its key; M a macro. Yields a new lambda on every evaluation. It captures M's call site
  when M has one, else the environment `_lambda` runs in. A duplicate name, a non-name or a non-macro M
  is a RunError.
- **`_apply F ARGS`** (`__APPLY__`): ARGS a list.
  - F a lambda: the number of ARGS must equal its parameters (else RunError `_apply: lambda takes 2
    arguments, got 3`); a fresh namespace binds each parameter to its argument and the body activates
    as a rule body in front of the captured environment. Writes resolve innermost-out as everywhere: a
    parameter, then a captured local, then the dict. Two applications share nothing.
  - F a macro: ARGS must be empty; it activates as `_exec` does.
  - F a native: its operands are ARGS in order, met by its operand sorts; a variadic native or a wrong
    count is a RunError.
  - anything else: RunError `_apply: expected a lambda, macro or native, got a SORT`.
- **Activation (machine):** a rule-body activation runs in its slot namespace in front of the body's
  site, or the caller's environment when it has none (a rule's body has none, `_rule` drops it).
- **Namespaces (machine):** a lambda keeps every namespace of its captured environment alive; reading
  and writing them after their activation ended is defined (the place read-through rule is unchanged).
- **Parsing:** a slot followed by a terminal-led `_rep` parses at the loosest floor, as one followed by
  a terminal-led `_opt`. `_opt X _rep , X _end _end` lists take a full expression as first element.
- **ProScript:**
  - `( P1, P2, … ) => { BODY }` is a lambda, `() => { … }` one without parameters; the parameters are
    bare names; BODY runs in its own scope; `return V` leaves the lambda. `( X )` without `=>` is the
    bracketed expression as before; `()` without `=>`, or several items without `=>`, is a RunError.
  - `P => { BODY }` with one bare name P is `(P) => { BODY }` (led, prec 96).
  - `F(A, B)` applies F (led, prec 96: tighter than every keyword form, so `run g to f(1)` and
    `run make(1)` take the call into their last slot); `F()` with no argument; `F(…)(…)` chains.
    `F(A) { … }` passes the block as one more, last argument; `F { … }` is `F({ … })`. A block `{ … }`
    is a macro, so it is a function without parameters: `M()` runs it.
  - `run M` is `M()`: it applies M with no argument (`_apply M []`), for a macro, a lambda or a native;
    `run () => { … }` runs a lambda on the spot. `run NIL` is a RunError (it was a no-op).
    `run F with ( A, B, … )` is `F(A, B, …)`, the plain-text call.
  - `( … )` and `S[I]` are at 96 like the call: `( A, B ) => { … }(1, 2)` applies the lambda, and
    `run g to xs[0]` indexes inside the last slot (`T-114`).
  - Lambdas fit into `define` slots: `run each xs do x => { print x }` with
    `define each S do F = { for E in S do { F(E) } }` is a custom iterator without a rule.
  - `name = (…) => { … }` and `local name = (…) => { … }` define a function as a variable.
  - A `define` pattern in which `(` follows a parameter directly (`define A(B)`) reads as an
    application; patterns with a terminal before `(` (`define max(A, B)`, `define X plus(Y)`) are
    unaffected.
  - `print` shows a lambda as `lambda(A, B)`; `typeof` yields 10.

## Components

- `lib/types.ml` — `value` gains `Lam of lambda`, `lambda = { params : string list; lbody : macro }`;
  the captured environment rides in `lbody.site`. Every exhaustive match over `value` gains the case
  (`Native _` is the model: about 60 sites; a list of lambdas is element-tagged like one of natives).
- `lib/eval.ml` — `type_id` (10), `value_str`/`elem_str` (`lambda(A, B)`), `tag_equal` (physical),
  `activate`: `Rule_body act` takes `act :: site-or-caller-env`; a new `apply_value : value -> value list
  -> value` beside `activate`.
- `lib/native.ml` — `op_lambda` (`_lambda`, `__LAMBDA__`, operands `OValue OValue`), `op_apply` (`_apply`,
  `__APPLY__`, `OValue OValue`), both in `ops`.
- `lib/grammar.ml` — `next_is_term`: a `PRep` whose body is terminal-led counts as a terminal, like a
  terminal-led `POpt`.
- `kernel/prelude.prs` — `_T_LAMBDA 10`; rules `_lambda A B` → `__LAMBDA__`, `_apply A B` → `__APPLY__`.
- `examples/proscript.prs` — the `(` nud replaced by the comma list with the optional `=>` tail (slots
  `_ITEMS`/`_BODY`, `_`-prefixed since a captured env shows them); the led `P => { … }` and the three
  call leds at 96; `run M` over `_apply`; the lambda
  body wrapped `_catching RETURN_TAG`; `lambda` in the operator table of `docs/behaviour/proscript.md`
  follows at close.
- `examples/lambdas.prs` — new example: `map` over a list with a lambda, a function returning a lambda
  (an adder), a counter closure, a trailing block, the `each` iterator built with `define`; its output pinned in `test/protos/examples.prs`.

## Strategy

- **Testing:** light-tdd · **e2e:** no
- **Test scope:** the lambda value and `_apply` (all three callee kinds, arity errors, capture and write
  through a captured local, no sharing between applications, recursion through a stored lambda); the
  `next_is_term` fix; ProScript arrow, grouping, calls, trailing block, `return`, the `define A(B)`
  limit's neighbours still working. Files: `test/unit/test_grammar.ml` (slot precedence),
  `test/protos/kernel.prs` (the lambda value and `_apply`),
  `test/protos/proscript-fn.prs` (the ProScript forms), `test/protos/proscript-expr.prs` (`[1 + 1]`,
  `(x + 1) * 2`), `test/protos/examples.prs` (the new example).
- **Smoke script:** —
- **Delegation:** inline
- **e2e test case:** —

## Implement packages

1. **Kernel lambda value and apply** — `Lam`, `__LAMBDA__`, `__APPLY__`, the site-based rule-body
   activation, printing and equality, `_T_LAMBDA`/`_lambda`/`_apply` in the prelude, the `next_is_term`
   fix · ticket: `T-050` · files: `lib/types.ml`, `lib/eval.ml` (`type_id`, `value_str`, `tag_equal`,
   `activate`), `lib/native.ml` (`ops`), `lib/grammar.ml` (`next_is_term`), `kernel/prelude.prs`.
   Core tests first: `test_grammar.ml` (rep anchor), `kernel.prs` (apply on lambda/macro/native, arity,
   capture, a returned lambda).
   - [x] `_typeof _lambda _list _word X _macro X _end` is 10 and prints as `lambda(X)`
   - [x] `_apply` runs a lambda, a macro and a native; arity and kind errors are RunErrors with the
     messages above
   - [x] a lambda returned from a scoped macro reads and writes that macro's local after it ended
   - [x] `[ 1 + 1 ]` under a rule shaped like ProScript's list parses
   - [x] full suite green, bubblesort n=200 ≤ 0.184 s
2. **ProScript lambdas and the example** — the arrow literal, the call leds, `return` in a lambda, the
   example program, `run` over `_apply` · ticket: `T-050` · files: `examples/proscript.prs` (the `(` rule, the function
   section), `examples/lambdas.prs`, `test/protos/proscript-fn.prs`, `test/protos/proscript-expr.prs`,
   `test/protos/examples.prs`. Core tests first in `proscript-fn.prs`: arrow, `F()`, chaining,
   trailing block, `F { … }`, `x => { … }`, `run` of a lambda and a native, a call and an arrow in
   the last slot of a `define` call, `return`, closure counter, `map`.
   - [x] a ProScript `map(xs, (X) => { X * 2 })` yields the doubled list
   - [x] `adder = (N) => { (X) => { X + N } }` then `adder(3)(4)` yields 7
   - [x] `(x + 1) * 2`, `print (x)`, `[1 + 1]` behave as before or are fixed
   - [x] `examples/lambdas.prs` runs and its output is pinned
   - [ ] full suite green, bubblesort n=200 ≤ 0.184 s

## Acceptance criteria

- [x] A `map` written in ProScript applies a lambda to every element of a list.
- [x] A function returns a lambda that is applied afterwards and sees the function's parameter.
- [x] `_apply` covers lambdas, macros and natives; wrong arity or kind is a RunError.
- [x] `return` inside a lambda leaves the lambda, not the function around it.
- [x] `x => { … }` is a one-parameter lambda; `run M` and `M()` do the same.
- [x] `run each xs do x => { … }` iterates with a `define`d `each`.
- [x] `name { … }`, `name(…) { … }` and `name({ … })` pass a block; every existing ProScript form parses
  as before.
- [x] `[1 + 1]` parses.
- [ ] Full `dune test --force` green; bubblesort n=200 not slower than 0.184 s.
