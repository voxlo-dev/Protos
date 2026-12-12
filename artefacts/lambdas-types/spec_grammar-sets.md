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
  `_activate H`/`_deactivate H` on a handle (`_deactivate` creates a missing ruleset off, owned by the
  current one), `_ruleset` yielding the handle it leaves, `_rules NAME` (its rules as a grammar, NIL when
  missing); `ebnf.prs`/`regex.prs` grammars as rulesets; EBNF `in G X` / `collect in G X`; ProScript
  `ruleset NAME with { … }`, `activate H`, `deactivate H`; `examples/brainfck.prs` on them.
- **Out:** a value-only variant of the lexical forms (a ruleset block covers it); switching back when an
  error unwinds through a `ruleset` block; a bracket word in coreutils (`_ruleset` yielding the previous
  handle is the bracket).

## Approach

**T-111.** Three more rules in ProScript's `rule` group: `rule` followed by the terminal `token`,
`split` or `skip` — a terminal before the slot-led rest, so the group stays LL(1) and none of the three
words is reserved. Each builds its rule and hands it to `_set`, exactly like syntax `rule`. The action is
an optional `run { … }`; without it the action is `NIL`.

**T-112 (ADR 0199).** A ruleset is on or off, and `_set` follows the current ruleset's state: on files and
activates, off only files. coreutils keeps the filing macro the rules `_exec` by key (`_CU_SET_M`) in step
with the current ruleset whenever it or its state changes, so `_set` pays nothing per call.
`_activate`/`_deactivate` on a handle (a string-sorted dispatch rule beside the kernel words) toggle a
whole ruleset, and `_deactivate` of a missing one creates it off; `_ruleset` yields the handle it leaves,
so any section can switch to a ruleset and back; `_rules` hands a list to `_bindin`. ProScript's
`ruleset NAME with { … }` is that bracket, creating a missing ruleset off. The notation modules build `ebnf` and `regex` this way, owned by their module, so unloading the
module drops them. EBNF gains `in G X` so a `_bindin` slot is written in ebnf; the lexical action yields a
marker the fold resolves, since an action is pure.

## Behaviour delta

**ProScript ([proscript](../../docs/behaviour/proscript.md)).**
- `rule token P` / `rule token P run { … }` build `_lexrule P ACT`, `rule split P [run { … }]`
  `_lexsplit P ACT`, `rule skip P` `_lexskip P`; P any lexical pattern value (`regex … end`, a key); ACT
  the block, else `NIL`. Each goes through `_set` like syntax `rule` and yields the rule.
- `token`, `split`, `skip` are terminals only after `rule`; as names they stay free.
- `ruleset NAME with { … }` runs the block with NAME as the current ruleset, created off if missing (an
  existing one keeps its state), switches back and yields `_rules NAME`. `activate H` / `deactivate H` turn a ruleset on and off.

**EBNF ([notations](../../docs/behaviour/notations.md)).**
- `in G X` is a `_bindin` slot X under the grammar in the key G, `collect in G X` its `_collect` form; G is
  read when the `ebnf … end` pattern is built.
- `ebnf.prs` and `regex.prs` keep their grammars in the off rulesets `ebnf` and `regex`.

**Rulesets ([coreutils](../../docs/behaviour/coreutils.md#rulesets)).**
- A ruleset is on or off. An on ruleset's rules are active; an off one's exist only as its list.
- `_set` (and `_comment`, `_tokengroup`, `_tokensingle`) files its rule in the current ruleset and
  activates it only when that ruleset is on; it yields the rule.
- `_ruleset NAME` makes NAME current, created on if missing; an existing one keeps its rules and state.
  It yields the handle current before, so a section switches back with `_ruleset` of it; reopening adds.
- `_activate H` turns the off ruleset H on (its rules activate in the caller's scope); on an on or missing
  one it is a RunError. `_deactivate H` turns the on ruleset H off and creates a missing one off; on an off
  one it is a RunError.
- A ruleset `_deactivate` creates belongs to the ruleset current at that moment: `_unload` of the owner
  drops it too. A rule or a list
  goes to the kernel's words as before.
- `_rules NAME` yields the rules of ruleset NAME, on or off, in filing order.
  The list is a grammar value for `_bindin`, `_parse`, `_activate`; a missing one yields NIL.
- `_unload HANDLE` drops a ruleset of either state, deactivating only what is active; a missing one is a
  RunError.
- `_import` of a module turns it on again when it was turned off; a module loads on, whatever is current.

## Components

- `kernel/coreutils.prs` — ruleset manager: off mark `"_RD <name>"`, `_CU_STATE_M`, `_CU_MODE_M`
  (`_CU_SET_M` = `_CU_LIVE_M` or `_CU_FILE_M`), owner lists `"_GO <name>"`, `_CU_UNLOAD_M` as a worklist;
  module manager `_CU_ENTER_M`/`_CU_LEAVE_M`/`_CU_REVEAL_M`; words `_ruleset` (yields the previous handle),
  `_rules`, `_activate`/`_deactivate` (string sort).
- `kernel/ebnf.prs`, `kernel/regex.prs` — grammars created by `_deactivate`, written between `_ruleset` and
  the switch back, `_set` instead of `_append`;
  EBNF `in` elements and `_EB_RES_M`.
- `examples/proscript.prs` — `rule token|split|skip`, `ruleset NAME with { … }`, `activate`, `deactivate`.
- `examples/brainfck-mixed.prs` — a ruleset `brainfck` that turns ProScript into Brainf*ck while on: the command
  chars split, every command a rule that runs itself and then the rest of its line; ProScript's `+=`, `++`, list
  literals break while it is on and come back whole after `deactivate`.
- `examples/brainfck.prs` — `BF_G = ruleset "brainfck" with { … }` and the interpreter `bfrun`; the takeover
  rule in `ruleset "bf" with { … }`, turned on around the `bf … end` section.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** the three lexical forms in `test/protos/proscript-expr.prs`; the ruleset states — off
  filing, additive reopen, switching back via `_ruleset`, `_rules` as a `_bindin` grammar, `_set` following the
  state, toggling, ownership on unload, the RunErrors — in `test/protos/coreutils.prs`; `ruleset … with`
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
2. **Rulesets on and off, ruleset blocks** · ticket: `T-112` · files: `kernel/coreutils.prs` (ruleset and
   module manager, surface), `examples/proscript.prs`, `examples/brainfck.prs`, `test/protos/coreutils.prs`,
   `test/protos/proscript-expr.prs`
   - [x] every rule of the Behaviour delta's Rulesets list holds, each covered by a test
   - [x] `ruleset NAME with { … }` files ProScript `rule` and the lexical forms off and yields the list; `activate`/`deactivate` toggle it
   - [x] `ebnf.prs` and `regex.prs` build their grammars as rulesets
   - [x] `examples/brainfck.prs` uses no core op, its takeover ruleset is toggled, output unchanged
   - [x] its takeover rule is `rule ebnf "bf" collect in BF_G PROG "end" end …`, through EBNF's `in` element
         (`kernel/ebnf.prs`, tested in `test/protos/notations.prs`)

## Acceptance criteria

- [x] All Behaviour-delta rules covered by tests; full `dune test --force` green
- [x] `examples/brainfck.prs` writes its grammar with ProScript `rule` and the lexical forms inside a
      `ruleset` block
- [x] Bubblesort n=200 via `bench/bench.py` stays within noise of 0.189 s (same-session, interleaved against `33d83770`: 0.190 → 0.195 s, load 0.089 → 0.095 s)
