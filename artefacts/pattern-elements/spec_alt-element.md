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
  `_rep`, with per-iteration collecting of the taken branch; a nested `_rep` and a terminal-led
  `_rep` right behind another `_rep`, both of which the grammar-level `|` of `ebnf.prs` needs;
  `|` in `ebnf.prs`.
- **Out:** a branch led by `_opt`/`_rep`/`_alt` (except a lone `_alt`, which is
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

`ebnf.prs` cannot split a collected element list at a marker. A bare slot name sits in that list
as a raw key, and every list operation dereferences it. So `|` is a separator in the patterns of
the EBNF rules themselves: `( A { | B } )`, where `A` collects the first part and `B` the further
parts. This needs two core widenings:

4. **A nested `_rep`.** Inside a `_rep` body, an inner `_rep` yields one element per outer
   iteration: a new node `NSeq of node list` holding that iteration's collected nodes. The list
   is never inspected. Each part's list goes into a `_pattern … _end` as a branch and folds with
   `_alt ACC B _end`.
5. **A terminal-led `_rep` right behind a `_rep`.** It is no longer undecidable, since the first
   `_rep` stops at the second's lead.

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
  - through a `_rep`: its leads (if terminal-led) plus what follows the `_rep`;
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
  Collect slots sharing a `dst` gather into one sequence in iteration order.
- **Nested `_rep`:** a `_rep` may sit inside a `_rep` body, also inside an `_alt` branch or an
  `_opt` there.
  - Each outer iteration, the inner `_rep` contributes one element per collect slot: the sequence
    of that iteration's matches, which may be empty.
  - A slot's element sort stays what its keyword says: `_collect _bind X` collects `listof nil`,
    and `nil` holds a list (ADR 0070).
  - A body-final slot or `_rep` of a terminal-led body stops at the stop, and also at the body's
    own lead, which opens the next iteration.
- **`_rep` behind `_rep`:** two adjacent `_rep`s are allowed when the second is terminal-led, or
  led by an `_alt` with only terminal-led branches. FOLLOW reads a `_rep` in the tail as its
  leads plus what follows it, where it was transparent before. The second `_rep` still being
  slot-led is a `BuildError`. A body led by an `_alt` (`{ "a" | "b" }`) works like this:
  - all branches terminal-led: it gates positively on the lead set, like a terminal-led body;
  - with a slot-led branch: it is gated like a slot-led body;
  - with an empty branch: it is a `BuildError`, because an iteration might consume nothing.
  
  Such a body counts as consuming. An `_opt` led by an `_alt` is rejected, as one led by an `_opt`
  is.
- **Rule groups:** `_alt` is a `Gated` element. Two rules diverging on an `_alt` conflict, as on an
  `_opt`. Two `_alt`s are parser-equal when their branches are, in order.
- **§9, `ebnf.prs`:** `|` separates alternatives in a sequence, a group `( )`, an option `[ ]` and
  a repetition `{ }`. A sequence binds tighter than `|`. Nested repetitions (`{ " a " { X } }`)
  work. `ebnf " a " ( " b " | " c " X ) end` is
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
- Nested `_rep` (packages 4–5):
  - `lib/types.ml`: `node` gets `NSeq of node list`. It evaluates to a `nil`-tagged sequence
    of its elements, each `eval_node`d, with no coercion, so raw keys stay keys. `guard`
    passes it.
  - `lib/parse.ml`, `step`'s `PRep` arm: under `~rep` other than `Outside`, each inner
    `BCollect (s, ns)` becomes `BVal (s, NSeq ns)`, so the outer `walk_rep` appends one element.
    `walk_rep`: a terminal-led body (`Separated`) walks with `~outer:(lead @ stop)`.
  - `lib/grammar.ml`, `follow_of`: `PRep` in the tail gives its leads (from `branch_of`, or
    `alt_leads` for an `_alt`-led body) plus `follow_of rest`. `slot_anchor` follows the same
    rule. Its `closed` stays what the anchor behind the `_rep` says: a mandatory terminal there
    still keeps the unit open across a newline.
  - `lib/build.ml`, `check_follow`: `PRep _ :: PRep _` passes when the second is led by a
    terminal or an all-terminal `_alt`. `lib/eval.ml`, `Rep` checks: drop "nested _rep is out of
    scope".
  - Every `node` match gets `NSeq` (eval, the oracle dump, `guard`).
- `examples/ebnf.prs`:
  - the sequence, group, option and repetition patterns take the shape
    `<open> _rep _collect _bindraw A _end _rep _word | _rep _collect _bindraw B _end _end <close>`;
  - a fold macro: no `B` → today's `_pattern A _end`, else `_alt` over `_pattern A _end` and each
    `_pattern _nth B i _end`;
  - the header comment drops "keine Alternative".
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
  - Nested `_rep` (package 4):
    - `test_grammar`: `follow_of` and `slot_anchor` through a terminal-led `_rep`;
    - `test_build`: a nested `_rep` is admitted; `_rep` behind `_rep` is admitted when the second
      is terminal-led and rejected when it is slot-led. **Rewrite** any test asserting "nested
      `_rep` is out of scope" or "two adjacent `_rep`s" for the terminal-led case;
    - `test_parse`: a nested `_rep` binds one `NSeq` per outer iteration, including empty ones; an
      inner slot-led `_rep` stops at the outer body's lead; the first `_rep` stops at the second's
      lead;
    - `test_eval`: `NSeq` keeps raw keys raw, and a nested collect binds a list of lists.
  - `corpus/`: a new case `alt-element`, covering core `_alt` and `_alt` in `_rep`, extended in
    package 5 with a nested `_rep`. The `ebnf` case gains `|` (group, option, repetition, top
    level) and a nested `{ }`.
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
4. **Contract & tests: nested `_rep`** — the `NSeq` node and its arms in every exhaustive match
   (`failwith "T-044"` stubs where logic belongs), plus the nested-`_rep` tests per Test scope and
   the rewritten old-model tests · ticket: `T-044` · files: `lib/types.ml`, every `node` match,
   `test/`
   - [ ] `dune build` compiles. `dune test` is red only from the new tests, and the report lists
     them.
   - [ ] Every old test and corpus case is still green, unless it was rewritten.
5. **Nested `_rep`** — `NSeq` evaluation, the `PRep` arm under `~rep`, the `Separated` body's
   outer, `follow_of`/`slot_anchor` through a terminal-led `_rep`, and the relaxed `check_follow`
   and `Rep` checks · ticket: `T-044` · files: `lib/parse.ml`, `lib/grammar.ml`, `lib/build.ml`,
   `lib/eval.ml`, `corpus/alt-element/`
   - [ ] Package 4's tests are green, and so is the full suite.
   - [ ] `alt-element` gains a nested `_rep`, is re-blessed and checked by hand.
6. **`|` in ebnf.prs** — the separator-shaped element patterns, the fold macro, and the `ebnf`
   corpus case extended · ticket: `T-044` · files: `examples/ebnf.prs`, `corpus/ebnf/`
   - [ ] `ebnf " a " ( " b " | " c " X ) end`, `[ " x " | Y ]`, `{ " a " | " b " }`, a top-level
     `A | B` (as a value) and `{ " a " { X } }` build the core patterns above. Rules installed from
     them parse.
   - [ ] Every corpus case and every example is green. A re-bless changes only the expected
     prelude text in the dict dumps, and `git status corpus/` is checked.

## Acceptance criteria

- [ ] `_alt` chooses LL(1) on all four paths, and the absent branches bind `Nil` or empty.
- [ ] The rejected shapes are `BuildError`s at install.
- [ ] A shared `dst` binds the taken branch's value.
- [ ] `_opt`/`_rep` in front of an `_alt` gate and stop on its leads, and a slot in front of an
  `_alt` is anchored by them.
- [ ] `_alt` inside `_rep` collects in iteration order.
- [ ] A nested `_rep` yields one sequence per outer iteration, and a terminal-led `_rep` may follow
  a `_rep`.
- [ ] `ebnf.prs` offers `|`.
- [ ] `dune test` is green: the unit tests, the whole corpus, and every example.
