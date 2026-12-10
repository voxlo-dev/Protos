# Spec — Lexical rules in ProScript, rulesets on and off

Date: 2026-12-10 · Status: done · Tickets: `T-111`, `T-112`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

ProScript's `rule` writes syntax rules only: a literal, a token split or a comment drops to the core
`_lexrule`/`_lexsplit`/`_lexskip`. And `_set` activates every rule it files, so a grammar for `_bindin`
is built by hand from core constructors (`BF_G = [ … ]`, `_EB_G`, `_RX_G` as `_append` chains), while a
ruleset that should hold only for a while is loaded and unloaded. Both are one thing: a ruleset, written
once, then read through `_bindin` or turned on and off.

## Scope

- **In:** ProScript `rule token|split|skip`; a ruleset state *on*/*off* that `_set` follows; coreutils
  `_grammar NAME` … `_endgrammar` (current ruleset, created off, stacked), `_rules NAME` (its rules as a
  grammar), `_activate H`/`_deactivate H` on a handle; grammars owned by the ruleset current at their
  creation; `ebnf.prs`/`regex.prs` grammars as rulesets; EBNF `in G X` / `collect in G X`; ProScript
  `grammar NAME with { … }`, `activate H`, `deactivate H`; `examples/brainfck.prs` on them.
- **Out:** a value-only variant of the lexical forms (a grammar block covers it); closing an open grammar
  when an error unwinds through its block.

## Approach

**T-111.** Three more rules in ProScript's `rule` group: `rule` followed by the terminal `token`,
`split` or `skip` — a terminal before the slot-led rest, so the group stays LL(1) and none of the three
words is reserved. Each builds its rule and hands it to `_set`, exactly like syntax `rule`. The action is
an optional `run { … }`; without it the action is `NIL`.

**T-112 (ADR 0199).** A ruleset is on or off, and `_set` follows the current ruleset's state: on files and
activates, off only files. coreutils keeps the filing macro the rules `_exec` by key (`_CU_SET_M`) in step
with the current ruleset whenever it or its state changes, so `_set` pays nothing per call. `_grammar` is
the bracket that makes a ruleset current, created off; `_activate`/`_deactivate` on a handle (a
string-sorted dispatch rule beside the kernel words) toggle a whole ruleset; `_rules` hands its list to
`_bindin`. The notation modules build `ebnf` and `regex` this way, owned by their module, so unloading the
module drops them. EBNF gains `in G X` so a `_bindin` slot is written in ebnf; the lexical action yields a
marker the fold resolves, since an action is pure.

## Behaviour delta

**ProScript ([proscript](../../docs/behaviour/proscript.md)).**
- `rule token P` / `rule token P run { … }` build `_lexrule P ACT`, `rule split P [run { … }]`
  `_lexsplit P ACT`, `rule skip P` `_lexskip P`; P any lexical pattern value (`regex … end`, a key); ACT
  the block, else `NIL`. Each goes through `_set` like syntax `rule` and yields the rule.
- `token`, `split`, `skip` are terminals only after `rule`; as names they stay free.
- `grammar NAME with { … }` runs the block with NAME as the current ruleset, created off, and yields
  `_rules NAME`. `activate H` / `deactivate H` turn a ruleset on and off.

**EBNF ([notations](../../docs/behaviour/notations.md)).**
- `in G X` is a `_bindin` slot X under the grammar in the key G, `collect in G X` its `_collect` form; G is
  read when the `ebnf … end` pattern is built.
- `ebnf.prs` and `regex.prs` keep their grammars in the off rulesets `ebnf` and `regex`.

**Rulesets ([coreutils](../../docs/behaviour/coreutils.md#rulesets)).**
- A ruleset is on or off. An on ruleset's rules are active; an off one's exist only as its list.
- `_set` (and `_comment`, `_tokengroup`, `_tokensingle`) files its rule in the current ruleset and
  activates it only when that ruleset is on; it yields the rule.
- `_ruleset NAME` makes NAME current, created on if missing; an existing one keeps its rules and state.
- `_grammar NAME` makes NAME current, created off if missing, until the matching `_endgrammar`, which brings
  back the ruleset before it. Grammars nest; a rule is filed in the innermost only; reopening adds to it.
- A ruleset `_grammar` creates belongs to the ruleset current at that moment: `_unload` of the owner drops
  it too.
- `_activate H` turns the off ruleset H on (its rules activate in the caller's scope), `_deactivate H` the on
  ruleset H off; either on a ruleset in the other state, or a missing one, is a RunError. A rule or a list
  goes to the kernel's words as before.
- `_rules NAME` yields the rules of ruleset NAME, on or off, in filing order; a missing one is a RunError.
  The list is a grammar value for `_bindin`, `_parse`, `_activate`.
- `_unload HANDLE` drops a ruleset of either state, deactivating only what is active; a missing one is a
  RunError. `_endgrammar` with no grammar open is a RunError.
- `_import` of a module turns it on again when it was turned off; a module loads on, also inside a grammar.

## Components

- `kernel/coreutils.prs` — ruleset manager: off mark `"_RD <name>"`, `_CU_STATE_M`, `_CU_MODE_M`
  (`_CU_SET_M` = `_CU_LIVE_M` or `_CU_FILE_M`), owner lists `"_GO <name>"`, `_CU_UNLOAD_M` as a worklist;
  module manager `_CU_ENTER_M`/`_CU_LEAVE_M`/`_CU_REVEAL_M`; words `_ruleset`, `_grammar`, `_endgrammar`,
  `_rules`, `_activate`/`_deactivate` (string sort).
- `kernel/ebnf.prs`, `kernel/regex.prs` — grammars in `_grammar … _endgrammar`, `_set` instead of `_append`;
  EBNF `in` elements and `_EB_RES_M`.
- `examples/proscript.prs` — `rule token|split|skip`, `grammar NAME with { … }`, `activate`, `deactivate`.
- `examples/brainfck.prs` — `BF_G = grammar "brainfck" with { … }`, the takeover rule in
  `grammar "bf" with { … }`, turned on around the `bf … end` section.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** the three lexical forms in `test/protos/proscript-expr.prs`; the ruleset states — off
  filing, additive reopen, nesting innermost-only, `_rules` as a `_bindin` grammar, `_set` following the
  state, toggling, ownership on unload, the RunErrors — in `test/protos/coreutils.prs`; `grammar … with`
  and `activate`/`deactivate` in `test/protos/proscript-expr.prs`; EBNF `in` in `test/protos/notations.prs`;
  `test/protos/examples.prs` pins brainfck's output.
- **Smoke script:** —
- **Delegation:** inline

## Implement packages

1. **Lexical forms in ProScript** · ticket: `T-111` · files: `examples/proscript.prs` (rule
   definitions), `test/protos/proscript-expr.prs`
   - [x] `rule token regex … end run { … }` installs a literal whose action makes the value; without
         `run` it only cuts
   - [x] `rule split …` and `rule skip …` install a split and a trivia rule; each form yields its rule
   - [x] `skip = 1` still works as an assignment
2. **Rulesets on and off, grammar blocks** · ticket: `T-112` · files: `kernel/coreutils.prs` (ruleset and
   module manager, surface), `examples/proscript.prs`, `examples/brainfck.prs`, `test/protos/coreutils.prs`,
   `test/protos/proscript-expr.prs`
   - [x] every rule of the Behaviour delta's Rulesets list holds, each covered by a test
   - [x] `grammar NAME with { … }` files ProScript `rule` and the lexical forms off and yields the list; `activate`/`deactivate` toggle it
   - [x] `ebnf.prs` and `regex.prs` build their grammars as rulesets
   - [x] `examples/brainfck.prs` uses no core op, its takeover ruleset is toggled, output unchanged
   - [x] its takeover rule is `rule ebnf "bf" collect in BF_G PROG "end" end …`, through EBNF's `in` element
         (`kernel/ebnf.prs`, tested in `test/protos/notations.prs`)

## Acceptance criteria

- [x] All Behaviour-delta rules covered by tests; full `dune test --force` green
- [x] `examples/brainfck.prs` writes its grammar with ProScript `rule` and the lexical forms inside a
      `grammar` block
- [x] Bubblesort n=200 via `bench/bench.py` stays within noise of 0.189 s (same-session, interleaved against `33d83770`: 0.190 → 0.195 s, load 0.089 → 0.095 s)
