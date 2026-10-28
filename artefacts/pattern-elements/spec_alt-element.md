# Spec — A choice element `_alt` in patterns

Date: 2026-10-28 · Status: approved · Tickets: `T-044`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

A pattern has no union. Alternation exists only between whole rules (a rule group, ADR 0093), so
`{ "a" | "b" }` cannot be written, and `ebnf.prs` cannot offer `|`. ADR 0127 fixes the direction:
a sub-pattern `_alt … _end`, chosen LL(1) by each branch's first token. This spec settles its open
points.

## Scope

- **In:** the `_alt` element (build, checks, parse, binding); a set-valued FOLLOW; `_alt` inside
  `_rep`, with per-iteration collecting of the taken branch; `|` in `ebnf.prs`.
- **Out:** a nested `_rep`; a branch led by `_opt`/`_rep`/`_alt` (except a lone `_alt`, which is
  flattened); `_quote` inside `_alt` (as inside `_opt`/`_rep`); more lookahead or backtracking.

## Approach

`_alt` reuses the selection a rule group already makes at its divergence (`Parse.diverge`): a
terminal-led branch whose lead stands next, else the one slot-led branch under `slot_gate`, else
the one empty branch. A pattern stores it as `PAlt of pelem list list`. Absent branches bind like a
skipped `_opt`.

Three existing mechanisms widen to carry it:

1. **FOLLOW becomes a set.** `Grammar.follow_of` returns `string list` (`[]` = none, the unit
   ends). An `_opt`/`_rep` in front of an `_alt` stops at any branch lead. `_opt`'s gate,
   `_rep`'s stop and `slot_gate` test membership.
2. **Anchors (ADR 0126)** see through `_alt`: a slot in front of one waits for every branch lead.
3. **`walk_rep` collects only the taken branch's slots** per iteration. Slots that share a `dst`
   share one buffer, so the iteration order holds.

`ebnf.prs` gets an element rule `|` that yields a marker. The sequence, group, option and
repetition macros split their element list at the marker and fold the parts with `_alt ACC B _end`.

## Behaviour delta

- **§3.4, `_alt <branch> … _end`:** a sub-pattern, `_end`-closed. **Each operand is one branch**,
  and a branch of several elements is a `_pattern … _end`. An operand's value becomes its branch
  the way any pattern element does: a string is a terminal, a bind is a slot, a key is a slot, a
  list and a pattern splice. A branch that is a lone `_alt` is flattened into the outer one
  (alternation is associative). It takes at least two branches.
- **Choice (LL(1)):** in order:
  1. a terminal-led branch whose lead is the next token (across a newline, like `_opt`);
  2. else the slot-led branch, if `slot_gate` admits the next token against the `_alt`'s FOLLOW;
  3. else the empty branch;
  4. else a `ParseError` naming the expected leads.

  Allowed: terminal-led branches with distinct leads, at most one slot-led branch, and at most one
  empty branch. Two branches with the same lead, two slot-led ones, two empty ones, and a branch
  led by `_opt`/`_rep`/`_alt`/`_quote`/`_lead` are a `BuildError`. A `_bindbody` slot inside
  `_alt` is a `BuildError`, as it is inside `_opt`/`_rep`.
- **Binding:** the slots of the branches not taken bind `Nil`, or the empty sequence for a
  `_collect` slot.
- **A shared `dst`:** an absent slot never overwrites a present slot of the same `dst` in one
  match. `"a" X | "b" X` binds `X` from whichever branch was taken. This holds for `_opt` too.
  Two present scalar slots still mean the last one wins.
- **FOLLOW (§3.4):** FOLLOW is a set of terminals. Behind an `_opt`/`_rep` it holds:
  - a following terminal or `_quote` opener;
  - a following `_alt`'s branch leads, plus the FOLLOW behind that `_alt` if it has an empty
    branch;
  - through a `_rep`: what follows the `_rep`;
  - at the end of the pattern: the enclosing FOLLOW.
  
  A slot, a slot-led `_alt` or an `_opt` there stays undecidable (`BuildError`). `_opt` enters on
  its lead or, if slot-led, when the next token is not in the set. `_rep` stops on any member.
- **Anchors (ADR 0126):** a slot directly in front of an `_alt` waits for every branch lead. With
  an empty branch, it also waits for the anchoring terminals behind the `_alt`. The anchor is
  closed only when the `_alt` has no empty branch. A slot-led branch gives no anchor, as a
  slot-led `_opt` does. `next_is_term` holds for an `_alt` without a slot-led branch, so an empty branch counts as a
  terminal-led `_opt` does.
  A slot at a branch's end inherits the `_alt`'s FOLLOW as its `outer`.
- **Inside `_rep`:** a `_rep` body may hold an `_alt` (its slots `_collect`, like every rep slot)
  and an `_opt` with `_collect` slots. Each iteration appends only the slots that were present.
  Collect slots sharing a `dst` gather into one sequence in iteration order. A nested `_rep` stays
  a `BuildError`. A body led by an `_alt` (`{ "a" | "b" }`) works like this:
  - all branches terminal-led: it gates positively on the lead set, like a terminal-led body;
  - with a slot-led branch: it is gated like a slot-led body;
  - with an empty branch: it is a `BuildError`, because an iteration might consume nothing.
  
  Such a body counts as consuming. An `_opt` led by an `_alt` is rejected, as one led by an `_opt`
  is.
- **Rule groups:** `_alt` is a `Gated` element. Two rules diverging on an `_alt` conflict, as on an
  `_opt`. Two `_alt`s are parser-equal when their branches are, in order.
- **§9, `ebnf.prs`:** `|` separates alternatives in a sequence, a group `( )`, an option `[ ]` and
  a repetition `{ }`. A sequence binds tighter than `|`. `ebnf " a " ( " b " | " c " X ) end` is
  `_pattern a _alt b _pattern c _bind X _end _end _end`. `|` is reserved inside `ebnf … end`.

## Components

- `lib/types.ml`: `pelem` gets `PAlt of pelem list list`, and `opcode` gets `Alt`.
- `lib/lex.ml`: `_alt` is an `_end` opener (`is_end_opener`).
- `lib/grammar.ml`
  - `follow_of ~(outer : string list) pels : string list`. It gets the arms for `PAlt`: the leads,
    plus `outer`/the rest for an empty branch, and `BuildError` for a slot-led one.
  - `alt_leads : pelem list list -> string list * bool * bool`: the terminal leads, whether there
    is a slot-led branch, and whether there is an empty branch. Shared by `follow_of`,
    `next_is_term`, `slot_anchor` and the parser.
  - `slot_anchor ~(outer : string list)` and `next_is_term` get the `PAlt` arms. `same_pelem`
    gets one too. `branch_of`: `PAlt` → `Gated`.
  - `conflicts`' `gate_follow` compares sets.
- `lib/build.ml`
  - `check_follow ~outer` recurses into the branches with the `_alt`'s FOLLOW. `all_slots`,
    `check_body_slots` (no body slot in a branch) and `pattern_has_slot` get the `PAlt` arms.
  - New `check_alt : pelem list list -> unit`, the branch rules above.
- `lib/eval.ml`
  - `eval_pattern Alt`: each operand node goes through `pelem_of_value` to become one branch.
    A branch equal to `[ PAlt bs ]` is flattened. Then `check_alt`, and the result is
    `Pat { pels = [ PAlt branches ] }`.
  - The `Rep` checks admit `PAlt` (rep slots stay `_collect`) and an `_opt` with collect slots.
  - The binder (`NRule` arm): a `` `Nil `` fills its `dst` only if no present slot bound it in
    this match.
  - Every `opcode` match gets `Alt` beside `Opt`.
- `lib/parse.ml`
  - `parse_pattern_block` maps `_alt` to `Alt`. `erase_typ`, `operator_name` and `opt_slots`
    get their `PAlt` arms. In `step`, `PAlt bs` → `walk_alt st r bs ~follow:(follow_of ~outer rest)`.
  - New `walk_alt st r branches ~follow`: it chooses as in the delta. It walks the taken branch
    with `~outer:follow` under the caller's `~rep` mode. It returns the bindings in branch order,
    the absent ones from `absent_bindings`.
  - `walk_opt ~follow`, `walk_rep ~stop` and `slot_gate ~follow` take `string list`.
  - `walk_rep`: per iteration, a `BVal` appends to its `dst`'s buffer. A `BCollect (_, [])` or a
    `BNil` appends nothing. One buffer per distinct `dst`, which the first slot of that `dst`
    returns. The others return `[]`, so the binder's concatenation keeps the order.
- `examples/ebnf.prs`: an `EB_BAR` element rule, a split-and-fold macro, and a new
  `_rule`/`_unrule` pair. The header comment drops "keine Alternative".
- `docs/proscript.md` (the EBNF table) gets the `|` row at the docs step. `konzept.md` §3.4 is
  folded at `close-sprint`.

## Strategy

- **Testing:** light-tdd · **e2e:** no
- **Test scope:**
  - `test/test_grammar.ml`:
    - `follow_of` with an `_alt` behind an `_opt`/`_rep`, with and without an empty branch;
    - `slot_anchor` and `next_is_term` in front of an `_alt`;
    - `same_pelem`, and a conflict on an `_alt` divergence.
  - `test/test_build.ml`:
    - the `check_alt` rejections;
    - a body slot in `_alt`;
    - flattening a lone `_alt`;
    - `_alt` and an `_opt` with collect slots now admitted in `_rep`. **Rewrite** the existing
      test that asserts "an `_opt` with a slot inside `_rep` is a `BuildError`" (line ~121): it
      asserts the old rule.
  - `test/test_parse.ml`:
    - each choice path (terminal, slot-led, empty, error);
    - absent bindings;
    - a slot anchored by an `_alt`;
    - `_opt` stopping at an `_alt` lead;
    - `_alt` inside `_rep` with a shared-`dst` order.
  - `test/test_eval.ml`: a shared `dst` binds the taken branch, and an absent `_opt` slot no longer
    overwrites a present one.
  - `corpus/`: a new case `alt-element`, covering core `_alt` and `_alt` in `_rep`. The `ebnf` case
    gains `|` (group, option, repetition, top level).
- **Smoke script:** —
- **Delegation:** delegated

## Implement packages

1. **Contract & tests** — `PAlt`/`Alt` in the types and every exhaustive match (`failwith "T-044"`
   stubs where logic belongs), the `string list` FOLLOW signatures, the `walk_alt`, `alt_leads` and
   `check_alt` stubs, the tests per Test scope, and the rewritten old-model test · ticket: `T-044` ·
   files: everything under Components except `examples/`, plus `test/`
   - [ ] `dune build` compiles, and no wildcard arm swallows `PAlt`.
   - [ ] `dune test` is red only from the new tests, and only on the stubs. The list of failing
     tests is in the report.
   - [ ] The existing behaviour stays green: every old test and every corpus case still passes,
     because the set-valued FOLLOW is a pure re-typing.
2. **Grammar & build** — `follow_of`, `alt_leads`, `slot_anchor`, `next_is_term`, `same_pelem`,
   `conflicts`, `check_follow`, `check_alt`, `eval_pattern Alt` with flattening, and the relaxed
   `Rep` checks · ticket: `T-044` · files: `lib/grammar.ml`, `lib/build.ml`, `lib/eval.ml`
   (`eval_pattern`)
   - [ ] The `test_grammar` and `test_build` tests from package 1 are green.
3. **Parse & bind** — `walk_alt`, the set-valued `walk_opt`/`walk_rep`/`slot_gate`, the per-`dst`
   rep buffers, and the binder's no-overwrite rule · ticket: `T-044` · files: `lib/parse.ml`,
   `lib/eval.ml` (the `NRule` arm)
   - [ ] The `test_parse` and `test_eval` tests from package 1 are green, and so is the full suite.
   - [ ] A new corpus case `alt-element` is blessed and checked by hand.
4. **`|` in ebnf.prs** — the element rule, split-and-fold, and the corpus `ebnf` case extended ·
   ticket: `T-044` · files: `examples/ebnf.prs`, `corpus/ebnf/`
   - [ ] `ebnf " a " ( " b " | " c " X ) end`, `[ " x " | Y ]`, `{ " a " | " b " }` and a top-level
     `A | B` build the core patterns above, and rules installed from them parse.
   - [ ] Every corpus case and every example is green. A re-bless changes only the expected
     prelude text in the dict dumps, and `git status corpus/` is checked.

## Acceptance criteria

- [ ] `_alt` chooses LL(1) on all four paths, and the absent branches bind `Nil` or empty.
- [ ] The rejected shapes are `BuildError`s at install.
- [ ] A shared `dst` binds the taken branch's value.
- [ ] `_opt`/`_rep` in front of an `_alt` gate and stop on its leads, and a slot in front of an
  `_alt` is anchored by them.
- [ ] `_alt` inside `_rep` collects in iteration order.
- [ ] `ebnf.prs` offers `|`.
- [ ] `dune test` is green: the unit tests, the whole corpus, and every example.
