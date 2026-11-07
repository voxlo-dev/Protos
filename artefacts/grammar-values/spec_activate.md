# Spec — Rule constructors build values, `_activate`/`_deactivate` install

Date: 2026-11-07 · Status: done · Tickets: `T-065`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

`_rule` and the lexical constructors install the moment they build. So a grammar value for
`_bindin` is built rule by rule with an `_unrule` behind each, and every rule is live in the host
meanwhile. A live `[` took over the list literal in brainfck. `brainfck.prs` also leaves its
`tokensingle`/`comment` rules installed, so the host breaks after `bf … end` (`X += 2` is a
ParseError). A rule should be a value first. Installing it is a separate, explicit act.

## Scope

- **In:** pure constructors (`_rule`, `_ruleright`, `_lexrule`, `_lexsplit`, `_lexskip`), the ops
  `_activate R` and `_deactivate R` (which replaces `_unrule`), one id clock. ProScript's
  `_register`, `define`, `UNLOAD_PROSCRIPT` and `comment`/`quote`/`tokengroup`/`tokensingle` on the
  new ops. `ebnf.prs`, `regex.prs`, `brainfck.prs` and every other example, the unit tests and the
  corpus migrated.
- **Out:** a ProScript surface word for activation. Grammar values beyond rule lists. Sprint-close
  docs (konzept, proscript.md, architecture, dev).

## Approach

A constructor runs every check it runs today and returns the rule value with its identity
stamped (`rv`/`lv`) and, for a syntax rule, its self-sight cap set (ADR 0113). It does not touch
`Grammar.current` and propagates nothing. `_activate` installs a rule, keeping its identity, and
propagates `GAdd`. `_deactivate` is `_unrule` under a new name. Both take a rule or a flat list of
rules (a grammar value, ADR 0146) and return their operand.

Identity and versions share **one monotonic clock** (`Grammar.tick`). A constructor takes a tick
for `rv`/`lv`, and every activate or deactivate takes one for the new `g.v`. So `of_rules`/
`with_rules`, which mix `rv` into versions, stay sound, and no version repeats.

## Behaviour delta

- konzept §3.1/§7: `_rule PREC PAT M`, `_ruleright …`, `_lexrule PAT A`, `_lexsplit PAT A` and
  `_lexskip PAT` yield an **inactive** rule value. A pattern or macro defect is still a BuildError
  at construction.
- `_activate R`: R is a rule or a list of rules. It installs each in list order and yields R.
  Activating a rule that is active is a RunError, and the check runs for the whole operand before
  anything installs. `_deactivate R` withdraws each rule (`_unrule`'s semantics and errors, list
  admitted) and yields R. `_unrule` is an undefined key.
- Age: in the live grammar, activation order (the youngest activated shadows). In a grammar value,
  creation order (the highest `rv`/`lv`, ADR 0146). A deactivated rule may be activated again
  with the same identity.
- ProScript: `rule … run …` and `define` activate (`_register` = `_activate` + append to
  `PROSCRIPT_RULES`; `define` does not register, ADR 0114). `comment`, `quote`, `tokengroup` and
  `tokensingle` activate their rule and yield it, without registering. `UNLOAD_PROSCRIPT`
  deactivates.
- `ebnf.prs`/`regex.prs` build their grammar from plain constructor values, with no install or
  withdraw sweep. `brainfck.prs`'s `BF_G` holds kernel `_lexsplit`/`_lexskip` values and pure `_rule`s,
  and the host is unchanged after `bf … end`.

## Components

- `lib/grammar.ml`: `tick : unit -> int` (a global counter, reset with the dict). `install` and
  `add_lex` keep the rule's stamp and set `v = tick ()`. `remove`/`remove_lex` set `v = tick ()`.
  `stamp` goes. Add a predicate: is this rule (by `rv`/`lv`) active in `g`.
- `lib/build.ml`: `install_rule` becomes `build_rule` (checks, role/head, `rv = tick ()`, own
  cap). It installs nothing.
- `lib/eval.ml`: `Rule`/`Ruleright` and the lexical constructors return values only. New
  `Activate` (install + `Frame.propagate (GAdd r)`, lexical as `add_lex` does today, plus the
  propagation the lexical path uses today), and `Unrule` → `Deactivate`. Both accept `RuleV` or a
  `VSeq` of `RuleV`s.
- `lib/types.ml`: opcode `Unrule` → `Deactivate`, new `Activate`.
- `lib/parse.ml` (`core_ops`: `_activate`, `_deactivate` arity 1, `_unrule` gone), `lib/oracle.ml`
  (opcode names), `test/helpers.ml`.
- `examples/*.prs`, `test/*.ml`, `corpus/*/in.src` (+ notes where they name `_unrule`).

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `test_grammar` (clock, activate keeps identity, age by activation), `test_eval`
  (constructor installs nothing; `_activate` rule and list; double activate and inactive
  deactivate are RunErrors; re-activation), existing tests migrated to `_activate`. Corpus:
  `brainfck` gains a host line after the block (`X += 2`) that the `tokensingle` leak breaks today.
- **Smoke script:** —
- **Delegation:** delegated
- **e2e test case:** —

## Implement packages

1. **Kernel** — Components `lib/*`, plus the unit tests migrated and extended · ticket: `T-065` ·
   files: `lib/grammar.ml`, `lib/build.ml`, `lib/eval.ml`, `lib/types.ml`, `lib/parse.ml`,
   `lib/oracle.ml`, `test/*.ml`
   - [x] constructors install nothing (`Grammar.current` unchanged by `_rule`/`_lexrule`/…)
   - [x] `_activate`/`_deactivate` per the Behaviour delta, rule and list, with their RunErrors
   - [x] `dune build` clean. The unit suite is green, with tests that installed via `_rule` now
     calling `_activate _rule …` (an `_activate` operand is one nud atom, and `_rule` is one)
   - [x] the corpus may be red (examples not migrated yet)
2. **ProScript and examples** — `examples/proscript.prs` (`_register`, the bootstrap line 2 rule,
   `define`, `UNLOAD_PROSCRIPT`, `comment`/`quote`/`tokengroup`/`tokensingle`, every `_unrule`),
   `ebnf.prs`, `regex.prs`, `numbers.prs`, `brainfck.prs`, the other examples · ticket: `T-065`
   - [x] every example prints what it printed before; `ebnf.prs`/`regex.prs` hold no `_unrule`/
     `_deactivate` sweep over their own building rules (a rule live only during loading, like
     `cmt`, is activated and deactivated explicitly)
   - [x] `brainfck.prs`: no `_unrule` lines, `BF_G` from pure values, and `X = 1`, `X += 2`,
     `print X` after the block prints 3
3. **Corpus** — migrate `corpus/*/in.src` (`_activate` where a rule was meant to install,
   `_deactivate` for `_unrule`), notes that name `_unrule`, the `brainfck` host line; rebless per
   `docs/dev.md` · ticket: `T-065`
   - [x] `dune test` green (unit + corpus 141/141)
   - [x] no new or deleted file under `corpus/` except as stated; `git diff --name-only corpus/ |
     grep out.trace` lists only `brainfck`

## Acceptance criteria

- [x] a grammar value is built from constructor values without installing anything
- [x] `_activate`/`_deactivate` install and withdraw a rule or a list; `_unrule` is gone
- [x] brainfck leaves the host grammar exactly as before the block
- [x] `dune test` green, every example runs unchanged

## Deviations in the run

- `_activate`/`_deactivate` errors for a non-rule operand reuse `Build.rules_of_value`'s text
  ("a grammar is a rule or a list of rules, got a …"), without an op prefix.
- Test helpers draw `rv`/`lv` from the clock; tests that asserted `v+1` arithmetic check a fresh
  version instead.
- Corpus cases that only collect rules for `_bindin`/`_parse` (`bindin-host-led`, `bindin-slot`,
  `parse-op`) hold pure values now; the `import-*` `lib.prs` fixtures activate.
