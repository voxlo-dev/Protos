# Spec — `_catch`/`_throw` and kernel errors as values

Date: 2026-11-23 · Status: approved · Tickets: `T-082`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

ADR 0154 settled non-local exit, but none of it exists yet. Kernel errors are four OCaml exceptions
that carry strings. `drive_stream` decorates them once (`Located`), finds the line by scanning the
string for `" (line "` (`has_line`), and appends a "parsed here on first activation" note. A
program cannot catch an error or inspect one, and `return` needs a flag plus a nested `if`. `T-083`
also needs this channel, since its `_parse` failure is to throw.

## Scope

- **In:** the kernel ops `_catch T M` and `_throw T V`, the dict default `ERROR`, frames popped on
  unwind, kernel errors thrown as `[KIND, MESSAGE, WHERE]`, a structured parse-error position (which
  removes `Located`, `has_line` and the note), the fallback printer, and ProScript `throw`,
  `try … catch`, `return`, `break`.
- **Out:** records as error values (`T-061`). Where `_catch`/`_throw` end up in the three-layer
  kernel (`T-038`; here they are opcodes like every other op). `_parse` throwing (`T-083`).
  Rollback of dict writes or `_activate` (ADR 0154: nothing rolls back).

## Approach

One OCaml exception, `Thrown of value * value` (tag, payload), carries every non-local exit.
`_catch T M` evaluates `T`, pushes it on a catch stack, activates `M` the way `_exec` does, and turns
a `Thrown` whose tag equals `T` into its result. `_throw T V` raises `Thrown (T, V)` when a matching
tag is on the catch stack, and a RunError at the throw site when none is. `ERROR` always counts as
caught, because the top-level printer catches it.

Kernel errors are still raised as the four OCaml exceptions at their ~130 raise sites. They are
converted **exactly once**, in the handler of the innermost running frame (`run` for an activation,
`drive_stream` for a frame 0), while the stack is still intact. There they become
`Thrown (ERROR, [KIND, MESSAGE, WHERE])`, and from that point they unwind like any other throw.
`activate` and `drive_stream` pop their frame on the way out, which supersedes ADR 0032's
"no pop on the error path". `drive_frame0` is the fallback printer: an uncaught throw to `ERROR`
leaves it as the OCaml exception of KIND with message `MESSAGE ^ WHERE`. Callers (`bin/main.ml`,
the REPL, the tests) and the corpus's error classes therefore see the same thing as before.

ProScript builds its policy on top of these two ops (ADR 0154). `throw V` and `try … catch E …`
use `ERROR`. `return` and `break` use a fresh tag per activation, drawn from a counter in
ProScript, because tags compare structurally.

## Behaviour delta

Against the sprint's Behaviour context, §6.2/§6.3:

- **`_catch T M`** activates `M` as `_exec` does and yields its result. When a `_throw T' V` with
  `T'` equal to `T` unwinds to it, it yields `V` instead. The innermost matching `_catch` wins.
- **`_throw T V`** unwinds to the innermost `_catch` whose tag equals `T`, popping every frame it
  leaves. If no such `_catch` is on the stack, it is a RunError at the throw site, and that covers a
  dead target such as a stored block's `return`. A throw to `ERROR` always unwinds: when nothing
  catches it, it ends the run through the fallback printer.
- **Tag equality:** numbers and chars by value; strings and lists element-wise; `NIL` equals
  `NIL`; a key by its key and path; a macro by its body id; a rule by its identity; a pattern or an
  NT by physical identity. Values of different sorts are never equal.
- **`ERROR`** is a dict default, the string `"ERROR"`, and can be overridden like `NIL`. A
  conversion reads it from the dict at the moment of the conversion.
- **Kernel errors** of all four classes, including the depth limit, are thrown to `ERROR` as
  `[KIND, MESSAGE, WHERE]`, three strings. KIND is `"RunError"`, `"ParseError"`, `"BuildError"` or
  `"LexError"`. MESSAGE is the bare message, with no location in it. WHERE is
  `" (line N in SRC)"` followed by `" in "` and the frame chain for a RunError, formatted at the
  conversion. N and SRC belong to the innermost frame 0's current unit, which is the user's line even
  when the error comes from a rule body. A ParseError raised at a known token uses that token's line
  and source instead. The appended "parsed here on first activation" note is dropped: the chain
  already names the macro and the line it was written on.
- **Unwinding** pops frames and closes their scopes (ADR 0163). Dict writes and `_activate` stay.
  Frame-own grammar deltas go with their frames. A throw out of a parse-time action leaves neither a
  parse-cache entry nor a literal-memo entry behind, and a throw passes through a `_exec`-driven
  string.
- **Uncaught:** a `[K, M, W]` triple of strings with K one of the four classes prints as `K: M W`,
  exactly as the CLI prints today. Any other value prints as `RunError: uncaught throw to ERROR:
  <value>`, with the value rendered the way `_print` renders it. A run can continue after a caught
  error: the stack is back at the catching frame.
- **ProScript:** `throw V` throws V to `ERROR`. `try { B } catch E { H }` yields B's result when B
  finishes normally; otherwise it binds the thrown value to E and yields H's result. `try` tells the
  two outcomes apart with a flag set after B (ADR 0154). `return V` and a bare `return` (which yields
  `NIL`) leave the innermost `define`d function. `break` leaves the innermost `while`, `for` or
  `until` loop. Both use a fresh tag per activation, so a body block passed to another function
  still leaves its own function or loop. Any of these the spike in package 4 shows to be infeasible
  on today's ops is written into this spec as waiting for `T-038`, with the reason.
  - **`return` waits for `T-038`** (package 4's spike). `define` cannot wrap the body in a `_catch`
    without breaking recursion. Self-sight (ADR 0113) belongs to the rule's own body only. A wrapper
    macro as the rule body would see the rule, but the user's body, activated from it, parses under
    its own capture, which was taken on the `define` line before the rule existed: `run fac (N - 1)`
    becomes a ParseError. Re-reading the body from its text, so that it parses inside the wrapper,
    is ruled out too, since a `_bindbody` slot may not sit inside a `_cap` (`check_body_slots`).
    Either a kernel way to run a rule's body under a catch, or a body slot whose text can be
    captured, would unblock it. `fn-return` and `return-dead-tag` have no case.
  - `break` declares the loop's tag in the caller's innermost scope through the loop rule's raw
    body, where the loop body runs (ADR 0104). `until` is a range expression with no body; its loop
    form is `for … in A until B do`.

## Components

- **`lib/types.ml`:**
  - opcodes `Catch` and `Throw`.
  - `exception Thrown of value * value`.
  - `ParseError` carries an optional position, `exception ParseError of string * (int * string) option`
    (line, src), with a helper `parse_error ?at msg` for the raise sites. `describe_tok` loses its
    line suffix; the three token-located sites pass `~at` instead.
  - `frame` gets a mutable `uline : int`: the line of frame 0's current unit, 0 on an activation
    frame.
- **`lib/parse.ml`:** the word table gets `("_catch", Catch, 2); ("_throw", Throw, 2)`, and the 32
  `ParseError` raise sites switch to the new form.
- **`lib/oracle.ml`:** the opcode names. Neither the dump nor the trace changes otherwise.
- **`lib/eval.ml`:**
  - `tag_equal : value -> value -> bool`.
  - a catch stack (`catching : value list ref`, reset in `reset`).
  - `do_catch` and `do_throw`, wired into `eval_core`. `_catch`'s activation goes through `exec`, so
    a string `M` is driven as `_exec` drives one.
  - `error_value : kind:string -> msg:string -> where:string -> value` and
    `where_ : (int * string) option -> kind:string -> string`, which reads the innermost frame 0's
    `uline`/`fsrc` and `Frame.context ()`.
  - The conversion handler in `run` and in `drive_stream` replaces the `Located` path:
    `Located`, `has_line`, `at` and `note` are removed.
  - `activate` and `drive_stream` pop on the exception path; `close_scope` already runs.
  - `drive_frame0` is the fallback printer, as described in the Behaviour delta.
  - `preload_defaults` stores `ERROR`.
- **`lib/frame.ml`:** `context` stays the chain formatter. A helper
  `innermost_top () : frame option` returns the innermost fid-0 frame.
- **`bin/main.ml`:** pattern matches follow the `ParseError` arity. Its printing is unchanged.
- **`examples/proscript.prs`:**
  - `throw`, `try … catch`, `return`, `break` as rules, plus the tag counter.
  - `define`'s rule macro wraps the body in a `_catch` on a fresh tag bound in the function's scope.
  - the loop rules wrap their loop in a `_catch` on a fresh tag the body can see.
  - Exact spelling and placement are package 4's, which also owns `docs/proscript.md` for them.

## Strategy

- **Testing:** light-tdd · **e2e:** no
- **Test scope:**
  - `test/test_eval.ml`:
    - `_catch`/`_throw`: hit, miss, nesting, innermost wins, tag equality per sort.
    - unwinding: frame depth is back after a catch, a scope is closed, a dict write is kept.
    - an unmatched throw is a RunError.
    - a kernel error caught as `[KIND, MESSAGE, WHERE]`, with WHERE naming the user's line from
      inside a rule body.
    - a ParseError keeps its token's line.
    - the depth limit can be caught, and the run continues afterwards.
    - the fallback printer for a triple and for a non-triple.
    - every existing test that pins the old `Located` / note / `" (line "` model, rewritten.
  - `test/test_parse.ml`: the `ParseError` arity.
  - `corpus/`: new cases per package (named in the packages).
- **Smoke script:** —
- **Delegation:** delegated

## Implement packages

1. **Contract & tests** — the Components' types and signatures, the opcodes in the word table and
   in `oracle.ml`, `Thrown`, the `ParseError` arity switched at every site, `frame.uline`,
   `ERROR` in `preload_defaults`, and stubs (`failwith "T-082: not implemented"`) for `tag_equal`,
   `do_catch`, `do_throw`, `error_value` and `where_`. The existing `Located` error path and
   `drive_frame0` stay working until package 3, so every corpus case keeps its class. Plus the
   tests of the Test scope in `test/test_eval.ml` / `test/test_parse.ml`; old-model tests are
   rewritten to the new contract, never deleted. · ticket: `T-082` · files: `lib/types.ml`,
   `lib/parse.ml`, `lib/oracle.ml`, `lib/eval.ml`, `lib/frame.ml`, `bin/main.ml`, `test/*.ml`
   - [ ] `dune build` succeeds. Every red unit test fails on a `T-082: not implemented` stub or on
         the old error path, never on compile, import or fixture errors. The report lists the
         failing tests.
   - [ ] The corpus is reblessed for exactly the new `ERROR : string = ERROR` line in every
         `out.dict`. `git diff corpus/` shows nothing else.
2. **The channel: `_catch`/`_throw` and unwinding** — `tag_equal`, the catch stack, `do_catch`,
   `do_throw` (an unmatched non-`ERROR` tag → RunError), frame pop on the exception path in
   `activate` and `drive_stream`. · ticket: `T-082` · files: `lib/eval.ml`, `lib/frame.ml`
   - [ ] The tests for `_catch`/`_throw`, tag equality and unwinding are green.
   - [ ] New corpus cases, blessed and reviewed: `catch-throw-core` (hit, miss → RunError, nested,
         innermost wins) and `catch-unwind` (a throw out of a scoped, rule-activated body; the dict
         write is kept, the scope's rule is gone).
3. **Kernel errors as values + fallback printer** — the conversion handler in `run`/`drive_stream`,
   `error_value`, `where_`, `uline` tracking, the token position of ParseError, removal of
   `Located`/`has_line`/`at`/`note`, and `drive_frame0`'s fallback. · ticket: `T-082` · files:
   `lib/eval.ml`, `lib/frame.ml`, `bin/main.ml`
   - [ ] Every unit test green. The whole corpus passes with no `out.error` class changed.
         `bin/main.exe` prints the same message text as before on `corpus/depth-limit`,
         `corpus/file-missing` and `corpus/import-error` (compared by hand against `main`).
   - [ ] New corpus cases: `error-caught` (a kernel RunError caught, its three fields printed, the
         run continues) and `error-depth-caught` (the depth limit caught at depth, then a normal
         call).
   - [ ] `grep -n "Located\|has_line\|parsed here" lib/` is empty.
4. **ProScript `throw`/`try`/`return`/`break`** — a spike first: can `define`'s rule macro wrap
   its body in a per-activation `_catch` that the body (and the slot blocks inside it) can see on
   today's ops, and can the loop rules do the same? Then the rules, with `docs/proscript.md` for
   them. Anything infeasible is written into this spec's Behaviour delta as waiting for `T-038`,
   with the reason. · ticket: `T-082` · files: `examples/proscript.prs`, `docs/proscript.md`,
   `corpus/`
   - [ ] Corpus cases, blessed and reviewed: `try-catch` (a kernel error and a user `throw`, both
         caught; the normal path yields B's result), `fn-return` (an early return from a nested
         `if` and a loop; a recursive function; a block passed to another function returns from its
         own), `loop-break` (`while`, `for` and `until`; the inner loop of two nested ones), and
         `return-dead-tag` (a stored block that returns after its function has ended → RunError).
         A feature the spike ruled out has no case.
   - [ ] The corpus `out.dict` churn from the new ProScript keys is reviewed. Only the new keys'
         lines change in the cases that load ProScript.

## Acceptance criteria

- [ ] `_catch T M` yields M's result, or the payload of the innermost `_throw` whose tag equals T.
- [ ] A throw pops every frame it leaves, closes their scopes, and keeps dict writes. Frame depth
      after a catch equals the depth at the `_catch`.
- [ ] A `_throw` without a matching `_catch` is a RunError at the throw site. `ERROR` is always
      caught: the fallback printer catches it when no `_catch` does.
- [ ] All four error classes and the depth limit arrive at a `_catch ERROR` as three strings
      `[KIND, MESSAGE, WHERE]`. WHERE names the user's line for an error raised inside a ProScript
      rule body.
- [ ] Uncaught kernel errors print as today. Every corpus `out.error` class is unchanged, and every
      changed corpus file is reviewed.
- [ ] `Located`, `has_line` and the "parsed here" note are gone from `lib/`.
- [ ] ProScript `throw`, `try … catch`, `return`, `break` work as in the Behaviour delta, or this
      spec records why one of them waits for `T-038`.
- [ ] 480+ unit tests and the corpus are green after every package.

## Open questions

None. ADR 0166 records the details settled here (tag equality, the `ERROR` value, frame pop, the
fallback printer).
