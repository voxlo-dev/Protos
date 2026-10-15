# Spec — Activation namespaces and block scopes

Date: 2026-10-15 · Status: approved · Tickets: `T-030`, `T-031`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`.

## Goal / problem

Every key a body writes lives in the one global dict, so an inner activation clobbers the outer
one: nested `while` runs its outer loop once, nested `for` dies with an index error, and a
recursive factorial with a rescue key computes 16 for 5!. ADR 0101–0102 settle the model, and
ADR 0104–0105 refine it. This spec builds the model in the core (`T-030`) and has ProScript use
it (`T-031`). Both are in one spec because the ProScript probes only pass once both are done:
`WHILE_M` keeps `ACC` global until it can say `local`.

## Scope

- **In:** activation namespaces, `_local`, `_scope`, innermost-out resolution, call-site code
  (sites), ProScript's `{ }` as a scope, the `local` rule, and ProScript's own rules using
  `local` without their clobbering workarounds.
- **Out:** functions (`T-032`, a spec of its own), places/lvalues (`T-014`), non-local exit
  (`T-017`), the minimal kernel (`T-036`+), and showing namespaces in `out.dict`.

## Approach

**The environment hangs on the frame.** Each frame carries `env`, a list of namespaces with the
innermost first. Frame 0 has `[]`. Every activation pushes a frame whose `env` is computed from
how the macro is run:

| How a macro runs | Frame `env` |
| --- | --- |
| rule body (`NRule`) | `Act slots :: caller env`. The macro's site is ignored. |
| `_exec` / `_whilenot0` / `_whileneg` of a macro with a site | its site |
| the same without a site | the caller's env (dynamic, so a named helper sees its caller) |
| a string run by `_exec` | `[]` (a nested top level, `drive_stream`'s own frame 0) |

When the macro is scoped (`_scope`), the frame's `env` gets one more `Scope` namespace on top,
fresh for each run.

**Resolution.** A read, `_store`, `_del` and every other dict access look for the key innermost-out
over `env`, then in the dict. A write lands in the namespace that already holds the key, else in
the dict. `_local K v` writes into the innermost `Scope` of `env`, skipping `Act` namespaces. With
no scope open it writes into the dict. The bind step writes slots straight into the new `Act`
namespace and never resolves them.

**Sites (ADR 0101 point 4, ADR 0104).** In phase 2 of the bind step, a macro value bound through
a `_bindmacro`/`_binddefer`/`_bindbody` slot, `_collect` elements included, gets
`site = caller env` if it has no site yet. A macro that already has one keeps it, so code passed
on through `run` still runs where the user wrote it. `_store`, `_local` and `_rule` remove the
site: a stored macro is a named helper, and a rule body runs in its activation.

**Scopes (ADR 0105).** `_scope M` is a value op. It yields a copy of macro `M` with
`scoped = true` and keeps `M`'s site. Every activation of that copy, whether as rule body, site
code or plain `_exec`, opens a fresh `Scope` first. ProScript's `{ … }` returns
`_scope BLOCK_M`, so every block is a scope, including `FOR_M`/`WHILE_M` used as rule bodies.

**Shared parse cache.** A site or the scope flag makes a record copy of the macro. The lazy body
parse therefore moves into a shared `body option ref`, so a copy never re-parses. The copy keeps
`id`, `toks` and `cap`, so `out.dict` dumps it unchanged as `macro#id cap=vN`.

## Behaviour delta

Against the sprint file's Behaviour context (konzept §1.1, §4.2, §5.4):

- A frame carries bindings. A rule activation holds its slots in its own namespace, which is
  gone after the activation. After a rule has run, its slots are not in the dict.
- `_local K v` declares `K` in the innermost scope and yields `v`. `v` is evaluated before the
  declaration (ADR 0090), so `_local X _add X 1` reads the outer `X`. A target from `_get` works
  as it does for `_store` (ADR 0096). With no scope open, `_local` is `_store` into the dict.
- `_scope M` yields `M` as a scoped macro. Each of its runs opens a new scope, and its locals die
  with the run.
- Reads and writes resolve innermost-out to the dict. An undeclared write ends up in the dict.
- A macro bound through a macro, defer or body slot runs at the site of its first such bind.
  Storing it forgets the site.
- `_exec` on a string runs as a nested top level with no namespaces in view.
- Accepted limit (ADR 0101): a computed key spelled like a running rule's slot name hits that
  slot (`VAR = 3` writes `=`'s own `VAR`).
- ProScript: `{ … }` is a scope. `local x = v` declares `x` in the innermost block. An undeclared
  write goes outward. ProScript's rules keep their scratch in `local`. `while`/`for`/`if`/`and`/
  `or`/`++`/`--`/`+` nest freely in each other and in themselves.

## Components

- **`lib/types.ml`**
  - `nskind = Act | Scope` and `ns = { kind : nskind; tbl : (string, value) Hashtbl.t }` go into
    the recursive type group.
  - `macro` gets `cache : body option ref` (replacing `mutable parse`), `site : ns list option`
    and `scoped : bool`.
  - `frame` gets `env : ns list`.
  - New opcodes `Scope` and `Local`.
- **`lib/frame.ml`**
  - `env () : ns list` returns the top frame's env, `[]` if there is none.
  - `find_ns : string -> ns option` returns the innermost namespace holding the key.
  - `innermost_scope : unit -> ns option`.
  - `reset` clears everything as before.
- **`lib/build.ml`** — `make_macro` builds `cache = ref None; site = None; scoped = false`.
- **`lib/parse.ml`** — `core_ops` gains `("_scope", Scope, 1)` and `("_local", Local, 2)`. No
  new block syntax: `_scope _macro … _end` is an ordinary operand.
- **`lib/eval.ml`**
  - `lookup`/`store`/`del` resolve via `Frame.find_ns`, else the dict through `Build.set_mem`/
    `del_mem`, so `origin` still clears for dict writes. `deref1` and every core op go through
    them.
  - `declare_local`.
  - `unsite` is used by `Store`, `Local` and `eval_rule`.
  - The bind step: slots go into a fresh `Act` table, and site stamping happens in phase 2.
  - `activate` takes how it runs: `rule body with act ns` or `exec`. It computes the frame `env`
    per the table above, plus the scope.
  - `drive_stream`'s frame 0 has `env = []`.
  - `Scope`/`Local` in `eval_core`. The new opcodes go into every exhaustive opcode match.
- **`lib/oracle.ml`** — `opcode_str` gets the two keywords. The macro dump stays unchanged.
- **`examples/proscript.prs`**
  - The block rule returns `_scope BLOCK_M`.
  - New rule `local`: a nud `" local " key VAR` (prec 95) whose raw `_macro` body declares
    `VAR` as `NIL` and yields the key, so the ordinary `=` writes through into it. A block body
    would swallow the declaration. The planned single rule `" local " key VAR " = " VAL` does
    not parse (`T-048`), so `local X = X + 1` does not read the outer `X` (ADR 0102, accepted
    limit).
  - Scratch keys become `local`: `ACC` in `WHILE_M`, `IFRES`/`RUNIF`/`RUNELSE`, `RES`, `TEMP`,
    `ITID`/`ITREM`/`ITCUR`, `USEQ`/`UCUR` and `PL*`.
  - Drop the comments that explain workarounds the scopes make unnecessary. The core-ops-only
    restriction on `PLUS_M` goes, or stays with a stated reason.
  - Whether `for` builds on `while` is the implementer's call. Only the result has to hold.
  - Comments stay terse (one line).

## Strategy

- **Testing:** light-tdd · **e2e:** no
- **Test scope:**
  - Unit tests in `test/test_frame.ml` cover env/`find_ns`/`innermost_scope`.
  - Unit tests in `test/test_eval.ml` cover: a slot invisible after its activation; `_local`
    shadowing and expiring with its scope; `_local` with no scope going to the dict; write-through
    to an outer local; a site kept across a re-bind; `_store` dropping the site; `_rule` dropping
    the site; a scoped macro opening a fresh scope per run; a string `_exec` seeing no namespace.
  - Existing tests that build `Macro { … parse = None }` in `test_build`/`test_eval`/
    `test_oracle` are updated to the new record.
  - Corpus cases are new dirs, each with `in.src` plus a hand-written `out.trace`. `out.dict` is
    blessed and reviewed by the package that turns the case green.
- **Smoke script:** —
- **Delegation:** delegated
- **e2e test case:** —

## Implement packages

1. **Contract & tests** — Lands the types, record fields, opcodes and Frame/Eval signatures from
   **Components**. It changes the `make_macro` and `ensure_body` cache plumbing, and the new
   opcodes go into every exhaustive match. Every new behaviour gets a stub that raises
   `RunError "not implemented: …"`. Writes the unit tests and the corpus cases listed below.
   Contains no resolution, siting or scope logic. · tickets: `T-030`, `T-031` · files:
   `lib/types.ml`, `lib/frame.ml`, `lib/build.ml`, `lib/parse.ml`, `lib/eval.ml`,
   `lib/oracle.ml`, `test/test_frame.ml`, `test/test_eval.ml`, `test/test_build.ml`,
   `test/test_oracle.ml`, `corpus/*` (new dirs)
   - [ ] `dune build` is clean. The suite is red only on the new unit tests and the new corpus
     cases, and each failure comes from a stub or a missing ProScript rule. Every existing test
     and corpus case is still green.
   - [ ] Core corpus cases, without ProScript:
     - `scope-core`: one block per rule from the Behaviour delta.
     - `recursion`, rewritten: a rule recursing through its own syntax, with its counter `N` as
       a slot. It prints on the way down and on the way back up, which proves that each
       activation keeps its own `N`. Its `notes` say so.
   - [ ] ProScript corpus cases, each loading ProScript per ADR 0100:
     - `nested-while` (prints `0 1 0 1`, then `99`)
     - `nested-for`
     - `for-rule-for` (a `for` in a rule body inside a `for`)
     - `recursive-local` (`FAC_M` keeps `N` in a `local`, so 5! = 120)
     - `plus-in-for` (`+` on strings in a `for`)
     - `block-local` (a `local` that does not leak past its block)
     - `if-writes-outer` (an `if` body writing an outer variable)
   - [ ] The report lists every red test and its cause.
2. **Core namespaces** — Implements the Approach in `frame.ml`/`eval.ml`/`build.ml`: frame
   env, the `Act` namespace in the bind step, resolution for every dict access, `_local`,
   `_scope`, site stamping and stripping, and the env rule for string `_exec`. · ticket: `T-030`
   · files: `lib/frame.ml`, `lib/eval.ml`, `lib/build.ml`
   - [ ] Every new unit test is green, and so are `scope-core` and `recursion`.
   - [ ] For every existing corpus case, `out.trace` is unchanged. Any `out.dict` that moves is
     blessed only after a review of each diff (slot keys leaving the dict are expected). The
     report says which cases moved and why.
   - [ ] The ProScript probe cases may still be red, but only because the `local` rule is missing
     or `ACC` is shared, never because of a core error.
3. **ProScript blocks & `local`** — Applies the `examples/proscript.prs` changes from
   **Components**. · ticket: `T-031` · files: `examples/proscript.prs`, `corpus/*`
   - [ ] All ProScript probe cases are green.
   - [ ] `examples/brainfck.prs` and every other `examples/*.prs` still run with the same output
     as before.
   - [ ] For every existing corpus case, `out.trace` is unchanged. Moved `out.dict` files (the
     scratch keys `RUNIF`/`TEMP`/`ITID`/… leaving the dict, `word-selfload` embedding the
     prelude) are reviewed per diff before the bless. `dune test --force` is fully green.

## Acceptance criteria

- [ ] A rule's slots are not in the dict after it ran (`scope-core`, unit test).
- [ ] `_local` shadows an outer key, expires with its scope, and with no scope writes into the
  dict.
- [ ] An undeclared write inside a scope or an activation reaches the outer local, or else the
  dict.
- [ ] A slot-bound block writes its call site's local while another rule runs it, and keeps that
  site when it is passed on through `run`.
- [ ] A stored macro runs dynamically in the activation that calls it (`WHILE_M`).
- [ ] The four probes are green: nested `while` (`0 1 0 1`), nested `for`, `for` in a rule body
  in a `for`, and recursive factorial without a global rescue key (`120`).
- [ ] `corpus/recursion` shows a per-activation `N` (rewritten, not re-blessed).
- [ ] T-031's cases are green: `+` on strings in `for`, a block `local` that does not leak, an
  `if` body writing an outer variable.
- [ ] `brainfck.prs` and every example still run. No existing `out.trace` moved.
  `dune test --force` is green.

Docs follow in `dynamic-workflow` step 5, not in a package:
- konzept §1.1, §1.4 (`_scope`, `_local`), §4.2, §5.3, §5.4 and §6.5 (string `_exec` env)
- `docs/architecture.md` "Frames & activation" and "Evaluator"
- `docs/proscript.md`: drop the nesting table, describe `{ }` as a scope and `local`
- the test counts in `AGENTS.md` and `docs/dev.md`
