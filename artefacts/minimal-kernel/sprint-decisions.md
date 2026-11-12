# Decisions — sprint minimal-kernel

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0153 — Kernel ops are judged by purpose, not only by count

- **Ticket:** none, settled in the sprint planning

The kernel line so far (ADR 0071, 0074, 0081, konzept §6.2's "no `_ifz`, because the surface can
build it") treated a smaller instruction set as better by default. `T-036` inherits that framing:
two instructions, a quote, everything else moved out. The last sprint already went the other way
once: splitting `_rule` from `_activate` (ADR 0152) added an op and made both readable, because
one op no longer built *and* installed.

Minimality stays a criterion, but it is weighed against usability and understandability. Every
kernel op has one unambiguous purpose, and an op that carries two meanings is a candidate for a
split even if that grows the kernel. A merge or move that removes an op is welcome when it
makes no remaining op harder to understand.

This sets the measure for `T-017` (whether the loop ops split into loop, branch and exit),
`T-066` (the review checks purpose and refactoring potential, not only what could move up) and
`T-036` (the layer model is chosen for clarity as well as size).

## 0154 — Non-local exit is one dynamic mechanism with tags as values

- **Ticket:** `T-017`

ADR 0027 dropped non-local exit, so `return` needs a flag and a nested `if`, and an error ends the
program with a key name as its message. `return`, `break` and a catchable error all unwind to an
enclosing activation and carry a value, so the mechanism is one. The open part was how a throw
finds its target. Purely dynamic tags (Lisp `catch`/`throw`) have the classic flaw: a block passed
to a user-defined `each` would `return` out of `each`. Lexical escapes in the kernel avoid it, but
they cost a second op pair. That fix does not need the kernel, though. A tag is any value, so
`define` can create a fresh one per activation and bind it in the function's scope. Under
ADR 0101 a slot body runs at its call site, sees that scope, and finds its own function's tag.

- **Kernel:** `_catch T M` activates `M` like `_exec` and yields its result, or the value of a
  `_throw T V` whose `T` equals its tag (the innermost match wins).
- **Kernel errors** (all four classes and the depth limit) are thrown to the dict default `ERROR`
  as `[KIND, MESSAGE, WHERE]`, three strings. `WHERE` holds the line, the source and the frame
  chain, formatted at the throw while the stack is intact. An uncaught one prints as today. A user
  may throw any value to `ERROR`; what a user error looks like is policy. Records are `T-061`'s.
- **ProScript policy:** `return`, `break` and `try` are built over fresh tags. `try` tells an
  error from a normal result with a flag set after the body, so `_catch` needs no handler.
- **Unwinding:** a throw pops every frame it leaves, which supersedes ADR 0032. Nothing rolls
  back: dict writes and `_activate`/`_deactivate` stay, and only frame-own grammar deltas go with
  their frames. Closing namespaces are read through, as for the result register. A throw passes
  through a `_exec`-driven string. Out of a parse-time action, it discards the half-parsed unit
  (no cache, no memo). A throw with no matching `_catch` on the stack becomes a catchable
  RunError at the throw site, and that covers a dead target such as a stored block's `return`.

Konzept §6.3 is amended, not dropped. There are still no labels, no instruction pointer and no
re-entry, and a throw goes outward once. No unit is reached twice. What changes is that unwinding
to an enclosing `_catch` is a second way to leave a frame. Correctness of `return` rests on the
fresh-tag convention. A library that uses a fixed tag gets the dynamic flaw back, which is a
library bug, not a kernel one. Where `_catch`/`_throw` live (kernel, primitive, `core.prs`) is
`T-036`'s call.

## 0155 — The loop ops split by purpose

- **Ticket:** `T-017`

`_whilenot0` was a loop, the conditional (the one-shot loop under `IF_M`/`IF_ELSE_M`) and
`break` (writing its key) in one op. `_whileneg` existed only so `ISNEG_M` could test a sign.
That is the minimality-over-clarity trade ADR 0026 made and ADR 0153 reopens. Three cuts were
weighed. Keeping both loops left `if` riding a loop. A bare `_loop M` with `_throw` as the only
exit would cost every `while` a `_catch` and a fresh tag. The middle cut was chosen:

- **`_while K M`** (renamed `_whilenot0`) loops while the key `K` reads non-zero, re-read before
  every iteration. Writing `K` still ends it, and `_throw` adds a non-local exit.
- **`_if V T E`** branches on a value with fixed arity 3: `V` true when non-zero (a non-number is
  a RunError), `T` activated when true, `E` when false, `E` may be `NIL`. It yields the branch's
  result, or Nil.
- **`_sign X`** returns −1, 0 or 1 and replaces `_whileneg`. `ISNEG_M` and the one-shot idiom
  disappear from ProScript.

Every op now does one thing: repeat, branch, compare, exit. The names are the working names;
`T-036` places them.

## 0156 — Three layers: `_macro` stays syntax, a closed δ-set, everything else in `core.prs`

- **Ticket:** `T-036`, `T-037` closed, `T-038` rewritten

Two layer models were weighed. `T-037` made `_raw … _end` the one quote and built `_macro`,
slots and strings as native builders over it, in a library layer of its own. The review found
that `_raw` would have one consumer: strings are lexical rules, and a pattern block reads
evaluated elements. A raw value form would add a value sort and a type id for that builder,
and "code as a value a program computes on" is not a v1.0 goal. So the model is `T-038`'s:

1. **Kernel (OCaml):** the reader (Pratt loop, matcher with its shape checks, lexical chunker,
   `digit+`, both slot extent modes), the special forms with a reading rule of their own
   (`_macro … _end`, `_word`, the pattern blocks, the slot builders), and a **closed δ-set** of
   native primitives bound in the dict like `EOL`. There is no `_raw`.
2. **`core.prs`:** every policy: formatting, `try`/`assert`, the REPL, the corpus runner, dumps,
   import search.
3. **Programs:** ProScript and above.

**δ-set membership:** an op is native when Protos cannot express it (I/O, reflection, grammar
mutation, unwinding, re-entry into the evaluator) **or** when Protos code would sit on a hot
path. The set is generous on hot paths on purpose: a policy in Protos pays one activation per
rule it uses (`perf-diagnosis.md`). Therefore:

- `_if`, `_while`, `_sign`, `_catch` and `_throw` (ADR 0154, 0155) are δ-rules. There is no
  tail-call option that would move `_while` up.
- **Slot sort checks stay native in the matcher.** `T-036`'s table moved them up as checker
  macros; a per-bind check in Protos is a per-bind activation.

The δ-set is written down in `konzept.md` as the complete list when the kernel is built.
`T-070` (rule lifetime) stays its own decision; the kernel must not preclude scoped activation.

## 0157 — A primitive is a rule with a native body, applied without a frame

- **Ticket:** `T-036`

A core op already behaves as a nud rule at `Grammar.tightest` with sorted slots. That becomes
the convention: a δ-rule is a rule whose slots carry sorts (place or value, as `_bindplace`
against `_bind`) and whose body is native. Its reduction runs the body **without an activation**:
no frame, no namespace, as `NCore` does today. `a - b` then costs no activation instead of one.

Rejected: a native body with a frame (every primitive use would cost ~0.5–0.7 µs more than
today) and the assembler style (`_store` into argument keys, then `_exec`), which multiplies core
ops per operation.

Precondition: an effect op's target is whatever evaluates to a place (`T-072`), so no op reads
its operand's node shape.

## 0158 — Purpose splits and drops for the kernel build

- **Ticket:** `T-036`

From the review's findings (`kernel-review.md` §3), measured against ADR 0153:

- **F1+F2 taken.** `_exec M` activates a macro and ignores Nil, nothing else. `_eval TEXT NAME`
  drives a text as the stream `NAME`. `_read P` yields the file's text, like `_input`; import is
  `_eval (_read P) P`. The `origin` table, `exec_named`, the node inspection in `_exec` and the
  second duty of `Build.set_mem` go.
- **F3, failure channel only.** `_parse` keeps both meanings (match a lexical rule, parse under a
  grammar) but a failure throws (ADR 0154) instead of returning its input, so "no match" and
  "matched and yielded the text" become distinct. No new word.
- **F4 taken.** `_setnth` goes once targets are places (`T-072`); `regex.prs` writes
  `_store (_nth X I) V`.
- **F9 taken.** `_len` of anything that is neither a scalar nor a sequence is a RunError.
- **F10 taken.** The dict default `NIL_KEY` goes.
- **F7 rejected.** The pattern blocks stay variadic `_end` forms: `core.prs` grows under ADR 0156
  and must stay readable, and core has no list notation.
- **F11 open.** Whether `_glued` stays is `T-078`.

Net word count: 63 after ADR 0154/0155, +1 `_eval`, −1 `_setnth`, so 63.

## 0159 — The module map splits primitives, dict and formatting

- **Ticket:** `T-036`

`eval.ml` holds the evaluator, the driver, every op and file I/O; `build.ml` holds the dict;
`oracle.ml` formats every `_print`. Under ADR 0156 these come apart: the δ-set in a module of its
own, the dict defaults in a module of their own, and value formatting leaves the kernel except
for a fallback printer for an uncaught error and the δ-rule that writes text; the rest goes to
`core.prs`. Module names and the exact cut are the build spec's (`T-038`), recorded in
`docs/architecture.md` when built.

## 0160 — The kernel build is held to the August speed

- **Ticket:** `T-036`

`perf-diagnosis.md` measured bubblesort n=200 in the August program shape at 0.468 s on the
August build (`efc1938`) and 3.610 s now, LEOSLAPTOP. The kernel build (`T-038`) must bring that
program, on the ProScript programs load (`T-071`), to the August figure, both builds re-measured
in one session with `bench/bench.py`'s run-to-run band. The rejected alternative was to hold
only the baseline sprint 5 ends with. If the build misses the figure, `T-077` (compiled bodies)
is scheduled next.

## 0161 — The interpreter holds values and the first rule's syntax; `core.prs` gives every op its rule

- **Ticket:** `T-036`, amends 0156 and 0157

ADR 0156 left the δ-set's rules with the kernel: every fixed-arity op a rule the interpreter
installs. That still puts 45 ops and their precedence into OCaml. Taken one step further, the
interpreter supplies **values** and only the syntax needed to write the first rule:

- **Interpreter syntax** is what the reader needs before any rule exists: the quote
  `__macro__ … __end__`, `__word__`, the pattern blocks, the slot builders (`__bind*__`,
  `__collect__`, `__bindin__`), and `__rule__`, `__ruleright__`, `__activate__`. About 18 words.
- **Every op the review classed M** is a **native macro**, a new value form the interpreter
  pre-fills in the dict (`__ADD__`, `__STORE__`, `__IF__`, `__CATCH__`, …), alongside the
  constants (`__NIL__`, `__EOL__`, `__ERROR__`, …). A native macro is meaningful only as a rule body;
  activated without one it is a RunError. Its `_typeof` id is the build spec's.
- **`core.prs` installs one rule per native macro** (`_add`, `_store`, `_if`, …), and, where it
  reads well, rules over the interpreter syntax (`_rule`, `_pattern`, `_bind`, `_macro`). The
  **precedence leaves the interpreter**: `core.prs` states it once as a constant. It has to be the
  tightest, so that an operand stays one atom (`_add a b * c` must not take `b * c`).
- ADR 0157 holds unchanged: a rule whose body is a native macro reduces without an activation,
  its slot values passed in order. Slot names are documentation, never argument keys.

**Naming convention:**

| form | meaning |
| --- | --- |
| `__name__`, lower case | interpreter syntax |
| `__NAME__`, upper case | a dict value the interpreter pre-fills |
| `_name` | a rule or key of the Protos kernel layer |
| no leading `_` | programs and libraries |

Upper and lower case differ because a syntax word would shadow a key of the same name. The
interpreter pre-fills `__` names only; `NIL`, `EOL`, `ERROR` and the rest are `core.prs` aliases.

**The kernel layer splits into three, loaded in this order; a file imports only below itself:**

1. **`core.prs`:** the op rules, the precedence constant, the aliases, minimal loading
   (`_eval (_read P) P`).
2. **coreutils** (`T-053`): `quote`, `comment`, `import` with a module manager, a ruleset manager
   (replacing `_register` and `PROSCRIPT_RULES`), Set/Map, value formatting, REPL, corpus runner,
   dumps. It sits below the notations so their rules load as modules and comments exist for them.
3. **Notations:** `ebnf.prs`, `regex.prs`, `numbers.prs`. `numbers.prs` is ProScript today and
   is rewritten in kernel-layer code.

**Programs** sit above: ProScript (`T-071`), the libraries Math, String, Collections (`T-055`),
DSLs. "Only downward" is a convention while the dict is global; the module manager may enforce it.

Since the corpus and every `.prs` file keep writing `_add`, the rename touches the bootstrap and
the OCaml tests, not the corpus. Open for the build spec: whether `_macro` as a `core.prs` rule
keeps a macro literal built once per site with its parse cache (a spike; if not, `__macro__` stays
visible), and that errors from a native macro name the `core.prs` rule, not `__ADD__`.
