# Spec — rule groups: overloading by shared prefix, removable rules, the head-terminal law

Date: 2026-10-07 · Status: done · Tickets: `T-041`, `T-023`, `T-040`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

Per head and role exactly one rule is reachable: `Grammar.install` prepends, the parser takes
`r :: _`, so a second rule on `[` deletes the first (ADR 0062) — ProScript writes lists with
`a ( i ) = v` for that reason alone. A rule cannot be removed either: `_rule` yields `Nil`, so a
program can grow its grammar but never shrink it. And a rule with no head terminal is rejected
with an error that points at an open ticket instead of stating a law.

One question underlies all three: **what lives under a head, and how is one rule chosen from it.**
This spec answers it once — a head holds a *group* of rules, the parser walks the group in
lockstep and chooses where the patterns diverge — and builds removal on that shape.

## Scope

- **In:** overloading of nud and led rules by shared prefix, dispatched LL(1) with the existing
  `_opt` gates; install-time conflict checks; precedence fold + veto for led groups; rule values,
  `_unrule`, `_typeof` 8, dump display; ProScript's setter becomes `a [ i ] = v`; the head-terminal
  requirement stated as law with a helpful error.
- **Out:** a unit-level rule role (Draft ticket); a warning channel for shadowing (decision
  ticket); places as a slot sort / compound lvalues (`T-014`, after `T-030`); `_opt`/`_rep` as a
  divergence point; grammar snapshots (`_grammar`/`_setgrammar`, ADR 0089).

## Approach

**Groups, not single rules.** `grammar` keeps its type — `rule list` per head, youngest first.
Two rules with the same head and role have the **same shape** when their patterns are equal for
the parser: same terminals, same structure, each slot pair equal in `mode` and `collect`. Slot
names (`dst`) and slot types (`typ`) do not count — neither steers parsing. The **active group**
of a head is computed youngest first: a rule is active unless a younger active rule has its shape
or **conflicts** with it (the two cannot be told apart, see below). So a younger rule *shadows*
every older rule of its shape (today's redefinition semantics, ProScript's `PLUS_M` relies on it)
and every older rule it conflicts with (a DSL taking over a head — `examples/brainfck.prs`
replaces ProScript's prefix `-` and list literal `[`); a rule it can be told apart from *joins*.

**Lockstep walk.** `apply_nud`/`apply_led` receive the active group. While every candidate's next
pattern element has the same shape, the element is parsed once and its node is kept for every
candidate. Where they diverge, one token decides, using the gates `_opt` already has
(`spec_follow-gate.md`):

| Candidates at the divergence point | Decision |
| --- | --- |
| distinct terminals (a `_quote` counts by its opener) | the next token (`peek_nl`) selects the branch |
| pattern end vs terminal-led rest | as a terminal-led `_opt`: continue iff that terminal follows |
| slot-led rest vs end and/or terminals | terminals first; then as a slot-led `_opt`: the slot branch iff a token is left on the line and it is not the FOLLOW / top of `pending`; else the end branch |
| no branch matches, no end branch | ParseError naming the expected terminals |

Once one candidate remains the ordinary `walk` takes over. Bindings are built at the end against
the **chosen** rule's slots (positional), so `guard` and `coerce` judge the chosen rule's types:
a `_bind` lead beside a `_bindkey` lead is fine.

**Conflicts** are decided statically by the same divergence logic: two rules conflict when they
can never be told apart — two slot-led rests at one point, an `_opt`/`_rep` at a divergence point,
a shared slot whose computed slot precedence or FOLLOW differs, or a nud pair whose `_unit` marks
differ. A conflict is not an error: the younger rule wins it (above). The active group is
therefore always decidable, and nothing ambiguous reaches the parser. Whether a conflict-shadow
should warn is `T-042`. The active group is computed when the grammar changes (install/remove),
not on every lookup.

**Clean takeover.** ProScript collects every rule it installs in `PROSCRIPT_RULES` and defines
`UNLOAD_PROSCRIPT`, a macro that `_unrule`s each of them — a DSL that wants *only* its own syntax
defines its actions under ProScript, unloads it, then installs its rules in core syntax.

**Precedence: fold by the maximum, veto by the choice.** A led group folds when its highest
precedence exceeds `min_prec`. After the choice, if the chosen rule's own precedence does not
exceed `min_prec`, the parse is a ParseError that names the operator and the enclosing context
(`x + a [ i ] = v`: the setter binds looser than `+`). No backtracking; a wrong parse never
happens silently. Slots after the divergence parse at their own rule's precedence.

**Rule values.** `rule` gains `rv : gv`, the grammar version its install created — unique, so it
is the rule's identity and its printable name. `value` gains `RuleV of rule`. `_rule`/`_ruleright`
yield it (`RuleV r`). `_unrule <expr>` (core op, arity 1) removes exactly that rule from `Grammar.current` as
a new version; a shadowed rule of the same shape becomes active again, an overload loses only that
alternative.

**T-023.** A rule needs a head terminal; that stays, and becomes law. The error names the two ways
out: one `_unit` rule per token (`examples/brainfck.prs`), or a head terminal with a `_bindbody`.

## Behaviour delta

Against the sprint file's §3 / §3.1–§3.2 / §4.3 slice:

- **§3 Parsing — rule groups.** Rules sharing head and role coexist when their shapes differ, and
  are chosen LL(1) where their patterns diverge, by the table above. Same shape = redefinition:
  the youngest shadows. A younger rule also shadows every older rule it cannot be told apart
  from; `_unrule` of the younger one brings them back. ADR 0062 is superseded.
- **§3 Parsing — precedence of a led group.** The group folds by its highest precedence; a chosen
  rule whose own precedence does not exceed the context's is a ParseError.
- **§3 Parsing — head terminal.** Every rule has one: a nud rule begins with a terminal or a
  `_quote`, a led rule with a slot and then a terminal. A `_rep`/`_opt`-led pattern is a
  BuildError that says how to write the construct instead.
- **§3.1–§3.2 Grammar versions.** `_rule`/`_ruleright` yield a rule value. `_unrule R` yields Nil
  and produces a new version without `R`; removing a rule that is not in the current grammar (or
  a value that is no rule) is a RunError. Removal from inside the rule's own activation affects
  only later units. A macro whose `cap` predates the removal keeps the rule.
- **§2 Type system.** A rule is a value form: `_typeof` answers **8**; the dump shows it as
  `rule@v<rv> <nud|led> "<head>"`. There is no binding keyword for it — it binds through `_bind`.
- **§4.3 Result register.** A `_rule` line has a value and counts like any other.
- **ProScript.** A list element is written `a [ i ] = v` (an overload of `[`, precedence 45 beside
  the getter's 92); `a ( i ) = v` is gone.

## Components

- **`lib/types.ml`** — `rule.rv : gv`; `value` gains `RuleV of rule`; `opcode` gains `Unrule`; any
  value tag the exhaustive matches need for it (no `_bind*` keyword).
- **`lib/grammar.ml`** — `install` stamps `rv`; `same_shape : rule -> rule -> bool`;
  `conflicts : rule -> rule -> bool`; the active group (youngest first, dropping every rule a younger
  active rule shares a shape or conflicts with), cached per head at install/remove;
  `find_nud`/`find_led` return it; `remove : grammar -> rule -> grammar option` (`None` = not installed). The PEG comment on
  the per-head list goes.
- **`lib/build.ml`** — `install_rule` returns the installed `rule`; the T-023 error text.
- **`lib/parse.ml`** — `apply_nud`/`apply_led` take a group: the lockstep walk and the divergence
  gates (reusing `walk_opt`'s gate logic, not duplicating it); `led_loop`/`binds` fold by the
  group's maximum precedence; the veto after the choice; `nud`/`body_unit` read `is_unit` off the
  group; `_unrule` in the core-op table.
- **`lib/eval.ml`** — `Rule`/`Ruleright` arms yield `RuleV r`; the `Unrule` arm; `type_id` 8;
  `coerce`/`tag_ok` arms for the new value form.
- **`lib/oracle.ml`** — dump/print of a rule value; `_unrule` op name.
- **`examples/proscript.prs`** — the setter on `[`; `a ( i ) = v` removed; every use rewritten;
  every rule collected in `PROSCRIPT_RULES`, `UNLOAD_PROSCRIPT` removes them.
- **Tests:** `test/test_protos.ml` (extend — no second file); `corpus/` cases.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `Grammar` — `same_shape` (dst/typ ignored, mode/collect/terminals not),
  `active`, `remove` (shadow revealed, overload alternative only, not installed → `None`);
  `Grammar.conflicts` — every conflict row; `Build` — the T-023 message; `Parse` — each row of
  the divergence table for nud and led, a shared prefix carrying a slot, the precedence veto,
  `_unit` on a group; `Eval` — `_rule` yields a rule, `_unrule` twice raises, `cap` keeps a removed
  rule, `_typeof` 8; `Oracle` — rule dump line.
  Corpus: new cases for overloading (getter/setter, veto error), conflict-shadowing, `_unrule`
  (reveal, twice, cap), the headless-rule error; `corpus/list-set` moves to `a [ i ] = v`.
  **The result-register shift is checked by hand per case, never blessed blind** (`git status
  corpus/` after every bless). A new rule used inside a `for` body gets a nested test (memory:
  operator rules inside `for`).
- **Smoke script:** —
- **Delegation:** delegated
- **e2e test case:** —

## Implement packages

1. **Rule groups in the grammar** — shape equality, conflicts, active groups,
   `rv` stamp, T-023 law and message · ticket: `T-041`, `T-023` · files: `lib/types.ml`,
   `lib/grammar.ml`, `lib/build.ml`, `lib/parse.ml` (only `find_*` call sites, still taking the
   first of the group), `test/test_protos.ml`, `corpus/`
   - [x] a younger same-shape rule shadows (ProScript `PLUS_M` behaves as before); a different-shape rule it can be told apart from joins the active group
   - [x] each conflict row (two slot-led rests, `_opt`/`_rep` at divergence, shared slot with differing precedence/FOLLOW, mixed `_unit` marks) has a test: the younger rule is active, the older one is not
   - [x] `examples/brainfck.prs` runs unchanged (its `_unit` `-` and `[` shadow ProScript's)
   - [x] a `_rep`/`_opt`-led rule raises the law's message (no ticket reference), covered by a corpus case
   - [x] `dune build` clean, no wildcard catch-alls; existing suite and corpus unchanged
2. **Lockstep parsing** — group walk, divergence gates, max-fold and veto · ticket: `T-041` ·
   files: `lib/parse.ml`, `lib/grammar.ml`, `test/test_protos.ml`, `corpus/`
   - [x] a corpus case defines `a [ i ]` and `a [ i ] = v` side by side; both work, also inside a `for` body and across a newline before `=`
   - [x] every row of the divergence table has a parse test (nud and led)
   - [x] `x + a [ i ] = v` (setter 45 under `+` 60) is a ParseError naming the operator; `y = a [ i ] = v` parses
   - [x] all existing corpus cases pass unchanged
3. **Rule values and `_unrule`** · ticket: `T-040` · files: `lib/types.ml`, `lib/eval.ml`,
   `lib/oracle.ml`, `lib/parse.ml`, `lib/grammar.ml`, `test/test_protos.ml`, `corpus/`
   - [x] `R = _rule …` stores a rule; `_typeof R` is 8; the dump line reads `rule@v<n> <role> "<head>"`
   - [x] `_unrule R` removes it: its syntax fails afterwards; a shadowed same-shape rule is active again; in a group only that alternative goes
   - [x] `_unrule` on a removed rule or a non-rule raises; a macro defined before the removal still parses with the rule; removing a conflict-shadowing rule brings the shadowed ones back
   - [x] every corpus diff from the result register reviewed by hand and listed in the report
4. **ProScript setter and unload** — `a [ i ] = v` replaces `a ( i ) = v`; `PROSCRIPT_RULES` / `UNLOAD_PROSCRIPT` · ticket: `T-041`, `T-040` · files:
   `examples/proscript.prs`, `corpus/`, `examples/*.prs`
   - [x] no `( … ) =` setter left in `examples/` or `corpus/`; `corpus/list-set` shows `a [ i ] = v`
   - [x] a corpus case loads ProScript, defines actions as macros, runs `UNLOAD_PROSCRIPT`, installs its own rules in core syntax: ProScript syntax fails afterwards, the macros still run
   - [x] `dune test` green

## Acceptance criteria

- [x] Two rules with one head and different shapes both parse, chosen by one token (`a [ i ]` / `a [ i ] = v`)
- [x] A same-shape rule still shadows, and so does a rule over every older one it cannot be told apart from — the active group is always decidable, never a parse-time surprise
- [x] A led group folds by its maximum precedence and vetoes a looser choice with a ParseError
- [x] `_unrule R` takes back the rule `R = _rule …` installed (sprint acceptance signal); shadowed rules reappear; `cap` keeps removed rules
- [x] A headless rule is rejected with a message that states the law and the two alternatives
- [x] `T-041`/`T-023` each stand as an ADR (0093 supersedes 0062; 0094)
- [x] `dune test` green
