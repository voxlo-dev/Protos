# Decisions — sprint activation-scope

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0101 — Activation namespaces, `_scope`/`_local`, write-through, call-site code (T-030)

**Forces.** Measured on `main` `7c5709b`: nested `while` runs its outer loop once, nested `for`
dies, a recursive factorial returns 16 for 5!. Most clobbered keys are body scratch, not slots,
so "slots local" alone fixes nothing. Every user-visible write goes through a rule body (`=` is
`_store _get VAR VAL`), so "everything a body writes is local" loses the user's writes. Code
delivered through a slot (`ITBODY`, `OPD`, `EVAL_M`) is call-site code running inside another
rule's activation.

**Decided.** (1) Every rule activation holds its slots in its own namespace: automatic, no syntax,
and nothing else is written there. (2) `_scope … _end` opens a scope, and `_local K v` declares
`K` in the innermost *scope*, skipping activation namespaces, so a rule over `_local` declares
for its caller. (3) Reads and `_store` resolve innermost-out over scopes and activation
namespaces, ending in the dict. A write lands where the key already lives, else in the dict.
(4) A macro bound through a `macro`/`defer`/`body` slot remembers the call site's namespace, and
running it runs there. Everything else resolves dynamically, so a named helper (`WHILE_M`) runs
in the activation that calls it. Konzept §1.1 ("frames carry no local variables") and §5.4 are
rewritten accordingly.

**Why over the alternatives.** A `_scope` in the body opens after the slots are bound, so it
cannot protect them. `_bindscoped` would mean the activation opens a namespace before binding,
which is (1) with an opt-in that every forgetful rule pays for. No slot needs to be global.
Python-style write-local breaks `=`. Full lexical closures cut a rule body off from its caller's
namespace, so `=` could not write a function's local. Without (4), slot code sees a rule's
internals and a `local` in a loop body lands in `for`'s scope.

**Why `_local K v` is the one declaration.** A declaration cannot be avoided: recursion and
nesting need *shadowing*, and write-through only finds a key, it never hides one. "A new key is
created local" fails at the second recursive call, which finds the first call's `N_SAVE` and
writes through it. `_global` (default local, mark the outer write) puts the mark on the common
case. With every block a scope (0102), `n = n + 1` in a loop body would make a fresh local each
round, and `for`'s loop variable would stay inside `for`. A bare `_declare K` is `_local K NIL`.
The combined form evaluates `v` before it declares, so `_local X _add X 1` reads the outer `X`
(the rule of ADR 0090), and it mirrors `_store` in arity, `_get` target and result. `_scope`
stays explicit rather than "every macro activation except a rule body is a scope". That
alternative saves the keyword but needs a rule-body exception, and it lets a `local` in an
inline rule body leak into the caller.

**Accepted limit.** A computed key (`_store _get VAR …`) resolves from the activation, so a user
key spelled like the rule's own slot name hits that slot. This is the case today already;
places (`T-014`) are the proper fix.

## 0102 — Every ProScript block is a scope; `local` declares (T-031)

**Forces.** With 0101 the core has scopes, and a program needs a way to use them. Write-through
means a scope only changes the meaning of *declared* names.

**Decided.** ProScript's `{ … }` runs its body inside `_scope`. A `local x = v` rule declares
over `_local`. An undeclared write keeps going outward, so `if c then { y = 1 }` still sets the
outer `y`, while a `local` dies with its block, like `let` in JS. ProScript's own rules use
`local` for their scratch, and the workarounds 0101 makes unnecessary go: `RUNIF`, `TEMP`,
`for` driving `_whilenot0` instead of `while`, and `docs/proscript.md`'s nesting table.

**Why over the alternatives.** Scopes only in function bodies would leave rule helpers such as
`FOR_M` needing an explicit `_scope`, and loop bodies without block locals. Making every block
a scope is uniform and costs one scope per block run.

**Accepted limit.** `local x = v` cannot be one rule: the `key` slot before the terminal `=`
swallows `x = v` as an assignment (`T-048`). ProScript's `local x` declares `x` as `NIL` and the
ordinary `=` writes through into it, so the declaration precedes the evaluation and
`local X = X + 1` does not read the outer `X`. The core's `_local K v` keeps the value-first order.

## 0103 — A function is a rule (T-032)

**Forces.** A rule activation already has what a function needs: a namespace (0101), parameters
bound by name (its slots), and a result (ADR 0073/0087). The obstacle is recursion: a `{ … }`
body is parsed eagerly under the grammar frozen at its definition (ADR 0080), before the
function's rule exists.

**Decided.** A ProScript function definition installs a rule whose pattern is the call syntax and
whose slots are the parameters. The definer takes the body raw and parses it only after the rule
is installed, the way `ebnf.prs` parses its scope, so the body can call the function itself.

**Why over the alternatives.** A function as a macro value with parameter names needs a new value
form and a call mechanism beside slot binding. That buys passing functions around, which no
program asks for yet. A forward declaration would put the recursion problem on the user.

## 0104 — A slot-bound macro keeps its first site; storing it forgets the site (T-030, refines 0101)

**Forces.** ADR 0101 (4) has a macro that is bound through a `macro`/`defer`/`body` slot
remember "the call site". ProScript passes code on: `while` binds `EVAL_M` as `defer`, and then
`WHILE_M` runs it through `run`'s `macro` slot. The block rule `{` binds it once before that. If
the site were taken at every bind, code passed on through `run` would run inside the helper rule
and see its slots, which is the leak point (4) exists to prevent. If the first site were kept
for good, `WHILE_M = { … }` would carry a top-level site, and `while` would run it there, where
its own slots `EVAL_M`/`WBODY_M` are not visible.

**Decided.** A macro bound through such a slot gets the current env as its site only if it has
none yet. `_store`, `_local` and `_rule` remove the site: a stored macro is a named helper and
runs dynamically, and a rule body runs in its activation.

**Why over the alternatives.** A new site at every bind is simpler, but it lets slot code see
the slots of the helper that passed it on. A site tied to the slot entry rather than the value
loses the site as soon as the value is read and passed on.

**Accepted limit.** A site that leaves its activation, in a rule result returned past it, still
refers to that namespace. No program does this yet.

## 0105 — `_scope M` makes a scoped macro value (T-030/T-031, amends 0101 point 2)

**Forces.** ADR 0102 makes every ProScript `{ … }` a scope, `FOR_M` used as a rule body
included. The `{` rule only has the block as a macro value (the parser's `body` wrapper), so a
statement `_scope … _end` written around units cannot make that value a scope.

**Decided.** `_scope M` yields a copy of macro `M` that is marked scoped and keeps `M`'s site.
Each activation of the copy, as rule body, site code or plain `_exec`, first opens a fresh scope.
The explicit statement form is `_exec _scope _macro … _end`. `_local K v` is unchanged, and with
no scope open it writes into the dict.

**Why over the alternatives.** The ADR's statement form leaves blocks without a way to become
scopes. An implicit scope for every run of site code would leave `FOR_M` as a rule body
unscoped, and it is the implicit rule 0101 rejected.

## 0106 — ProScript stays keyword-led; a function is a mixfix `define`, called through `run` (T-032, refines 0103)

**Forces.** ProScript's long-term syntax had two directions. One is keyword-led prose (`if … then`,
`while … do`). The other is ML-style: `f x y = …`, with no keyword, implicit evaluation of stored
code, and lambdas called by juxtaposition. Protos parses a unit before it evaluates it, and the
grammar is what tells the parser how many arguments a call takes. So the parser cannot read
`f 1 2` when `f` is only a value. A definition without a keyword is a headless pattern (BuildError,
ADR 0094) until `T-043` exists. Once `f` is a rule, a second `f x = …` parses its left side as a
call. Reading a stored macro would run it, which breaks the way ProScript passes code around
(`run WHILE_M`). A function pattern that starts with a slot is a led, so it would need its own
precedence and could collide with the existing operators.

**Decided.** ProScript stays keyword-led. `define <pattern> = <body>` installs a rule whose pattern
is mixfix: terminals and parameters in any order (`define fac N`, `define A max B`). Every call
goes through the head `run`: `run fac 5`, `run 3 max 7`. Each function is therefore a nud in
`run`'s rule group (ADR 0093). It needs no precedence, collides with no led, and its terminals
are words only after `run`, so a function name stays usable as a key. The existing `run M` for a
macro value stays a member of the same group. A pattern without parameters is a getter. The spec
decides how the definer tells parameters from terminals.

**Why over the alternatives.** ML-style definitions without a keyword wait for `T-043` and leave
redefinition unsolved. Implicit evaluation needs a core change to bind coercion and loses code as
a value. Bare mixfix leds need a precedence for every function. Lambdas, meaning parameters after
the `=` as a value, are a separate step (`T-050`): applying one needs an explicit form, because
the parser cannot know a value's arity.

**Consequences.** The last slot of a call parses at `loosest`: `run 3 max 7 + 10` is the max of 3
and 17, and `( run 3 max 7 ) + 10` is the other reading. A slot-led call cannot take a call as its
first argument without parentheses: `run fac 2 max 1` reads `fac` as the terminal, so it has to be
written `run ( run fac 2 ) max 1`. Both were checked against the interpreter.

## 0107 — `_quote` nests when its delimiters differ (T-032, revisits konzept §3.4a)

**Forces.** A function body has to be parsed after its rule is installed (ADR 0103), so `define`
has to take it in as raw text. A body written as `{ … }` contains blocks of its own (`if`,
`while`), and a `_quote` stops at the first closing delimiter, which is the first inner `}`.
`_bindbody` finds its end by parsing, under the grammar in force at the `define` line, where a
self-call does not parse yet. That was checked against the interpreter. Lazy body parsing would
solve it (`T-004`), but it is too large for this sprint.

**Decided.** A `_quote` whose opening and closing delimiters differ counts every inner opening
delimiter and ends at the closing delimiter that brings the count back to zero. A quote whose
delimiters are equal (`" … "`, `' … '`) or whose closing delimiter is the line end (`// …`,
`; …`) scans as before, up to the first close. The scan stays linear and does not backtrack.

**Why over the alternatives.** A separate `_quotenest` op would add a second quote form for a
case that the delimiter pair already tells apart. Of the existing quotes only `/* … */` changes:
block comments now nest, and a lone `/*` inside a comment needs its own `*/`. No file in the repo
has one. A body closed by `end` or `{{ … }}` would need no core change, but functions would look
different from every other ProScript block.

**Follow-up.** Once `T-004` exists, `_quote` goes back to stopping at the first close, and
`define` takes its body through `_bindbody` (`T-051`).
