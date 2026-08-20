# Sprint — pattern-slots

Date: 2026-08-19

<!-- The SPRINT FILE: the frame above, the board below. Written by `plan` (sprint mode),
     opened by `open-sprint`, frozen by `close-sprint` with the sprint.
     - The frame is written once and approved by the user; only a deliberate re-plan touches it.
     - The board is the one living section — the workflows move lines, and that is all.
     - INDEX ONLY: every item is a ticket in `backlog/` and shows here as one line, its Summary
       verbatim. Work detail lives in the ticket, decision rationale in `sprint-decisions.md`
       next to this file. Keep the whole frame under ~a page. -->

## Goal

**The pattern becomes the complete declaration of a slot.** Today a slot's three properties live
in three unrelated places: its *sort* in a global `_type` registry keyed by name, its *arity* in
`_bindcollect`/`_rep`, its *optionality* in an `_opt` too weak to express the common cases. The
consequences are all over the backlog — `_type` declares per key what is a property of the rule,
a `_collect` over keys is not expressible at all, `a : b :` is a ParseError, a malformed list is
accepted, and the list setter had to move to `( )` because an absent `_opt` is indistinguishable
from a `0`.

This sprint moves all three into the pattern. `_type`, the `types` registry and its declare-once
BuildError disappear (ADR 0065); `_opt` drops its terminal-led restriction in favour of a locally
computed FOLLOW gate (ADR 0066); and `_typeof` makes a slot's sort observable at **runtime**
(ADR 0067) — the second half of the same thesis, without which ADR 0066 mostly produces optional
slots no program can inspect. `T-009` then re-asks what the static bind guard is even for, on
ground that has moved.

**Acceptance signal:** `examples/brainfck.prs` runs. It was written against the syntax this sprint
introduces — `_collect _binddefer INNER`, a combination the build layer rejects today — and it is
the reason the ordering below puts `T-011` first.

## Non-goals

- **The segmenter knot** — `T-001`/`T-002`/`T-003`/`T-008` stay in the backlog. They are one
  decision about EOL and block delimiters, unrelated to slots, and ADR 0028/0023 say they must be
  decided together.
- **PEG ordered choice / backtracking in `find_led`.** `T-014` named it as one of two routes;
  ADR 0067 takes the other, so the LL(1) property documented across `parse.ml` stays intact and
  ADR 0062 stands unchallenged.
- **Operator overloading.** `T-019` (`" a " + " b "`) is written and stays in the backlog: it is
  downstream of `T-018`, and its real weight is the missing concatenation primitive (`T-015`),
  not the dispatch.
- **Live macro bodies** (`T-004`/`T-005`) and `_unpack` (`T-006`) — meta-layer work, but a
  different hinge.
- **Rank ≥ 2 / nested sequences.** Deliberately still open: it is `T-009`'s question, and this
  sprint settles the guard's *shape*, not whether `[ 1 [ 2 3 ] ]` becomes legal.
- **A fourth pattern element.** ADR 0066 strengthens `_opt` instead — ADR 0022 warns about pattern
  sprawl by name.

## Decisions

- **0065** — Sort and arity are properties of the pattern, not of the key; `_type` dissolves · [sprint-decisions.md](sprint-decisions.md#0065--sort-and-arity-are-properties-of-the-pattern-not-of-the-key)
- **0066** — `_opt` is gated on its own FOLLOW, computed locally from the pattern · [sprint-decisions.md](sprint-decisions.md#0066--_opt-is-gated-on-its-own-follow-not-on-a-leading-terminal)
- **0067** — `_typeof`: the sort becomes observable at runtime, instead of buying backtracking · [sprint-decisions.md](sprint-decisions.md#0067--the-sort-becomes-observable-at-runtime-rather-than-buying-backtracking)
- **0068** — The list grammar becomes strict; the comma is a mandatory separator · [sprint-decisions.md](sprint-decisions.md#0068--the-list-grammar-becomes-strict-the-comma-is-a-mandatory-separator-not-optional-sugar)
- **0069** — A `_rep` element's precedence comes from its separator, not from the rule · [sprint-decisions.md](sprint-decisions.md#0069--a-_rep-elements-precedence-comes-from-its-separator-not-from-the-rule)
- **0070** — Rank is not a property of the language; the static guard judges only literals · [sprint-decisions.md](sprint-decisions.md#0070--rank-is-not-a-property-of-the-language-the-static-guard-judges-only-literals)

`T-009`, the sprint's one open `decision` ticket, is settled by 0070.

---

## Board

<!-- The sprint scope: every ticket pulled into this sprint, one line each, its Summary
     verbatim. The status token is the only thing that moves — flip the word, and leave the
     order and shape of the list as they are.
     open     ← `open-sprint` pulls it from `backlog.md` (this is the sprint scope)
     active   ← a build workflow picked it up
     to test  ← that workflow committed it
     done     ← `e2e` or the user verified it
     At close, `close-sprint` distils the done ones and dissolves their ticket files, carries
     anything unfinished back to `backlog.md`, and freezes this file.
     A mid-sprint bug may be added here directly. -->

### Tickets

Ordered: `T-011` is the hinge and lands first; `T-016` is the smallest consumer of ADR 0066 and
proves the gate; `T-010` then exhausts it — both are specced together with `T-021` and `T-022`,
pulled in on 2026-08-20 because one FOLLOW notion serves all four
([spec](spec_follow-gate.md)); `T-024` was pulled in on 2026-08-20 as a mid-sprint bug — it is
the acceptance signal itself, and its cause turned out to be one line of the same
`slot_prec` the four above rewrote (ADR 0069, `minimal-workflow`, no spec); `T-018` is the
runtime half and independent of the `_opt` work; `T-009` is re-asked last, on ground the
others have moved.

`T-014` was pushed back to `backlog.md` unstarted on 2026-08-20: with `_typeof` shipped the
syntax swap it asks for is reachable, but it would spend the one led slot on `[` before the
question underneath is asked — `a [ i ] ++` needs a *compound lvalue*, not a rearrangement of
the `[` rules. See the ticket's 2026-08-20 update.

- [`T-011`](../../backlog/T-011-slot-sort-in-pattern.md) The slot sort belongs in the pattern — `_type` declares a sort globally per key, but the sort is a property of *the rule*; move it into the pattern and `_type`, the `types` registry and the declare-once BuildError all disappear · decision · high · M · [spec](spec_slot-sorts.md) · to test
- [`T-016`](../../backlog/T-016-statement-separator-trailing.md) `:` separates, it does not terminate — `a : b :` is a ParseError; fixing it needs a led rule to accept `_opt` after its lead slot · feature · low · S · [spec](spec_follow-gate.md) · to test
- [`T-010`](../../backlog/T-010-strict-list-syntax.md) Strict separated-list syntax — the comma is optional-separator sugar today, so nothing rejects a malformed list; a strict grammar needs a FIRST-gated optional leading value, which `_opt` cannot express · feature · low · M · [spec](spec_follow-gate.md) · to test
- [`T-021`](../../backlog/T-021-rep-at-pattern-end.md) `check_rep_stops` rejects a `_rep` that ends a pattern, although `walk_rep` already stops at end-of-unit — a rule whose whole body is "zero or more of X" is unwritable · feature · medium · S · [spec](spec_follow-gate.md) · to test
- [`T-022`](../../backlog/T-022-rule-takes-a-bare-sub-pattern.md) `_rule` demands a `_pattern … _end` wrapper even where the pattern is a single `_end`-closed element — `_opt`, `_rep` and `_quote` delimit themselves and should be accepted bare, so the four pattern forms read alike · feature · low · S · [spec](spec_follow-gate.md) · to test
- [`T-024`](../../backlog/T-024-brainfck-loop-runerror.md) `examples/brainfck.prs` runs its linear part correctly, but the one loop line is commented out because it raises `RunError: arithmetic on a non-value` — the sprint's acceptance program is green only up to `[ … ]` · bug · high · M · to test
- [`T-018`](../../backlog/T-018-typeof.md) A program cannot ask what it is holding — `_typeof` answers with a small int id, making an absent `_opt`, a string-vs-list and a macro-vs-value distinction testable from ProScript for the first time · feature · high · S + S · [spec](spec_slot-sorts.md) · to test
- [`T-009`](../../backlog/T-009-static-bind-guard.md) The static bind guard predates typed data — after the ADR 0064 hotfix the motivating case is still open: a sequence literal nested directly in another fails at the element slot · decision · medium · S · to test
