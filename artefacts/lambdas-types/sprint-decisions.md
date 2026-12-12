# Decisions — sprint lambdas-types

<!-- Template: ~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md -->

## 0193 — `lambdas-types` runs before `compiled-bodies`; `T-061` is settled only

- **Ticket:** none — settled in the sprint planning; amends the backlog roadmap

The roadmap put `compiled-bodies` (`T-077`, `T-103`) as sprint 11 and `lambdas-types` (`T-050`,
`T-061`) as 12. After `0.1.0` the open gaps programs hit are expressive ones: no function as a value,
no `continue`, no ProScript surface for lexical rules or for a grammar a program assembles without
activating it. Speed is no blocker for any current program.

Decided: sprint 12 runs first and also takes `T-110`, `T-111`, `T-112` (the surface gaps) and
`T-095`, `T-099` (the output and concatenation path that `T-061`'s per-type `_string` question
stands on). `T-061` ends as a decision with its build tickets filed in `backlog.md`; building user
types in the same sprint as lambdas would make it too wide, and the type design should stand on
lambdas as built. Whether lambdas are a kernel value form or built from macros in a layer, and how
they capture, stays with `T-050`'s spec.

Consequences: `compiled-bodies` stays next in line; its measurement then includes lambdas and the
new natives.

## 0194 — Concatenation is a mode of one sequence native `__SEQ__`

- **Ticket:** `T-095` · refines 0175, 0181

Measured first: printing a 200-int list 50 times took 0.25 s with coreutils' `_each`-over-`_append`
`_cat`, 0.13 s with a native one; the ProScript load fell 0.095 → 0.085 s, bubblesort n=200
0.189 → 0.185 s. `_cat` sits on every list `_print`, so it goes native (ADR 0156).

Options: a new `__CAT__` beside `__APPEND__` (one more native); `_append` concatenating when B is a
sequence (no new word, but `_append` of a string onto a list of strings becomes ambiguous — coreutils
does exactly that); `_append` built in Protos from `_cat` (impossible without a singleton op, and an extra
activation on the hottest path).

Decided: `__APPEND__` becomes the family `__SEQ__ MODE A B`, modes `_SEQ_ELEM` (B as one element) and
`_SEQ_ALL` (B's elements, coerced to A's element type) behind prelude keys; `_append` and `_cat` are
`_fix` rules over it in the prelude. coreutils' Protos `_cat` goes, callers unchanged.

Consequences: natives +0; `_cat` is a prelude word, available without coreutils.

## 0195 — Output and input are one native each; capturing output moves to the test framework

- **Ticket:** `T-099` · applies 0175, amends 0181, 0183

Output was split by destination over `__PRINT__` and `__WRITE__`, input over `__INPUT__` and
`__READ__`; coreutils' `_print` shadows the kernel's and reached it only as the private alias
`_CU_EMIT`. `__OUTPUT__` swapped the kernel's print hook while a macro ran, a kernel feature only the test
suite uses.

Options for capture: keep `__OUTPUT__` as its own native (a scope, not a destination); move it into
Protos over a general append-to-key target; drop it and compare output outside the process (breaks the
self-checking tests of 0183).

Decided: `__EMIT__ MODE V T` — `_EMIT_OUT` streams to stdout for T NIL and appends to the string at the
key T spells for a string; `_EMIT_FILE` writes the whole file at path T. Every target gets the stream's
text, so `_write` of a non-string writes its kernel form. Prelude: `_emit V T` and `_write V P` are `_fix`
rules, the sink key `_SINK` (NIL) names where `_print V` = `_emit V _SINK` goes; coreutils' `_print` and
the REPL send through `_emit … _SINK`, `_CU_EMIT` goes. `__OUTPUT__` goes: `_output M` is a rule of
`kernel/test.prs` that points `_SINK` at a buffer key per nesting depth, runs M under `_catch ERROR`,
restores the sink and throws a caught error on. A place cannot be the target, since an operand reads a
place through; hence the key name and the mode. `__READ__ SRC` yields the next stdin line for SRC NIL and
the whole file for a path; `_input` is its `_fix`.

Consequences: natives −3; `_print` is a macro rule, one activation more per print; a throw to a tag
other than `ERROR` escaping a captured macro leaves the sink redirected.

## 0196 — A lambda is a kernel value form; one native applies lambdas, macros and natives

- **Ticket:** `T-050` · refines 0106, 0161

A function could only be a rule. A value needs a form the kernel can apply with a parameter list,
and `T-061` will build user types beside it.

Options: a value built in Protos from existing forms (a list `[params, macro]` is a sequence to
`_typeof`, `==` and `_print`; a macro reading an argument key leaks names); a macro with an optional
parameter list (one id for two contracts, `_exec` of a macro with parameters needs a rule); a new value
form.

Decided: `Lam` is value form id 10 (`_T_LAMBDA`): parameter names, a body macro, a captured environment.
`__LAMBDA__ PARAMS M` builds one, `__APPLY__ F ARGS` applies it — and also runs a macro with no arguments
and a native with its operands, so a block and a kernel op are functions too. Prelude words `_lambda`,
`_apply`. A rule-body activation runs in front of its body's site when it has one, which is how a lambda
runs; a rule's own body has none.

Consequences: natives +2; every exhaustive match over `value` gains a case; a lambda is no slot sort.

## 0197 — A lambda captures the environment it was made in

- **Ticket:** `T-050` · amends 0104

ADR 0104 accepted that a macro's site may outlive its activation. A lambda that sees only its
parameters makes a returned function useless (an adder cannot keep its addend); one that resolves in its
caller's environment makes `map`'s locals visible to the callback.

Decided: a lambda captures its body's call site, else the environment `_lambda` runs in; it resolves its
parameters, then that environment, then the dict, and keeps those namespaces alive. Writes go to a
captured local, so a counter closure works.

Consequences: lexical lookup for lambdas beside the dynamic lookup of stored macros; the ADR 0104 limit
becomes defined behaviour; a namespace lives while a lambda holds it (a GC'd record, no cost).

## 0198 — ProScript writes lambdas as `(A, B) => { … }` and applies them as `F(…)`

- **Ticket:** `T-050` · refines 0106

Mixfix `define` patterns cannot take a value as their head. `{ X Y -> … }` is not LL(1) — a block and a
parameter list both start with a word after `{` — and `{ |X| … }` collides with the led `|`.

Decided: the JS arrow form. `(` stays one nud: `( a, b, … )` with an optional `=> { BODY }`; with `=>`
the items are parameter names, without it the one item is a bracketed expression; `x => { … }` is the
one-parameter form. A function is a variable: `name = (…) => { … }`. `F(…)` and `=>` are leds at 96,
tighter than every keyword form, so a call fits the last slot of a `define` call, and the `(` nud and
`S[I]` (`T-114`) join them at 96; `run M` is `M()`, `run F with (A, B)` the plain-text call.
A keyword instead of `=>` was weighed: one between `)` and `{` collides with `do`/`then` (`while (x) do`),
`in` would mean both loop and lambda and block a later membership test; `fn` in front fits but adds a
word. A block after the call is one more argument
(`F(a) { … }`), `F { … }` is `F({ … })`; a block is a function without parameters. The lambda body is a
catching scope, so `return` leaves the lambda. `define` is unchanged.

Consequences: `define A(B)` — a `(` right after a parameter — reads as an application; a lambda with
parameters cannot be a trailing block; `run NIL` becomes a RunError; `with` after a `run` operand is the call's.

## 0199 — A ruleset is on or off, `_set` follows it; a grammar is an off ruleset

- **Ticket:** `T-112` · `T-111` · extends the ruleset manager

`_set` activated every rule it filed. A grammar for `_bindin` was therefore an `_append` chain of core
constructors (`_EB_G`, `_RX_G`, brainfck's `BF_G`), and a ruleset meant to hold for a while was loaded and
unloaded. Both are the same thing: a ruleset written once, then read through `_bindin` or turned on and off.
Weighed and dropped: a separate grammar store (two concepts, two namespaces); a `_set` that never
activates (every language file and top-level program uses its rules line by line); a bracket word pair
`_grammar` … `_endgrammar` beside `_ruleset` (a second way to make a ruleset current).

Decided: a ruleset is on or off, and `_set` files in the current ruleset, activating only when it is on.
`_activate H` and `_deactivate H` on a handle toggle a whole ruleset (ProScript `activate`/`deactivate`);
`_deactivate` of a missing ruleset creates it off, owned by the current ruleset, so a module's grammars go
with the module. `_ruleset` yields the handle it leaves, which makes any section a bracket, and
`_rules H` hands a ruleset to `_bindin` (NIL when missing). ProScript's `ruleset NAME with { … }` is that
bracket, creating a missing ruleset off. ProScript writes lexical rules as `rule token|split|skip` —
terminals after `rule`, so no word is reserved — and EBNF writes a `_bindin` slot as `in G X`.

Consequences: the notation grammars `ebnf` and `regex` are rulesets; brainfck toggles its takeover
ruleset instead of loading and unloading it; the filing macro is swapped on state changes, so `_set` pays
nothing per call; an error unwinding through a `ruleset` block does not switch back.

## 0200 — ProScript lambdas start with the keyword `fun`

- **Ticket:** `T-124` · supersedes the lambda syntax of 0198

`add = (a, b) => { a + b }` reads badly aloud, the arrow sits visually close to `>=`/`<=`, and until the
`=>` a reader cannot tell a bracket from a parameter list. ProScript already says most things with words
(`do`, `then`, `in`, `of`, `with`), and a program that prefers the arrow can bring it back with one rule.
Weighed: keep `=>`; an infix word `(a, b) on { … }` (still clear only at the word, `on` reads like an event
handler and is a likely name); a prefix keyword. For the word: `fn` and `func` are abbreviations ProScript
has none of, `function` is too long, `lambda` long and technical.

Decided: a prefix keyword `fun` — short, a spoken word, Kotlin's. `fun (A, B) { … }` takes a parameter
list, `fun x { … }` one bare parameter, `fun () { … }` none. Calls, `run F with (…)` and the trailing block
are unchanged.

Consequences: `fun` is reserved, so it can be no key and no word of a `define` shape; `( X )` is a bracket
rule of its own again; `=>` has no meaning in ProScript.

## 0201 — User types get a sprint of their own, decided and built

- **Ticket:** `T-061` — settled in a re-plan after row 5; amends 0193

0193 put `T-061` on this board as a decision only, its build tickets filed for later. With lambdas,
lexical forms and rulesets shipped and the examples reworked, the sprint's scope is done; settling the
type design here and building it elsewhere would split one piece of work over two sprints and let
the decision go stale before anyone builds on it.

Decided: `T-061` leaves this board for a sprint of its own that decides and builds user types —
types, structs, objects and how they meet `_typeof`, `_bindtype`, `==` and `_string` — on top of
lambdas as built here. It goes back to the backlog until that sprint's `open-sprint` pulls it.

