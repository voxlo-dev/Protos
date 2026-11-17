# Spec — Rule lifetime: an activation ends with its scope

Date: 2026-11-17 · Status: done · Tickets: `T-070`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

`_activate` installs globally and permanently (ADR 0109). A `define` in a function body therefore
leaks its helper to top level and adds a same-shape rule to the head `run` on every call; every
install re-walks the head's whole history, once per frame on the stack. In the benchmark's
quicksort that history reaches 2,014 rules at n=1000 and the nested form runs 15.6x slower than
the hoisted one (`artefacts/minimal-kernel/perf-diagnosis.md`, Quicksort). ADR 0163 settles the
lifetime; this spec builds it and removes the re-walk.

## Scope

- **In:** scoped activation in the kernel (`_activate` records into the innermost scope, the
  scope's close withdraws); incremental active-group update on install and on removal of an
  inactive rule; ProScript definers that must install for their caller move to raw bodies;
  corpus cases for the new lifetime; a timing check of nested against hoisted quicksort.
- **Out:** named rulesets / modules (`T-053`); the kernel build (`T-038`); `is_active`'s history
  walk (bounded once the history is); any change to `_bindin`/`_parse` grammar values.

## Approach

`_activate` installs as before, then appends each rule it installed to the innermost `Scope`
namespace of the env (`Frame.innermost_scope`, the one `_local` writes to). With none open the
activation is global. A scoped macro activation (`Eval.activate`, `macro.scoped`) withdraws, when
its frame ends — normally or by an exception unwinding through it — every recorded rule that is
still installed, through the same path `_deactivate` takes (`Grammar.remove*` +
`Frame.propagate`). Removing the younger rule brings the older same-shape rule back, which the
history already supports.

`Grammar.add_at` derives the head's new active group from the old one instead of walking the
history: the new rule `r` goes in front; the rules of the old group that `r` shadows
(`same_shape`/`conflicts`) drop. That is exactly the full walk's result when `r` shadows nothing
or only rules of its own shape; any other case falls back to `active` over the history.
`remove_at` keeps the group when the removed rule is not in it.

ProScript: `define` builds the rule in `DEFINE_M` and activates it in its own raw rule body, so
the activation lands in the caller's scope; `tokengroup`, `tokensingle`, `comment`, `quote`
switch from `{ … }` to raw `_macro … _end` bodies (the shape `local` already has, for the same
reason).

## Behaviour delta

Against the sprint's **§3.1 Activation is global** (ADR 0109, 0112):

- An activation lives as long as the **innermost scope open when it is made** — the scope
  `_local` would declare in, `Act` namespaces skipped. With no scope open (frame 0, a nested top
  level run by `_exec` on text, hence every `import`) it is global.
- When that scope closes, normally or by an error unwinding through it, each of its rules still
  installed is withdrawn as by `_deactivate`, reaching every frame on the stack (ADR 0112); an
  older rule it shadowed is in force again.
- `_deactivate` inside the scope stays legal; the close skips a rule no longer installed. A rule
  value that escapes the scope is still a value and can be activated again.
- While the scope is open, nothing changes: the change is still global and reaches callers.
- ProScript: a `define` inside any block — a function body, a loop body, `if … then { … }` — is
  local to that block; at top level it is global. `tokengroup`/`tokensingle`/`comment`/`quote`
  install for their caller as before.
- Cost: an install updates a head's active group without walking its history; a re-run `define`
  adds one rule per open activation and withdraws it on exit.

## Components

- **`lib/types.ml`** — `ns` gains `mutable rules : rulev list`: the activations made while this
  scope was innermost, youngest first. Only `Scope` namespaces collect; `Act` keeps it empty.
- **`lib/frame.ml`** — `ns_make` initialises `rules = []`.
- **`lib/grammar.ml`** — `add_at`: incremental active group as above (`active` stays the
  reference and the fallback). `remove_at`: active group unchanged when the removed rule is not in
  it, full recompute otherwise. Comments updated to the new contract.
- **`lib/eval.ml`**
  - `Activate`: after installing, record each rule in `Frame.innermost_scope ()` when there is one.
  - one shared withdrawal helper (syntax: `Grammar.remove` + `Frame.propagate (GRemove r)`;
    lexical: `Grammar.remove_lex`) used by `Deactivate` and by the scope close; it answers whether
    the rule was installed, so `Deactivate` keeps its RunError and the close skips silently.
  - `activate` (macro activation): when `macro.scoped`, withdraw the scope's recorded rules once
    the frame ends, also when `run f` raises (re-raise afterwards).
- **`examples/proscript.prs`** — `DEFINE_M` yields the built rule unactivated; the `define` rule
  body becomes `_activate _exec DEFINE_M`; the four lexical definers get raw bodies. Comments in
  the touched lines say why (one line each).

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `Grammar.add_at`/`remove_at` against `active` over the full history for
  sequences that shadow nothing, re-add the same shape, and conflict across shapes
  (`test/test_grammar.ml`); scoped withdrawal, revival of the shadowed rule, withdrawal on an
  error unwinding, a `_deactivate` before the close, frame 0 staying global
  (`test/test_eval.ml`); corpus cases for ProScript `define` local to a function body and a block,
  and a top-level define staying global (`corpus/`).
- **Smoke script:** —
- **Delegation:** inline
- **e2e test case:** —

## Implement packages

1. **Kernel: scoped activation and incremental install** — Components `types`/`frame`/`grammar`/`eval`
   · ticket: `T-070` · files: `lib/types.ml` (`ns`), `lib/frame.ml` (`ns_make`),
   `lib/grammar.ml` (`add_at`, `remove_at`), `lib/eval.ml` (`Activate`, `Deactivate`, `activate`),
   `test/test_grammar.ml`, `test/test_eval.ml`
   - [x] `add_at` no longer calls `active` when the new rule shadows nothing or only same-shape
         rules; tests show its group equals `active` over the history in all three test shapes
   - [x] a rule activated inside a scoped macro is gone after the macro returns and after it
         raises; the older same-shape rule is in force again; a rule activated at frame 0 stays
   - [x] `_deactivate` inside the scope and the close do not double-remove or raise
2. **ProScript definers and corpus** — Components `examples/proscript.prs` · ticket: `T-070` ·
   files: `examples/proscript.prs` (lines of `tokengroup`…`quote`, `DEFINE_M`, the `define`
   rule), `corpus/` (new cases, bless per package), `examples/quicksort.prs`, `bench/bench.py`
   - [x] the whole corpus is green; every changed `out.*` is explained by the new lifetime
   - [x] new cases: a helper defined in a function body is not callable after the call returns;
         a define in a top-level `if … then { … }` block is gone after the block; a top-level
         define stays
   - [x] nested and hoisted quicksort timed in one session at n=100 and n=1000: the
         nested/hoisted factor no longer grows with n — measured 2026-11-17, ProScript load
         (0.23 s) subtracted: before 19x / 15x / 27x at n=100/300/1000, after 10x / 8.8x / 8.7x;
         nested n=1000 9.8 s → 3.3 s

## Acceptance criteria

- [x] An activation made inside a scope is withdrawn when that scope closes, also on an error
- [x] Withdrawal brings back the rule it shadowed; frame 0 and `import` stay global
- [x] Installing a rule that re-defines a shape does not walk the head's history
- [x] A re-run `define` in a function body leaves the head's history at its size before the call
- [x] `dune test` green (unit + corpus)

## Open questions

None — the lifetime is ADR 0163.
