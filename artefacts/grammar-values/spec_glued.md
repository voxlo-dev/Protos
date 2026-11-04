# Spec — `_glued`, an adjacency pattern element

Date: 2026-11-04 · Status: approved · Tickets: `T-057`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

A pattern cannot ask whether two tokens touch. Every token carries its `sep`, but no element reads
it, so `f(x)` / `f (x)` and `x++` / `x ++` parse alike. ADR 0131 settled the direction. ADR 0145
settles the details left to this spec.

## Scope

- **In:** the kernel element `_glued` (value, `pelem`, placement checks, head extraction), its
  parse (zero-width check, rule-group divergence on `sep`, led-fold gate), a corpus case.
- **Out:** `_glued` as the lead of an `_opt`/`_rep`/`_alt` (sub-)pattern. A notation for it in
  `examples/ebnf.prs`, which T-045 moves to `_bindin` first. Whether trivia (ADR 0144) counts as a
  separator, which is `T-062`'s call: this spec reads `sep` only.

## Approach

`_glued` is a **zero-width assertion**: it consumes nothing and holds iff the next token touches
the previous one. A new `pelem` `PGlued` stands in the pattern before the element it glues. Every
anchor, FOLLOW and slot-precedence question reads through it as if it were absent. Only the
questions that choose between rules see it: `branch_of`, `partition`, `conflicts`, `diverge` and
the led fold in `led_loop`. A rule without `_glued` means "spacing does not matter". So a
divergence tries the `_glued` branches first when the next token is glued, then the plain ones.

## Behaviour delta

- `_glued` (nullary) yields a pattern holding one element. In a syntax rule it holds iff the next
  token is not a line end, the token before it is not a line end, and its `sep` is empty.
  It consumes nothing.
- It may stand before a terminal, a `_quote`, a `_notword` or a slot. Before a slot, it reads the
  slot's first token, which is simply the next token, whatever rule then parses it.
- BuildError where nothing can be glued: as the first or last element of a pattern (counted after
  inlining `_cap`s, and for a led after its leading slot as well), twice in a row, before an
  `_opt`/`_rep`/`_alt`, before the newline terminal, and in a lexical rule (`_lexrule`/`_lexsplit`).
- A led rule's head may be glued: `X _glued "++"` has head `++`. A nud head cannot be, since
  nothing precedes it.
- Rules that differ only in `_glued` are one rule group (ADR 0131). Where a group diverges, a
  glued next token selects among the `_glued` branches first, and falls back to the plain ones.
  A spaced token selects among the plain ones only. Conflicts are judged within the glued set and
  within the plain set. A glued and a plain branch never conflict with each other.
- A led group whose every rule glues its head does not fold when the head token is spaced or on
  the next line. The operand ends there, as if the head had no led rule.
- A failing `_glued` inside a chosen rule is a ParseError naming the element it guards.

## Components

- `lib/types.ml`: `pel` gains `EGlued` and `pelem` gains `PGlued`. The op type gains the nullary
  keyword `_glued`, next to `Notword`/`Cap`.
- `lib/eval.ml`: `eval_pattern` yields `Pat { els = [ EGlued ]; … }`.
- `lib/build.ml`: `pelems_of` maps `EGlued → PGlued`. The lexical translation raises BuildError.
  A placement check covers the BuildError list above, inside sub-patterns too. `install_rule`
  reads the head through `PGlued` after a leading slot. Every existing pattern walk
  (`check_follow`, `has_gate`, `all_slots`, …) treats `PGlued` as transparent.
- `lib/grammar.ml`: `same_pelem` (`PGlued = PGlued`). `branch_of` gets `Glued of branch` for a
  `PGlued`-led rest. `follow_of`, `next_is_term`, `slot_anchor` and `shared_anchor` read through
  it (a `Glued b` lead is `b`'s lead). `conflicts` splits a divergence into glued and plain sets
  and runs the existing checks on each set.
- `lib/parse.ml`: `glued_ahead st` is the one adjacency predicate (pos > 0, neither `toks.(pos)`
  nor `toks.(pos-1)` a `TNL`, `toks.(pos).sep = ""`). `step` checks `PGlued` with it. `diverge`
  selects glued-first per the delta. `led_loop` skips an all-glued group unless `glued_ahead`,
  in its TNL continuation branch as well (`binds`). `opt_slots` and `takes_nl_first` read through
  `PGlued`.
- `lib/oracle.ml`: prints `PGlued`/`EGlued` as `_glued`.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `test_build.ml` (placement BuildErrors, led head through `_glued`, lexical
  rejection). `test_groups.ml` (group membership and conflicts across glued/plain sets).
  `test_parse.ml` (glued vs spaced vs line-start, slot case, led no-fold). One corpus case
  `corpus/glued-adjacency/`.
- **Smoke script:** —
- **Delegation:** inline

## Implement packages

1. **Element and build** — `EGlued`/`PGlued`, `_glued` keyword, translation, placement checks,
   head extraction, oracle · ticket: `T-057` · files: `lib/types.ml`, `lib/eval.ml`
   (`eval_pattern`), `lib/build.ml` (`pelems_of`, lexical translation, `install_rule`),
   `lib/oracle.ml`, `test/test_build.ml`
   - [ ] every BuildError case of the delta raises, and `X _glued "++"` installs as led `++`
   - [ ] the build is warning-free (exhaustive matches, no `_` catch-all added on `pelem`)
2. **Groups and parse** — `branch_of`/`partition`/`conflicts`, anchors through `PGlued`, `step`,
   `diverge`, `led_loop` · ticket: `T-057` · files: `lib/grammar.ml`, `lib/parse.ml`,
   `test/test_groups.ml`, `test/test_parse.ml`
   - [ ] `X _glued "(" Y ")"` and `X "(" Y ")"` coexist as one active group, `f(x)` picks the
     first and `f (x)` the second
   - [ ] `- _glued X` vs `- X` splits `-x` from `- x`. A glued-only led head does not fold on
     `x ++` or across a newline
   - [ ] two glued branches with the same lead still conflict
3. **Corpus case** — `corpus/glued-adjacency/` on ProScript: a `_glued` postfix `++` beside
   ProScript's own `X ++` (differs only in `_glued`), `f(x)` vs `f (x)`, and a glued slot
   · ticket: `T-057` · files: `corpus/glued-adjacency/`
   - [ ] the case is blessed and its `out.*` read and approved by hand

## Acceptance criteria

- [ ] `f(x)` and `f (x)`, and `x++` and `x ++`, reach different rules (corpus case)
- [ ] rules differing only in `_glued` form one group, without a conflict
- [ ] a line break before a token makes it not glued
- [ ] every placement error is a BuildError at `_rule`/`_lexrule` time
- [ ] `dune test` green: unit suites and the whole corpus
