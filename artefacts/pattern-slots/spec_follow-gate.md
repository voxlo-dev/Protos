# Spec — one FOLLOW notion for `_opt` and `_rep`

Date: 2026-08-20 · Status: approved · Tickets: `T-016`, `T-021`, `T-010`, `T-022`

Feature spec for `dynamic-workflow` — the *Pflichtenheft*, written by `spec-design`.
**A throwaway artifact:** its durable truth graduates at the docs step — behaviour →
`docs/konzept.md`, structure → `docs/architecture.md`, decisions → `docs/decisions.md`.

## Goal / problem

Three separate tickets die on the same missing idea: **what follows this sub-pattern?**

- `T-016` — `x = 1 ; x = 2 ;` is a ParseError. The fix wants `_opt _bind STMTREST _end` at the end
  of a led rule, and `_opt` must be terminal-led today.
- `T-010` — a strict list wants an optional *leading value*, likewise slot-led.
- `T-021` — a `_rep` that ends a pattern is a BuildError, although `walk_rep` already treats
  end-of-unit as a stop.

ADR 0066 settled the shape for `_opt`: gate it on its own FOLLOW, computed locally from the
enclosing pattern. `T-021` asks the identical question for `_rep`'s stop terminal. **One function
answers both**, which is why they are specced together rather than in two runs touching the same
twenty lines.

`T-022` rides along as unrelated sugar the user asked for while reviewing this design: `_rule`
accepting a bare `_opt` / `_rep` / `_quote` where the wrapper `_pattern … _end` says nothing.

## Scope

- **In:** `follow_of` as a shared, pure function on `pelem list`; the terminal-led restriction on
  `_opt` dropped; `_rep` allowed last in a pattern; absent collect slots binding an empty
  sequence; `_collect` outside a `_rep`; concatenation of collect bindings sharing one `dst`; the
  strict list grammar in ProScript; `_rule` taking a bare sub-pattern.
- **Out:**
  - **Two adjacent `_rep`s** — no gate exists between them, and `T-021` excludes it by name.
  - **An `_opt` directly followed by an `_opt`** — its gate needs FIRST *and* FOLLOW of the second
    one. BuildError, same as today's other undecidable shapes.
  - **A headless nud rule** (`_rule 1 _rep … _end`). `install_rule` keys the nud table by head
    terminal; a `PRep`-led pattern has none. Captured as `T-023`, and P4 must not paper over it —
    it improves the *message*, not the rule.
  - **`SEQ_M` keeping the last statement's value on a trailing `;`.** After P1 the unit yields
    `Nil`, because `SEQ_M = { STMTREST }` and an absent `STMTREST` binds `Nil`. Reparable in
    ProScript with `_typeof`; no ticket, and not this spec's problem.
  - **The Brainfuck loop bug** (`T-024`) — a runtime failure, unrelated to the grammar.
  - **`_quote` inside `_opt`/`_rep`** stays out of scope (v1), unchanged.

## Approach

A single function decides, for any position in a pattern, which terminal (if any) follows it:

```
follow_of ~outer pels =
  | PTerm t :: _              -> Some t
  | PQuote (opening, _, _) :: _ -> Some opening   (* terminal-led by construction *)
  | PRep _ :: rest            -> follow_of ~outer rest
  | []                        -> outer            (* end of unit / of the enclosing sub-pattern *)
  | PSlot _ :: _              -> BuildError "… a slot cannot be a FOLLOW"
  | POpt _ :: _               -> BuildError "… an _opt cannot be a FOLLOW"
```

`~outer` is the FOLLOW inherited from the enclosing `_opt`/`_rep`; at top level it is `None`,
meaning *the unit ends*. `PRep _ :: rest` recursing is deliberate — the `_rep`'s own stop is
whatever follows the `_rep`, so an `_opt` before a `_rep` is gated on the `_rep`'s stop, exactly
as ADR 0066 verified for `[ ]`.

Two consumers, one notion:

- **`_opt`'s gate.** Terminal-led sub → unchanged, enter iff the next token is that terminal
  (FIRST is decisive). Slot-led sub → the gate can only be **negative**, because a value's FIRST
  is effectively every token: enter iff a next token exists **and** it is not the FOLLOW.
  `follow_of = None` degenerates to "enter iff the unit is not exhausted".
- **`_rep`'s stop.** `string option` instead of `string`. `walk_rep`'s loop already stops on
  `None` from `peek`; it now also stops when the stop is `Some t` and the next token is `t`,
  which is what it did before.

Where it lives: **`grammar.ml`**. `build.ml` needs it for the static check, `parse.ml` for the
runtime gate, and `grammar.ml` is the module both already depend on (`slot_prec`, `find_nud`).
`pelem` is in `types.ml`, so there is no cycle. This is a §12 module-boundary call and is
recorded here rather than made ad hoc.

## Behaviour delta

1. **`_opt` no longer has to be terminal-led.** `_opt _bind X _end` builds.
2. **An `_opt` is gated on its FOLLOW**, computed from the pattern: a terminal, the stop of a
   following `_rep`, or end-of-unit. Anything else (a bare slot, another `_opt`) is a BuildError
   at rule-install time — parse success still never depends on the runtime dict (§7.1), and there
   is still no backtracking (ADR 0062).
3. **A `_rep` may end a pattern.** Its stop is then end-of-unit. Two adjacent `_rep`s stay a
   BuildError.
4. **An absent `_opt` binds `Nil` for a scalar slot and an *empty sequence* for a collect slot** —
   matching `walk_rep`, which already binds the empty list for zero iterations (ADR 0066).
5. **`_collect <bindkw> X` is legal outside a `_rep`.** Present → `X` binds a one-element
   sequence; absent (inside an `_opt`) → the empty sequence. The `TSeq` nesting from
   `spec_slot-sorts.md` is unaffected.
6. **Several bindings sharing one `dst` concatenate** instead of the last one winning, when they
   are collect bindings. A mix of collect and scalar on one `dst` is a BuildError at pattern-read
   time — `read_pelems` sees both and can say so.
7. **`x = 1 ; x = 2 ;` parses.** The trailing `;` separates nothing; the unit's value is `Nil`
   (see Scope/Out).
8. **The list grammar is strict.** `[ ]`, `[ a ]`, `[ a, b ]` are valid; `[ a b ]` and `[ a, b, ]`
   are ParseErrors. This overturns **ADR 0016** → new **ADR 0068**.
9. **`_rule <prec>` accepts a bare `_opt` / `_rep` / `_quote`** as its whole pattern.
   `_pattern … _end` is unchanged. A pattern with no head terminal still fails to install, now
   with a message that says why.

## Components

- **`lib/grammar.ml`** — new `follow_of : outer:string option -> pelem list -> string option`.
  Pure, total on the decidable shapes, raising `BuildError` on the rest. The one new export.
- **`lib/build.ml`** — `check_rep_stops` ([build.ml:216](../../lib/build.ml#L216)) becomes
  `check_follow`, walking the ordered pelems and calling `follow_of` at each `POpt`/`PRep`,
  recursing into sub-patterns with the sub's inherited `outer`. It also rejects
  `PRep _ :: PRep _ :: _`. The "`_opt` sub-pattern must be terminal-led" raise
  ([build.ml:193](../../lib/build.ml#L193)) goes away, as does the `_collect`-only-inside-`_rep`
  raise. `install_rule` ([build.ml:236](../../lib/build.ml#L236)) gains the P4 sugar and the
  better catch-all message.
- **`lib/parse.ml`** — `walk`'s `PRep` branch passes `follow_of`'s result as `stop : string
  option`; `walk_opt` takes `~follow` and gains the slot-led branch; the absent branch binds
  `BCollect (s, [])` for collect slots. `walk`'s `PSlot` branch computes `next_is_term` from
  `rest` and currently counts **any** `POpt _ :: _` as a terminal
  ([parse.ml:96-99](../../lib/parse.ml#L96-L99)) — with a slot-led `_opt` that is wrong. Read
  `Grammar.slot_prec` and decide it there; the likely shape is `POpt (PTerm _ :: _) :: _` only.
  **This is the one place in the spec where the answer is not pre-decided — report what you
  found.**
- **`lib/eval.ml`** — the `NRule` binder's phase 2 ([eval.ml:266-272](../../lib/eval.ml#L266-L272))
  groups resolved `` `Collect `` bindings by `dst` and concatenates before `store`. Phase 1 (the
  §6.3 aliasing invariant: evaluate all before binding any) is untouched.
- **`examples/proscript.prs`** — the `;` rule gains its `_opt` tail; `LIST_M`'s rule
  ([proscript.prs:217](../../examples/proscript.prs#L217)) becomes the strict grammar. **Place
  edits in situ; do not append to the end of the file** — the prelude's scratch keys `CMT`/`VAR`/
  `VAL` end up in every `+proscript` golden, so a tail edit churns ~31 corpus cases for nothing.
- **`corpus/`** — `stmt-sequence-trailing` flips from `out.error` to a positive case; new cases
  for a trailing `_rep`, and for the five list shapes.

## Strategy

- **Test:** core · **e2e:** no
- **Smoke script:** —
- **Modules to test:** `grammar.ml` (`follow_of` directly, on hand-built `pelem list`s — every
  decidable shape and every BuildError shape), `build.ml` (`check_follow` accept/reject per
  shape; the P4 sugar; the mixed-`dst` rejection), `parse.ml` (`walk_opt` present/absent for
  terminal-led and slot-led, with FOLLOW `Some`/`None`; a trailing `_rep` with zero and with
  several iterations), `eval.ml` (two collect slots on one `dst` concatenating in pattern order).
  The 49-case `corpus/` suite is the regression net — **bless after every package**, never once at
  the end, and state in the commit message what the diff *is*.
- **Implementation — technique:** direct
- **Implementation — execution:** subagent-driven: dynamic
- **e2e test case:** —

## Implement packages

- **P1 — `follow_of` and the two gates** — the shared function in `grammar.ml`, `check_follow` in
  `build.ml`, `walk_opt ~follow` and the optional `_rep` stop in `parse.ml`, absent-collect binding
  the empty sequence, plus ProScript's `;` rule and the `corpus/stmt-sequence-trailing` flip ·
  tickets: `T-016`, `T-021` · files: `lib/grammar.ml`, `lib/build.ml`, `lib/parse.ml`,
  `examples/proscript.prs`, `corpus/stmt-sequence-trailing/`, `test/test_protos.ml`
- **P2 — collect outside `_rep`, and concatenation by `dst`** — drop the build sperre, bind a
  one-element sequence for a present scalar-position collect slot, group and concatenate in the
  binder, reject a collect/scalar `dst` mix · ticket: `T-010` · files: `lib/build.ml`,
  `lib/parse.ml`, `lib/eval.ml`, `test/test_protos.ml`
- **P3 — the strict list** — `LIST_M`'s rule respelled, five corpus cases, ADR 0068 written into
  `artefacts/pattern-slots/sprint-decisions.md` **and** indexed in `docs/decisions.md` with
  ADR 0016's line marked `superseded by 0068` · ticket: `T-010` · files:
  `examples/proscript.prs`, `corpus/`, `artefacts/pattern-slots/sprint-decisions.md`,
  `docs/decisions.md`
- **P4 — `_rule` takes a bare sub-pattern** — the dispatch after `read_int` in `install_rule`, the
  comment rule at `proscript.prs:1` rewritten to the short form, the head-derivation catch-all
  message naming `T-023`'s reason · ticket: `T-022` · files: `lib/build.ml`,
  `examples/proscript.prs`, `test/test_protos.ml`

## Acceptance criteria

- [ ] `follow_of` returns `Some t` for a terminal, the opener for a `_quote`, the following
      `_rep`'s stop for a `_rep`, and `outer` for the empty tail.
- [ ] `follow_of` raises `BuildError` on a slot tail, on an `_opt` tail, and on `PRep :: PRep`.
- [ ] `_opt _bind X _end` builds; "`_opt` sub-pattern must be terminal-led" no longer exists.
- [ ] A slot-led `_opt` with FOLLOW `Some t` is absent iff the next token is `t`; with FOLLOW
      `None` it is absent iff the unit is exhausted.
- [ ] A terminal-led `_opt` behaves exactly as before (no corpus case moves for that reason).
- [ ] `_pattern _rep _collect _bind X _end _end` builds, and matches zero as well as several
      iterations up to end-of-unit.
- [ ] Two adjacent `_rep`s are a BuildError.
- [ ] An absent `_opt` binds `Nil` for a scalar slot and an empty sequence for a collect slot.
- [ ] `_collect _bind X` outside a `_rep` binds a one-element sequence when present.
- [ ] Two collect slots sharing `dst` concatenate in pattern order; a collect/scalar mix on one
      `dst` is a BuildError.
- [ ] `x = 1 ; x = 2 ;` parses and runs; `corpus/stmt-sequence-trailing` is a positive case.
- [ ] `[ ]`, `[ a ]`, `[ a, b ]` run; `[ a b ]` and `[ a, b, ]` are ParseErrors — one corpus case
      each.
- [ ] ADR 0068 is written and indexed, ADR 0016's index line marked `superseded by 0068`.
- [ ] `_rule 95 _quote _word /* _bind CMT _word */ _end _macro _end` installs and the comment
      rule works; `_rule 1 _rep _collect _binddefer LINE _end RUNLINE` is still a BuildError, and
      its message names the missing head terminal.
- [ ] `dune test` green and the corpus blessed after **each** package, one cause per diff.

## Open questions

- **`next_is_term` and a slot-led `_opt`** — see Components/`parse.ml`. Not a decision with
  trade-offs, a fact to be read off `Grammar.slot_prec`; P1 answers it and reports.
