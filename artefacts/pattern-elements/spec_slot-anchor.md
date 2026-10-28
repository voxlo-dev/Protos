# Spec — A slot ends at its anchoring terminals

Date: 2026-10-28 · Status: done · Tickets: `T-048`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

A slot followed by a pattern terminal parses at `loosest` (ADR 0020), so a terminal that is also a
led (`=`) is folded into the slot. `" local " key VAR " = " VAL` fails with `expected terminal "="`.
ProScript therefore ships `local x` as a nud that declares `NIL`, and `local X = X + 1` reads the
new `NIL` instead of the outer `X`. ADR 0126 fixes the direction. This spec settles its open points.

## Scope

- **In:** the fold stop in `led_loop`; the set of terminals a slot waits for, including a following
  terminal-led `_opt` and the divergence of a rule group; ProScript's `local` as one rule with an
  optional initialiser.
- **Out:** `_alt` (`T-044`), places (`T-014`), any change to `slot_prec` (a slot followed by a
  terminal still parses at `loosest`).

## Approach

The parser already keeps `st.pending`, the FOLLOW of every open slot, innermost first. Today it
serves only `_opt`'s slot gate and the newline arm of `led_loop`. Two changes:

1. **Each entry becomes a set**, the slot's *anchoring terminals*. `led_loop` stops before a word
   in the innermost set, whatever its precedence. This is one guard, shared with the newline arm.
2. **The set covers every terminal that can end the slot**, not just a plain terminal behind it.
   This includes the lead terminal of a following terminal-led `_opt` (plus what follows that
   `_opt`), and at a rule group's divergence the lead terminal of each terminal-led branch (plus
   the outer FOLLOW for a branch that ends).

The probe (the stop alone, single terminal) leaves all 308 unit tests and 121 corpus cases green.

## Behaviour delta

- **§2 / §4.2:** a slot ends before the next token if that token is one of its anchoring terminals,
  even when the token is a led. Its anchoring terminals are:
  - the terminal (or `_quote` opener) right behind it;
  - for a terminal-led `_opt` right behind it: that `_opt`'s lead terminal, plus the anchoring
    terminals of whatever follows the `_opt`;
  - behind a `_rep`: what follows the `_rep` (transparent, as for FOLLOW today);
  - at the end of the pattern: the enclosing `_opt`/`_rep`'s FOLLOW. At top level there is none;
  - for a slot shared by a rule group whose tails diverge right behind it, and no tail is
    slot-led: the union over the branches.
  
  A slot followed by another slot or a slot-led `_opt` has none of its own.
- **Reach:** only the innermost open slot's set stops a fold. A nested rule's slot without a set of
  its own inherits it, so the stop reaches into a nested rule's trailing slot. This is the same
  inheritance `_opt`'s slot gate already uses (§3.4). A slot with its own set (for example a
  bracket's content up to `)`) shadows the outer one, so `( a = b )` still assigns inside the slot.
- **Body level:** a unit read on body level (`body_floor`) sees no enclosing set.
- **Newline:** only a *mandatory* anchor (a plain terminal, or the FOLLOW of an enclosing
  `_opt`/`_rep`) keeps the unit open across a newline. An optional one (a terminal-led `_opt`, a
  group's divergence) stops the fold but leaves the newline a unit boundary, so
  `if c then M` followed by `++ k` on the next line stays two units.
- **§9:** ProScript's `local` is one rule, `"local" key _NAME _opt "=" _VALUE _end`. It evaluates
  `_VALUE` before it declares, so `local X = X + 1` reads the outer `X`. A bare `local x` still
  declares `NIL`.

## Components

- `lib/grammar.ml`
  - `type anchor = { terms : string list; closed : bool }`. `closed` means a mandatory anchor.
  - `slot_follow` → **`slot_anchor ~outer ~enclosing rest : anchor`**, the anchoring terminals
    per the delta. Empty `terms` means "none of its own". `~enclosing` (the inherited set) stands
    in where the pattern ends with no `outer`.
  - `shared_anchor` returns `bool * anchor`. For diverging parts with no slot-led part, it
    returns the union: `Starts t` → `t`, `Ends` → `outer`, `Gated` → `slot_anchor ~outer` of that
    tail.
  - `slot_prec` and `next_is_term` are unchanged.
- `lib/parse.ml`
  - `pstate.pending : Grammar.anchor list`; `nothing_open` counts only closed anchors above
    `body_floor`. A slot pushes its anchor only when non-empty, so that
    inheritance still works.
  - `awaited st w`: `w` is in the innermost set above `body_floor`. Used first in `led_loop`'s
    word arm and in its newline arm.
  - `slot_gate`'s inherited case checks membership in the innermost set.
  - `step`'s `anchor` carries the list.
- `test/helpers.ml`, `test/test_parse.ml`: their `pstate` literals follow the type.
- `examples/proscript.prs`: the `local` rule. `examples/bubblesort.prs` stays as it is (`local temp`).

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:**
  - `test/test_grammar.ml`: `slot_anchor` and `shared_anchor` for a plain terminal, a
    terminal-led `_opt`, a `_rep`, the pattern end, and a diverging group.
  - `test/test_parse.ml`: the fold stops at a led anchoring terminal. Also covered: the stop
    reaches into a nested trailing slot, and brackets shadow the outer set.
  - `corpus/`: a new case `local-reads-outer` (`local X = X + 1` in a block reads the outer `X`;
    a bare `local` declares `NIL`).
- **Smoke script:** —
- **Delegation:** inline

## Implement packages

1. **Anchoring terminals in the parser** — the set-valued `pending`, `slot_anchor`, `shared_anchor`
   and `awaited`, plus their unit tests · ticket: `T-048` · files: `lib/grammar.ml`
   (`slot_follow`, `shared_anchor`), `lib/parse.ml` (`pstate`, `awaited`, `led_loop`, `step`,
   `slot_gate`, `lockstep`), `test/test_grammar.ml`, `test/test_parse.ml`, `test/helpers.ml`
   - [x] A rule `" local " key X " = " V` parses `local x = 2` with `x` and `2` bound.
   - [x] The same rule with `_opt " = " V _end` and a two-rule group (`local X` / `local X = V`)
     both parse `local x = 2` that way, and `local x` alone.
   - [x] `( a = b )` inside such a slot still parses as an assignment.
   - [x] Existing unit tests and corpus stay green.
2. **One-rule `local` in ProScript** — the `local` rule, a corpus case, and a re-bless of the
   dict-dumping cases · ticket: `T-048` · files: `examples/proscript.prs`, `corpus/`
   - [x] `local X = X + 1` inside a block reads the outer `X`, and the outer `X` is unchanged.
   - [x] `local temp` (bubblesort) still declares `NIL`.
   - [x] Every corpus case is green. Only the expected prelude text changes in `out.dict`.

## Acceptance criteria

- [x] A led anchoring terminal ends the slot it anchors (plain terminal, terminal-led `_opt`, group
  divergence).
- [x] The stop reaches a nested rule's trailing slot, and a bracket's own set shadows it.
- [x] `local X = X + 1` reads the outer `X`. `local` is one ProScript rule.
- [x] `dune test` green: unit tests and the whole corpus.
