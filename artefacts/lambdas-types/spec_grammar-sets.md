# Spec — Lexical rules in ProScript and dormant rulesets as grammars

Date: 2026-12-10 · Status: done · Tickets: `T-111`, `T-112`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

ProScript's `rule` writes syntax rules only: a literal, a token split or a comment drops to the core
`_lexrule`/`_lexsplit`/`_lexskip`. And every rule a program files is activated at once, so a
sub-language read through `_bindin` builds its grammar by hand from core constructors
(`BF_G = [ … ]` in `examples/brainfck.prs`); ProScript's `rule` cannot write one at all.

## Scope

- **In:** ProScript `rule token|split|skip`; a ruleset state *live*/*dormant*; coreutils
  `_grammar NAME` … `_endgrammar` (open a dormant ruleset for writing, stacked), `_rules NAME`
  (a ruleset's rules as a list); `_ruleset` on a dormant set activates it; `_unload` on both states;
  ProScript `grammar NAME with { … }`; `examples/brainfck.prs` rewritten on them.
- **Out:** a value-only variant of the lexical forms (building inside a grammar block covers it);
  closing an open grammar when an error unwinds through its block; `_parse`-specific forms.

## Approach

**T-111.** Three more rules in ProScript's `rule` group: `rule` followed by the terminal `token`,
`split` or `skip` — a terminal before the slot-led rest, so the group stays LL(1) and none of the three
words is reserved. Each builds its rule and hands it to `_set`, exactly like syntax `rule`, so it
activates and files in the current ruleset — or files dormant inside a grammar (T-112). The action is an
optional `run { … }`; without it the action is `NIL`.

**T-112 (ADR 0199).** One concept: a ruleset is live (its rules active) or dormant (its rules exist only
as a list). `_grammar NAME` pushes NAME as the current ruleset, created dormant if missing, and swaps the
stored `_CU_SET_M` for a filing-only macro; `_endgrammar` pops back to the previous ruleset and filing
mode. Because `_set` and the `_comment`/`_tokengroup`/`_tokensingle` bodies `_exec _CU_SET_M` by key,
everything filed meanwhile — ProScript's `rule` included — lands dormant, and the live path pays nothing.
Rulesets keep one store (`"_RS <name>"`), one handle namespace. ProScript's `grammar NAME with { BODY }`
brackets its block in `_grammar`/`_endgrammar` and yields `_rules NAME`.

## Behaviour delta

**ProScript ([proscript](../../docs/behaviour/proscript.md)).**
- `rule token P` / `rule token P run { … }` build `_lexrule P ACT`, `rule split P [run { … }]`
  `_lexsplit P ACT`, `rule skip P` `_lexskip P`; P any lexical pattern value (`regex … end`, a key); ACT
  the block, else `NIL`. Each goes through `_set` like syntax `rule` and yields the rule.
- `token`, `split`, `skip` are terminals only after `rule`; as names they stay free.
- `grammar NAME with { … }` runs the block with NAME open as a grammar and yields `_rules NAME`.

**EBNF ([notations](../../docs/behaviour/notations.md)).**
- `in G X` is a `_bindin` slot X under the grammar in the key G, `collect in G X` its `_collect` form; G is
  read when the `ebnf … end` pattern is built.

**Rulesets ([coreutils](../../docs/behaviour/coreutils.md#rulesets)).**
- A ruleset is live or dormant. A live ruleset's rules are active; a dormant one's exist only as its list.
- `_grammar NAME` makes NAME current as a dormant ruleset — created empty if missing, an existing
  dormant one keeps its rules (additive) — until the matching `_endgrammar`, which brings back the
  ruleset and filing mode before it. Grammars nest; a rule is filed in the innermost only.
- While a grammar is open, `_set` (and `_comment`, `_tokengroup`, `_tokensingle`) files its rule in it
  without activating it and yields the rule.
- `_grammar` on a live ruleset is a RunError; `_endgrammar` with no grammar open is a RunError.
- `_rules NAME` yields the rules of ruleset NAME, live or dormant, in filing order; a missing one is a
  RunError. The list is a grammar value for `_bindin`, `_parse`, `_activate`.
- `_ruleset NAME` on a dormant ruleset activates its rules (scope rule as for `_set`) and makes it live
  and current.
- `_unload HANDLE` drops a ruleset of either state, deactivating only what is active.
- An `_import` inside an open grammar loads its module live, as anywhere else.

## Components

- `kernel/coreutils.prs` — ruleset manager: a dormant mark per ruleset (e.g. a key `"_RD <name>"` or a
  list of names); `_CU_SET_M`'s filing-only twin (files in `_CU_CUR`, never touches `_CU_ORDER`, no
  `_activate`); a grammar stack of the previous `_CU_CUR` and set macro; words `_grammar`, `_endgrammar`,
  `_rules`; `_ruleset` and `_CU_UNLOAD_M` taught the dormant state; `_CU_ENTER_M`/`_CU_LEAVE_M` (imports)
  restore the live `_CU_SET_M` for the module's load.
- `examples/proscript.prs` — rule definitions section: `rule token|split|skip` (optional `run` via
  `_opt` where the group allows it, else a second rule per kind), `grammar NAME with { … }`.
- `examples/brainfck.prs` — `BF_G = grammar "brainfck" with { … }` with `rule split`/`rule skip` and the
  loop as `rule ebnf … prec 2 run { BODY }`; no `_lexsplit`/`_lexskip`/`_rule`/`_chars` left.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** the three lexical forms (install, action, no action, a name `skip` still usable) in
  `test/protos/proscript-expr.prs` beside the existing `rule` tests; the ruleset states — dormant filing,
  additive reopen, nesting innermost-only, `_rules` as a `_bindin` grammar, `_ruleset` activating a
  dormant set, `_unload` of both, both RunErrors — in `test/protos/coreutils.prs`; `grammar … with` in
  `test/protos/proscript-expr.prs`. `test/protos/examples.prs` keeps pinning brainfck's output.
- **Smoke script:** —
- **Delegation:** inline

## Implement packages

1. **Lexical forms in ProScript** · ticket: `T-111` · files: `examples/proscript.prs` (rule
   definitions), `test/protos/proscript-expr.prs`
   - [x] `rule token regex … end run { … }` installs a literal whose action makes the value; without
         `run` it only cuts
   - [x] `rule split …` and `rule skip …` install a split and a trivia rule; each form yields its rule
   - [x] `skip = 1` still works as an assignment
2. **Dormant rulesets and grammar blocks** · ticket: `T-112` · files: `kernel/coreutils.prs` (ruleset and
   module manager, surface), `examples/proscript.prs`, `examples/brainfck.prs`, `test/protos/coreutils.prs`,
   `test/protos/proscript-expr.prs`
   - [x] every rule of the Behaviour delta's Rulesets list holds, each covered by a test
   - [x] `grammar NAME with { … }` files ProScript `rule` and the lexical forms dormant and yields the list
   - [x] `examples/brainfck.prs` uses no core lexing op or `_rule`, output unchanged
   - [x] its takeover rule is `rule ebnf "bf" collect in BF_G PROG "end" end …`, through EBNF's `in` element
         (`kernel/ebnf.prs`, tested in `test/protos/notations.prs`)

## Acceptance criteria

- [x] All Behaviour-delta rules covered by tests; full `dune test --force` green
- [x] `examples/brainfck.prs` writes its grammar with ProScript `rule` and the lexical forms inside a
      `grammar` block
- [x] Bubblesort n=200 via `bench/bench.py` stays within noise of 0.189 s (same-session runs: 0.188 → 0.195 s, load 0.089 → 0.093 s, inside the 2–7 % band)
