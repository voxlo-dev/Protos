# T-044 — An alternative inside a pattern

- **Summary:** A pattern has no choice element; alternation exists only between whole rules (a rule group), so `{ a | b }` cannot be written exactly — decide whether patterns get an `_alt … _end`
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** none
- **Direction:** settled by ADR 0127 (`_alt … _end` element); the spec settles the details

## Why

A pattern is a token regex without union: terminal, slot, `_opt`, `_rep`, `_quote`. Alternation
at the top of a pattern is sugar — `" a " ( " b " | " c " )` distributes into two rules with the
head `a`, and the rule group (ADR 0093) picks between them on one token. Two cases do not
distribute:

- **Inside a repetition** — `{ " a " | " b " }` has no finite set of flat rules. The workaround,
  `a` and `b` as their own rules under a slot, over-accepts: the slot takes any expression,
  because the grammar has one nonterminal.
- **Size** — distribution is exponential in the number of alternatives in one pattern, and the
  result is many rule values instead of one (`_unrule` no longer removes "the rule").

The EBNF layer (`examples/ebnf.prs`) is the first program that wants it: `|` is the one EBNF
operator it cannot offer.

## What

Decide whether a pattern gets a choice element, and if so its shape:

- **`_alt` element** — `_alt <branch> … _end`, LL(1) on each branch's first terminal, absent
  branches binding their slots `Nil` like a skipped `_opt`; the lockstep parse of a rule group
  is the model. Open: may a branch be slot-led, may `_alt` sit inside `_rep`, what a slot shared
  by two branches means.
- **Distribution in Protos** — `|` yields a list of patterns, `,` a cross product, installing one
  rule per alternative; no core change, but no alternation inside `_rep`.
- **Neither** — the flat grammar is the limit, alternation stays at rule level.

## Links

`examples/ebnf.prs`, konzept §3.4, ADR 0093 (rule groups). Related: `T-045` (grammar scope).
