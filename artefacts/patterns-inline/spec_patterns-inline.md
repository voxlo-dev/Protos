# Spec — Pattern-Engine (opt/rep/collect + listofvalue) + Inline-Makro

Date: 2026-07-21 · Status: done (closed 2026-07-26) · Plan: [sprint-plan.md](sprint-plan.md)

Feature spec for `dynamic-workflow` — the *Pflichtenheft*. Comes out of `spec-design`.
Throwaway artifact: durable truth graduates at the docs step (semantics → `docs/konzept.md`,
structure → `docs/architecture.md`, decisions → `docs/decisions.md`).

## Goal / problem

Interpreter #1 bootstraps `if`/`while` from the core, but three design limits throttle the
surface syntax (all diagnosed + reproduced this sprint). This spec makes the **typed-but-dead**
v4 moves real:

1. **Quirk 1** — `if…then…else` and `if…then` cannot coexist in one rule (youngest-wins, only
   one fires). Fix: `_opt` optional sub-patterns.
2. Variable-length constructs (e.g. list literals `[ a b c ]`) are inexpressible. Fix:
   `_rep` + `_ntcollect` collecting into a real `listofvalue` (`VList`).
3. **Quirk 2** — a `_macro` cannot be written inline as an operand / assignment RHS; it must be
   pre-bound to a key. Fix: inline `_macro`/`_pattern` as a memoised `NBuild` node.

## Scope

- **In:**
  - `value` branch `VList of value list` + `ttag TList` — **build + collection only**.
  - `_opt[ P ]` optional sub-pattern (terminal-gated, no backtracking); absent → its slots → `Nil`.
  - `_rep[ P ]` zero-or-more repetition (stop-terminal-gated) + `_ntcollect` collecting slot → `VList`.
  - Binding-ADT refactor (`NRule of rule * binding list`) that carries variable-arity matches.
  - Inline `_macro`/`_pattern` via `NBuild` node (build-once, memoised) + dispatch revision (ADR 0011).
  - Prelude demonstration (one-rule if-else, list literal, inline macro) + corpus acceptance + docs.
- **Out (this spec / part 1):**
  - **List consumption ops** (`_len`/`_nth`/`_head`/`_tail`/iteration, and **surface `==` on lists**)
    → a **second plan within this sprint**, once part 1 is tested. See "Scope clarification" below.
  - Quirk 3 (statement separator) → backlog (ADR "Quirk 3 stays in backlog").
  - PEG backtracking, `_struct`, `_ntdefer`/short-circuit, real slot gensym hygiene → stay v4.

### Scope clarification — list equality is part 2

The plan lists "comparable via `==`" as a part-1 criterion, but `==`/`EQ_M` runs through `_sub`
(numeric) — a `VList` down that path raises `RunError`. Surface `==` on lists needs a **new**
equality path = a consumption op = **part 2**. For part 1, "comparable" means **OCaml-structural
equality** at the test/oracle level: two equal lists produce an identical `out.dict` dump. A list
stays **bindable** and **whole-printable**; surface `==` on lists is deferred.

## Approach

Five packages in dependency order (§ "Implement packages"). The one design decision the plan left
open — how the parse tree carries variable-arity matches — is resolved by a **binding ADT**
(below). Everything else follows AD-1…AD-5 (sprint-plan) and ADRs 0009–0012 + the two renumbered
0013/0014 (see "Docs / ADR fix").

### Binding representation (resolves plan open point)

Today `NRule of rule * node list` assumes fixed 1:1 slot↔node ([eval.ml:154-158](../../lib/eval.ml#L154)
via `pattern_slots` + `List.iter2`). `_opt` (0 nodes when absent) and `_rep` (N nodes) break that.

Replace the child list with a **binding list** produced by the match:

```ocaml
and binding =
  | BVal     of slot * node        (* normal / opt-present slot *)
  | BNil     of slot               (* absent _opt slot → bind Nil (AD-2), no eval *)
  | BCollect of slot * node list   (* _ntcollect slot → bind VList of coerced element nodes *)
and node = … | NRule of rule * binding list | NBuild of tok list * value option ref
```

`eval_node (NRule (r, bs))` stays faithful to the §6.3 aliasing invariant — **eval all nodes
first, then bind all slots**:

1. Phase 1 (eval): map each binding to its resolved value(s) — `BVal`→`eval_node n`,
   `BCollect`→`List.map eval_node ns`, `BNil`→(nothing).
2. Phase 2 (bind): `BVal (s,v)`→`store s.dst (coerce s.typ v)`; `BNil s`→`store s.dst Nil`;
   `BCollect (s,vs)`→`store s.dst (VList (List.map (coerce s.typ) vs))`.
3. `activate_value r.macro`.

Use local polymorphic variants for the two phases so no extra top-level type is needed beyond
`binding`.

### opt/rep gating (LL(1), no backtracking — §11 defers PEG)

- **`_opt[ P ]`** — `P` **must be terminal-led** (`build_pattern` enforces: first pelem is
  `PTerm t`, else `BuildError`). At match: enter iff the next token is `t`; else emit `BNil` for
  each slot inside `P` and consume nothing.
- **`_rep[ P ]`** — the `_rep` block **must be immediately followed by a terminal** (the *stop
  terminal*) in the enclosing pattern (`build_pattern` enforces; else `BuildError`). At match:
  repeat matching `P` while the next token ≠ stop terminal (and not end-of-unit). Zero iterations
  → the collect slot binds an empty `VList`.
- **Inside `_rep`, every slot must be `_ntcollect`** (`collect = true`); a plain `_nt` inside
  `_rep` → `BuildError` (avoids last-wins ambiguity). `_ntcollect` **outside** `_rep` → `BuildError`.
- The match stays side-effect-free (§4.1): no dict writes, no eval, skipped/repeated branches
  touch nothing but the token cursor.

### Inline macro (NBuild) + dispatch revision

- **`NBuild of tok list * value option ref`** (ADR 0010). The Pratt **nud** for `_macro`/`_pattern`
  captures the raw `_macro … _end` slice **including the wrapper tokens** (balance `_end` like
  [build.ml:87-99](../../lib/build.ml#L87)) into `NBuild (slice, ref None)`. Parse stays pure.
- `eval_node (NBuild (toks, memo))`: if `!memo = Some v` return `v`; else build via
  `Build.build` over a fresh cursor on `toks` (reuses `build_macro`/`build_pattern` verbatim →
  allocates `body_id`, freezes `cap = !Grammar.current` **at first eval**), store `memo := Some v`,
  return `v`. Build-once identity; warm body-parse cache in loops — the deliberate §4.1 deviation.
- **`guard` gets an `NBuild` branch**: its static produced type is known from the leading token —
  `_macro`→`Macro` (ok for `TMacro`/`TNil`), `_pattern`→`Pat` (ok for `TPattern`/`TNil`); any
  other slot type → `ParseError`.
- **Dispatch revision (ADR 0011)** in `parse_unit` — route to `UMeta` only for:
  (a) a genuine meta head (`is_meta_head u.(0)`);
  (b) `_store`/`_delete` whose unit contains a meta block (`has_meta_block` — a `UCore` arg can't
  hold a macro);
  (c) a `KEY = <meta-block>` unit **while `=` is not yet a grammar rule** (`Grammar.find_led g "="`
  is empty — bootstrap, before `ASSIGN_M` installs).
  Otherwise `UExpr` (the Pratt parser now emits `NBuild` for inline `_macro`/`_pattern`). Predicate
  order: label → meta-head → (`_store`/`_delete` + meta-block) → (`KEY =` + meta-block + `=`∉grammar)
  → core → expr.

## Behaviour delta

(Rulebook = `docs/konzept.md`; these promote §11-deferred moves.)

- A pattern may contain `_opt[ … ]` and `_rep[ … ]` blocks. An unmatched `_opt` sets each of its
  slots to `Nil` (detectable by the macro via `_brz`/compare). A `_rep` binds its `_ntcollect`
  slot to a `VList` of length N (0 → empty list).
- `VList` is a first-class value: bindable, whole-printable (oracle), OCaml-structurally equal.
  It is **not** yet consumable (no len/nth/iteration, no surface `==`).
- `coerce TList`: a `Key` derefs and tag-checks to `TList`; a raw `VList` passes; else `RunError`.
- An inline `_macro`/`_pattern` may appear as an expression operand or assignment RHS. It has
  **exactly one identity across all activations** of the same `NBuild` node (build-once) — unlike a
  named `_macro` re-run through `eval_build`, which mints a new identity each time.
- Dispatch: an expression unit containing a `_macro`/`_pattern` operand now reaches the Pratt
  parser (previously blanket-routed to `eval_build`, which errored).

## Components

All changes stay within the existing §12 module boundaries (AD-5) — no new modules.

- **`lib/types.ml`** — add `VList of value list` to `value`; `TList` to `ttag`; `NBuild of tok list
  * value option ref` and change `NRule of rule * node list` → `NRule of rule * binding list`; add
  the `binding` ADT to the mutually-recursive block. `slot.collect` stops being a dead field.
- **`lib/build.ml`** — `type_of`: `VList _ -> TList`. `build_pattern`: stop raising on `_opt`/`_rep`;
  parse `_opt[ … ]`/`_rep[ … ]` (bracketed sub-pattern) into `POpt`/`PRep`; parse `_ntcollect X`
  into `PSlot { …; collect = true }`; enforce the gating constraints (opt terminal-led; rep followed
  by stop terminal; collect only in rep, plain nt not in rep). `build` is reused as-is by `NBuild`.
- **`lib/parse.ml`** — `nud`: add `_macro`/`_pattern` → `NBuild`. `walk`: handle `POpt`/`PRep`
  producing `binding`s (terminal/stop-terminal gating); `PTerm`/`PSlot` produce `BVal`. `apply_led`:
  wrap the leading slot as `BVal (lead, left)`. `guard`: add `NBuild` branch. `parse_unit`: dispatch
  revision (ADR 0011). Walk now returns `binding list`.
- **`lib/eval.ml`** — `tag_ok`: `TList, VList _ -> true`. `coerce`: `TList` case. `eval_node (NRule …)`:
  binding-driven two-phase eval/bind (above). `eval_node (NBuild …)`: build-once + memo. Drop
  `pattern_slots`/`iter2` in favour of the binding walk.
- **`lib/oracle.ml`** — `value_str`: `VList` case (deterministic, e.g. `list = [ <v1> <v2> … ]`
  using the element `value_str`/`trace` form); `node_str`: handle `binding list` (a `binding_str`
  helper) and `NBuild` (e.g. `(build …)`). Ensure `TList` covered in `ttag_str`.
- **`prelude/prelude.txt`** — rewrite the WIP conditionals block to a **single** if-rule using
  `_opt` (`if _nt ACC then _nt IFMACRO _opt[ else _nt ELSEMACRO ] `), add a list-literal rule using
  `_rep`/`_ntcollect`, and an inline-macro demonstration. Replaces the current dual youngest-wins
  rules.
- **`corpus/`** — new acceptance cases (see criteria). `--bless` then hand-approve.

## Strategy

Decided by `spec-design`; the pipeline follows it without re-deciding.

- **Test:** core · **e2e:** no (CLI interpreter — the `corpus/` suite via `dune test` is the
  end-to-end acceptance).
- **Smoke script:** —
- **Modules to test:** `types`/`build` (VList `type_of`, `coerce TList`, `tag_ok`); `parse`
  (opt/rep walk, gating errors, `NBuild` nud, dispatch revision, `guard NBuild`); `eval`
  (binding-driven bind, opt→Nil, rep→VList incl. empty, NBuild build-once/memo identity); `oracle`
  (VList serialization determinism). Acceptance flows land as `corpus/` cases in P5.
- **Implementation — technique:** direct
- **Implementation — execution:** inline
- **e2e test case:** —

## Implement packages

Run in order, commit after each (pause for review before each commit — autonomy: manual).

- **P1 · `listofvalue` value model** — `VList`/`TList` threaded through `type_of`, `tag_ok`,
  `coerce`, `guard` (list slot), `oracle.value_str`/`ttag_str`; list is bindable/printable.
  Unit tests for coerce/tag/serialize. · files: `lib/types.ml`, `lib/build.ml`, `lib/eval.ml`,
  `lib/parse.ml`, `lib/oracle.ml`, `test/`.
- **P2 · Binding-ADT + `_opt`** — introduce `binding`, change `NRule`, migrate `eval_node`/`walk`/
  `apply_led`/`oracle.node_str`; implement `_opt` (build_pattern parse + terminal gating +
  BNil→Nil). Unit tests: opt present/absent, Nil reset, terminal-led enforcement. · files:
  `lib/types.ml`, `lib/parse.ml`, `lib/eval.ml`, `lib/build.ml`, `lib/oracle.ml`, `test/`.
- **P3 · `_rep` + `_ntcollect`** — build_pattern parse + stop-terminal gating + collect-only-in-rep
  enforcement; `BCollect`→`VList`. Unit tests: N/0/1 iterations, empty-list default, gating errors.
  · files: `lib/build.ml`, `lib/parse.ml`, `lib/eval.ml`, `test/`.
- **P4 · Inline macro (NBuild) + dispatch** — `NBuild` node + nud + build-once/memo eval + `guard`
  branch + `parse_unit` dispatch revision (ADR 0011). Unit tests: inline operand + assignment RHS
  build without pre-binding, build-once identity across re-activation (warm cache), dispatch keeps
  early prelude bindings on `eval_build`. · files: `lib/types.ml`, `lib/parse.ml`, `lib/eval.ml`,
  `lib/build.ml`, `test/`.
- **P5 · Prelude + corpus + docs** — one-rule if-else, list literal, inline-macro in
  `prelude/prelude.txt`; corpus cases (`--bless` + approve); graduate ADRs to `accepted` and **fix
  the 0007/0008 numbering collision** (renumber the sprint's listofvalue→0013, pattern-engine→0014);
  update `docs/architecture.md`/`docs/konzept.md` as needed. · files: `prelude/prelude.txt`,
  `corpus/`, `docs/`.

## Acceptance criteria

- [ ] A single `if`-rule with `_opt[ else … ]` evaluates **both** `if c then x` and
      `if c then x else y` correctly (Quirk 1 resolved).
- [ ] An unmatched `_opt` binds each of its slots to `Nil` (macro detects absence via `_brz`).
- [ ] A rule with `_rep`/`_ntcollect` binds a `VList` of length N for N occurrences, and the
      **empty `VList`** for 0 occurrences.
- [ ] A `VList` can be bound to a key, printed as a whole (deterministic `out.dict`/`out.trace`),
      and two structurally-equal lists produce identical dumps.
- [ ] `coerce TList` accepts a raw `VList` and a `TList`-tagged key-deref; rejects other types with
      `RunError`.
- [ ] `build_pattern` rejects: `_opt` not terminal-led; `_rep` not followed by a stop terminal;
      `_ntcollect` outside `_rep`; a plain `_nt` inside `_rep` — each with a clear `BuildError`.
- [ ] `a = _macro 100 _end` and `if 1 < 2 then _macro … _end` build **without pre-binding**.
- [ ] Re-evaluating the same `NBuild` node yields the **same macro identity** (build-once / warm
      cache), verified by a corpus case re-activating an inline macro in a loop.
- [ ] Early prelude bindings (`IF_M = _macro …` before `ASSIGN_M`) still route through `eval_build`;
      an expression with a `_macro` operand routes to the Pratt parser (no "expected =" error).
- [ ] Full prelude loads clean and `dune test` (57 unit + corpus, plus new cases) is green.

## Open questions

None blocking. Recorded decisions (graduate at docs step, P5):

- List equality mechanism for surface `==` — part 2 (separate plan this sprint).
- ADR 0007/0008 numbering collision in `docs/decisions.md` — fix in P5 (renumber sprint's
  listofvalue→0013, pattern-engine→0014; the accepted 2026-07-17 entries keep 0007/0008).
