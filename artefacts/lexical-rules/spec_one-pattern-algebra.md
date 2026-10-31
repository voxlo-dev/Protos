# Spec — One pattern algebra

Date: 2026-10-31 · Status: approved · Tickets: `T-063`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

`T-058` left two pattern values: `Pat` and `Lex`. `_pattern`/`_opt`/`_rep`/`_alt` pick the kind
from their content, and the syntactic checks run eagerly at `_pattern`. So one notation builds two
values that do not meet. `regex.prs` (`T-059`) and `ebnf.prs` would produce values that only one
layer can use. The kernel is also lopsided: it has a negative atom for characters (`_notchars`)
but none for tokens, and it captures text only below the token. This spec makes one pattern value,
split only where a rule is installed. It gives both layers the same atoms and combinators, and it
records which ops `T-036` can treat as grammar sugar (ADR 0136–0139).

## Scope

- **In:**
  - one pattern value with a neutral element tree, translated at `_rule`/`_lexrule`/`_lexsplit`;
  - the layer checks moved to installation;
  - list splicing into both layers;
  - token sets (`Only W | Except W`) for leads, FOLLOW and anchors;
  - the parse atom `_notword W`, unrestricted in position;
  - `_cap X P` in parse rules;
  - corpus cases;
  - a throwaway probe of `_opt` as `_alt P ε`.
- **Out:**
  - removing `_opt`, `_quote` or `_chars` from the kernel (that is `T-036`; ADR 0139 only
    recommends);
  - strings and comments as lexical rules (`T-062`);
  - regex notation (`T-059`);
  - `_glued` (`T-057`);
  - `_cap` inside `_rep` in either layer.

## Approach

**One value.** `Pat` holds `{ els : pel list; unitlevel : bool }`. A `pel` is a layer-neutral
element: a string, `_chars`/`_notchars`, `_notword`, a slot, `_opt`/`_rep`/`_alt`, `_cap` or
`_quote`. `_pattern` and its kin build `pel`s, flatten nested `_alt` branches and splice
patterns and lists exactly as today. They run only the **layer-neutral checks**: an empty class, an
empty `_notword` set, an `_alt` with fewer than two branches, the `_quote` shape, a `_unit` pattern
spliced into another. Installation translates:

- `_rule` → `Build.pelems_of` → `pelem list`, running every parser check that ran at `_pattern`
  before (opt/rep/alt/quote placement, FOLLOW, dst sorts, body slots) plus the new `_notword` and
  `_cap` checks. It rejects `_chars`/`_notchars`.
- `_lexrule`/`_lexsplit` → `Build.lexels_of` → `lexel list`, running `check_lex`. It rejects slots,
  `_quote`, `_notword` and a `_unit` mark. A string becomes a character sequence.

The parser and the lexer keep their own element types (`pelem`, `lexel`), so their matches stay
exhaustive. The cost is that a shape error surfaces at `_rule`/`_lexrule`, not at `_pattern`.

**Token sets.** Every place that holds "the terminals that may come next" (`alt_leads`,
`rep_leads`, `follow_of`, `anchor.terms`, the lockstep branches) holds a
`tset = Only of string list | Except of string list` instead of a `string list`. Both lists are
sorted and unique. `Except W` is every token that matches no terminal in W. `_notword W` is the
lead `Except W`, a terminal `t` the lead `Only [t]`. Union, membership and disjointness are set
operations:

- `Only a ∪ Except b = Except (b \ a)` and `Except a ∪ Except b = Except (a ∩ b)`;
- `Only a` and `Except b` are disjoint iff `a ⊆ b`, and two `Except`s never are.

A slot-led branch stays the separate default it is today, not a set.

**Gates read the right token.** A terminal lead is seen across newlines (`peek_nl`), as today. A
`_notword` lead is decided on the very next token (`peek`), because a newline is a token it may
match. Where both kinds of branch compete (`_alt`, a diverging group), terminals are tried first,
then the `_notword`-led branch, then the slot-led one, then the empty branch or pattern end.

## Behaviour delta

- **§7 one pattern value:**
  - `_pattern`, `_opt`, `_rep`, `_alt`, `_chars`, `_notchars`, `_notword`, `_cap` and `_quote`
    all yield a pattern. `_typeof` gives 3 for each, and id 9 is gone.
  - A pattern or a list of patterns splices into any pattern. A list of patterns with `_chars`
    elements no longer raises a `BuildError`.
  - Layer errors are `BuildError`s raised by `_rule`, `_ruleright`, `_lexrule` or `_lexsplit`,
    located at that unit:
    - a slot, `_quote`, `_notword` or `_unit` mark under `_lexrule`/`_lexsplit`;
    - `_chars`/`_notchars` under `_rule`;
    - every FOLLOW, gate, rep and alt check.
  - Layer-neutral errors stay at the builder.
  - A `_bindpattern`-style `TPattern` slot accepts every pattern.
- **§3.4 `_notword W`:** W is a string or a list of strings (non-empty).
  - **Matching:** it matches exactly one token whose kind and text match no terminal in W. That
    is any number token, a newline unless `EOL` is in W, and any word not in W. It never skips a
    newline, and at end of input it does not match. It binds nothing; `_cap` around it takes its
    text.
  - **As the lead of an `_opt` body or a `_rep` body:** the gate takes or iterates iff the next
    token matches. FOLLOW behind the gate must be disjoint from `Except W` (FOLLOW ⊆ W), else a
    `BuildError` at install. A `_notword`-led `_rep` in a FOLLOW contributes `Except W`.
  - **As an `_alt` branch lead:** every terminal-led branch's lead must lie in W. No other branch
    may be `_notword`-led or slot-led. An empty branch requires FOLLOW ⊆ W. Each violation is a
    `BuildError`. The rule-group conflict test (`Grammar.conflicts`) applies the same three rules
    to diverging rules of one head.
  - **Behind a slot:** it anchors the slot with `Except W`, and the anchor is closed. The slot's
    fold ends at the first token that is not in W. A newline ends it too when the `_notword`
    matches newlines (`EOL` ∉ W), so the newline is left for the `_notword`. A slot followed by
    `_notword` parses at the loosest precedence, as before a terminal.
  - **As a rule's first element:** a `BuildError` ("a rule needs a head terminal"), as for a
    `_rep`-led pattern.
- **§3.4 `_cap X P` in parse rules:** X is a key, as in lexical rules, and P is one element
  (`_pattern … _end` for several).
  - X binds the exact source text of the tokens P matched. That text runs from the first token's
    `raw` to the last token's `raw`, with the `sep`s in between; it has no leading or trailing
    `sep`. A newline token contributes `"\n"`.
  - X binds `""` when P matched no token, and `Nil` when the `_cap` lies in an `_opt` or `_alt`
    branch that was not taken.
  - In the rule's bindings, the cap comes before the slots inside P. For `check_dst_sorts` it
    counts as a scalar slot.
  - A `_cap` inside `_rep` is a `BuildError`, as in lexical rules.
  - A nud rule's head may lie inside a `_cap`, since role and head are read through it. A led
    rule's leading slot inside a `_cap` is a `BuildError`.
- **`_quote` is unchanged**, edge trimming included. `O _cap X _rep _notword C _end _end C` reads
  the same token span, but X carries no edge whitespace, where `_quote` keeps a delimiter-adjacent
  space except where it trims one.

## Components

- **`lib/types.ml`**
  - `pel = EStr of string | EChars of { cs : int list; neg : bool } | ENotword of string list | ESlot of slot | EOpt of pel list | ERep of pel list | EAlt of pel list list | ECap of string * pel list | EQuote of string * slot * string`.
  - `pattern = { els : pel list; unitlevel : bool }`. The field is renamed from `pels` so the
    compiler finds every use.
  - `pelem` gains `PNotword of string list` (sorted, unique) and `PCap of string * pelem list`.
  - `value` loses `Lex`.
  - `opcode` gains `Notword`.
  - `lexel` is unchanged.
- **`lib/grammar.ml`**
  - `type tset = Only of string list | Except of string list` with
    `tset_union : tset -> tset -> tset`, `tset_mem : tset -> string -> bool`,
    `tset_disjoint : tset -> tset -> bool` and `tset_none = Only []`.
  - `alt_leads : pelem list list -> tset * bool * bool` (leads, slot-led, empty).
  - `rep_leads : pelem list -> tset` and `follow_of : outer:tset -> pelem list -> tset`.
  - `anchor = { terms : tset; closed : bool }`.
  - `branch` gains `Excludes of string list` (a `_notword`-led tail).
  - `same_pelem`: `PNotword` compares the sets. `PCap` compares only the sub-patterns, since the
    name steers nothing, as for slot names.
  - `next_is_term`, `slot_anchor`, `shared_anchor` and `conflicts` work over `tset`s. A `PCap` is
    transparent, as its sub-pattern inlined.
- **`lib/build.ml`**
  - `pelems_of : pel list -> pelem list`. It translates the elements and runs the parser checks,
    which move here from `Eval.eval_syn_pattern`/`check_rep_elem`. It adds:
    - the `_notword` gate/alt checks and the `_cap`-in-`_rep` check;
    - rejection of `_chars`/`_notchars`.
  - `lexels_of : pel list -> lexel list`. It translates the elements, runs `check_lex`, and
    rejects slots, `_quote` and `_notword`.
  - `lexels_of_pelems` goes.
  - `install_rule` reads `Pat { els; unitlevel }` through `pelems_of`, and the role/head
    derivation looks through `PCap`. `pattern_has_slot`, `all_slots` and the check functions
    cover the new `pelem`s.
- **`lib/eval.ml`**
  - `pel_of_value` replaces `pelem_of_value`. `eval_pattern` builds `Pat` only, and
    `eval_items`/`items_lexical`/`eval_lex_pattern`/`eval_syn_pattern`/`mk_lex` go.
  - `Notword` takes a string or a list of strings.
  - `eval_lexrule` reads `Pat` through `Build.lexels_of` and rejects `unitlevel`.
  - `Unitmark` marks any pattern.
  - `type_id` and `sort_name` lose `Lex`.
- **`lib/parse.ml`**
  - `_notword` is in `core_ops` (arity 1).
  - `step` gains `PNotword` and `PCap`. A cap records the token span between the positions
    before and after its sub-walk, and emits the cap binding ahead of the inner ones.
  - `walk_opt`, `walk_rep`, `walk_alt`, `slot_gate`, `diverge` and `terminal_seen` decide over
    `tset`s, with the token reading rule from the Approach.
  - `awaited`/`inherited` go through `tset_mem`. `led_loop` ends a fold at a newline that an
    `Except` anchor matches.
  - `opt_slots`, `absent_bindings`, `reslot`, `erase_typ` and `operator_name` cover `PCap` and
    `PNotword`.
- **`lib/oracle.ml`:** dumps of `Pat` over `pel` and of `PNotword`/`PCap` in rules, and the
  `_notword` opcode name. `out.dict` dumps of stored patterns change format only.
- **`corpus/`:** new cases (package 5). Existing cases change only in `out.dict` dump format and,
  where a layer error moves to `_rule`, its location.

## Strategy

- **Testing:** light-tdd · **e2e:** no (the corpus and `examples/` are the acceptance suite)
- **Test scope:**
  - `Grammar`: the `tset` operations; `alt_leads`/`rep_leads`/`follow_of`/`slot_anchor` with
    `Except`; `conflicts` with `_notword`-led tails; `same_pelem` for the new elements.
  - `Build`:
    - `pelems_of`/`lexels_of` on each element;
    - each moved check now raised at translation;
    - the new `_notword`/`_cap` `BuildError`s;
    - head derivation through `PCap`.
  - Eval:
    - one value (`_typeof`, `TPattern` binds);
    - a pattern and a list of patterns spliced into both a `_rule` and a `_lexrule`;
    - `_unit`/slot/`_notword` rejected by `_lexrule`, `_chars` rejected by `_rule`;
    - a layer error raised at `_rule`, not at `_pattern`.
  - Parse:
    - `_notword` in sequence, as an `_opt`/`_rep` lead (newline crossing, `EOL` in W, number
      tokens), as an `_alt` branch and in a diverging group, and behind a slot (fold end, newline
      end);
    - `_cap` text (inner `sep`s, newline, empty → `""`, untaken → `Nil`, around a slot, around a
      nud head, binding order).
  - Oracle: dump of a `pel` pattern and of a rule with `PNotword`/`PCap`.
  - Test files: extend `test/test_grammar.ml`, `test/test_build.ml`, `test/test_eval.ml`,
    `test/test_parse.ml`, `test/test_oracle.ml` and `test/test_quote.ml` (cap vs quote).
    Old tests that expect a layer `BuildError` at `_pattern` are **rewritten** to expect it at
    `_rule`/`_lexrule`: same error, moved site. Old tests on `Lex` values are rewritten onto
    `Pat`.
- **Smoke script:** —
- **Delegation:** delegated
- **e2e test case:** —

## Implement packages

1. **Contract & tests** — the types, signatures and stubs from **Components**. Stubs raise
   `Failure "not implemented"`: `Build.pelems_of`, `Build.lexels_of`, and the `tset` functions.
   The type changes are threaded through every exhaustive match, so it compiles. Code paths that
   need a stub call it rather than keep old logic. The tests from **Test scope** are written, and
   old-model tests are rewritten, not deleted.
   · ticket: `T-063` · files: `lib/*.ml`, `test/*.ml`
   - [ ] `dune build` succeeds. `dune test` is red, and every unit failure traces to a stub or a
     not-yet-built behaviour (no compile, fixture or assertion-shape error).
   - [ ] The failing-test list is recorded in the report.
2. **One value** — `pel` building in `eval_pattern`. `Build.pelems_of`/`lexels_of` with the moved
   checks and the layer rejections. `install_rule`/`eval_lexrule`/`Unitmark` over `Pat`, and the
   oracle dumps. `_notword`/`_cap` translate to `PNotword`/`PCap`, but the parser need not handle
   them yet. · ticket: `T-063` · files: `lib/eval.ml`, `lib/build.ml`, `lib/oracle.ml`
   - [ ] Package 1's Eval, Build (except the `_notword`/`_cap` checks) and Oracle tests pass, with
     no test edited.
   - [ ] Every test that passed before this spec passes (the rewritten ones included).
   - [ ] The corpus is green after a bless. `git status corpus/` shows only `out.dict` dump-format
     changes and moved error locations, with no `out.stdout` value change.
3. **Token sets and `_notword`** — `Grammar.tset` and every lead/FOLLOW/anchor/branch/conflict
   function over it. The parser's `_notword` step, its gates, `_alt`/diverge choice, and slot
   anchoring with newline ending. The `_notword` checks in `pelems_of`. · ticket: `T-063` ·
   files: `lib/grammar.ml`, `lib/parse.ml`, `lib/build.ml`
   - [ ] Package 1's Grammar tests and its `_notword` Parse/Build tests pass, with no test edited.
   - [ ] Every other test that passed after package 2 still passes, and the corpus is unchanged
     without a bless.
4. **Parse `_cap`** — the `PCap` step with span text and binding order, `Nil`/`""`,
   `absent_bindings`/`opt_slots`/`reslot`, head derivation through `PCap`, and the cap checks in
   `pelems_of`. · ticket: `T-063` · files: `lib/parse.ml`, `lib/build.ml`, `lib/grammar.ml`
   - [ ] Every unit test in `dune test` passes, with no test edited.
5. **Corpus and probe** — new corpus cases:
   - `pattern-one-value`: one stored pattern used by both a `_rule` and a `_lexrule`, a list of
     `_chars` patterns spliced, and `_typeof`.
   - `notword-quote`: a block comment and a delimiter quote written as `_cap`/`_notword` rules
     over several lines, plus a line comment `// _cap C _rep _notword EOL _end` (no trailing
     `EOL`, so the newline stays the unit boundary). Each prints its captured text next to the
     `_quote` equivalent.
   - `notword-alt-slot`: a `_notword` `_alt` branch and a slot ended by `_notword`.
   - `pattern-layer-error`: a `_chars` pattern given to `_rule`, located at the `_rule` line.

   Bless and review `git status corpus/`. Then the **probe**: on a throwaway change, build
   `_opt P` as `_alt P ε` in `pelems_of` and `lexels_of`, run `dune test`, record the result
   (green, or the list of differing cases and why), and revert. · ticket: `T-063` · files:
   `corpus/`, (probe only) `lib/build.ml`
   - [ ] `dune test` is fully green, the corpus included, and every example runs as before.
   - [ ] The bless diff holds only the four new cases.
   - [ ] The report states the probe's result, and `git status` shows the probe reverted.

## Acceptance criteria

- [ ] `Lex` is gone from `lib/`. Every pattern op yields `Pat`, and `_typeof` gives 3.
- [ ] One stored pattern of strings and `_opt`/`_rep`/`_alt` installs as both a `_rule` and a
  `_lexrule`. A list of `_chars` patterns splices into a `_lexrule`.
- [ ] Layer errors come from `_rule`/`_lexrule`/`_lexsplit`, located there. `_pattern` raises
  only the layer-neutral ones.
- [ ] `_notword` works in sequence, as an `_opt`/`_rep` lead, as an `_alt` branch and behind a
  slot, with the stated newline, number and FOLLOW rules, and the conflict rules reject what is
  ambiguous.
- [ ] A parse `_cap` binds the exact span text, `""` or `Nil` per the delta.
- [ ] A block comment and a quote are definable as `_cap`/`_notword` rules (corpus).
- [ ] The whole corpus and every example are green.
- [ ] ADR 0139 carries the `_opt` probe's result.
