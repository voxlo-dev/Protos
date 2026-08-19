# T-021 — A `_rep` at the end of a pattern has no stop terminal

<!-- CONTRACT (binding):
  - One unit of work: the *what* and the *why*, ~1 page. Solution design belongs to a spec in
    `artefacts/{sprint}/`. Written once, then frozen — only Links may grow.
  - Lives at `backlog/T-NNN-{slug}.md` its whole life, IDs never reused. Boards *index* it, so
    it stays put across sprints.
  - The board position is the status, and it is carried in exactly one board: `backlog.md`
    until pulled, the sprint board once in flight.
  - DISSOLVES at `close-sprint` — a done ticket is deleted once its durable truth has
    graduated: decisions → `artefacts/{sprint}/sprint-decisions.md`, behaviour →
    `docs/behaviour.md`, user-visible change → `CHANGELOG.md`. Git history keeps the rest.
  - Writer: `plan`, or any run that spots something worth capturing.
-->

- **Summary:** `check_rep_stops` rejects a `_rep` that ends a pattern, although `walk_rep` already
  stops at end-of-unit — a rule whose whole body is "zero or more of X" is unwritable
- **Category:** feature
- **Importance:** medium
- **Effort:** S
- **Depends on:** none — but it is the same FOLLOW question as ADR 0066

## Why

The build layer demands that every `_rep` be immediately followed by a stop terminal
([build.ml:238](../lib/build.ml#L238)), so `_pattern _rep _collect _binddefer LINE _end _end` is a
BuildError. The parser does not need that: `walk_rep`'s loop already treats end-of-unit as a stop
(`| None -> go := false`, [parse.ml:207](../lib/parse.ml#L207)), and `walk`'s `PRep` branch only
raises because it looks for the terminal the build check promised it.

So the restriction is one-sided — the runtime half is written, the static half forbids it. It
blocks the shape a whole-line or whole-program rule wants: a nud rule that is nothing but a
repetition. `examples/brainfck.prs` line 18 is exactly that, and it is the reason this was found.

## What

Decide whether a `_rep` may sit last in a pattern, and with what gate.

The honest question is what FOLLOW means at the end of a unit. The current check reads as
LL(1) prudence, but "the unit ends" is a perfectly good, one-token-lookahead stop — it is the
same shape as ADR 0066's FOLLOW gate for `_opt`, computed locally from the pattern rather than
demanded of the author. Settling both with one notion of FOLLOW is likely cheaper than settling
them apart.

In scope if it is accepted: `check_rep_stops` accepts `PRep _ :: []`, `walk`'s `PRep` branch
takes an optional stop, and a corpus case covers a trailing `_rep` with zero and with several
iterations. Out of scope: two adjacent `_rep`s, which have no gate at all.

## Links

Found while speccing `T-011` (`artefacts/pattern-slots/spec_slot-sorts.md`), which explicitly
leaves it out. Related: `T-016`, `T-010` (ADR 0066, the same FOLLOW notion for `_opt`).
