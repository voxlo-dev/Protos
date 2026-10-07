# T-041 — Rules sharing a head cannot coexist

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Per head and role the youngest rule wins and every older one is unreachable — rules with a common prefix could instead merge and dispatch at their divergence point on one token, keeping LL(1)
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

`Grammar.install` prepends under the head token and the parser takes `r :: _`, so a second rule on
the same head deletes the first rather than extending it. ADR 0062 recorded the measured cost
(`a [ i ] = v` kills `a [ i ]`, hence `a ( i ) = v`), and ADR 0067 dropped the only remedy then on
the table — PEG ordered choice with backtracking — because it costs the LL(1) property. Overloading
itself was never weighed, only backtracking.

## What

Decide whether rules with the same head merge into one prefix tree, dispatched where they diverge
by the next token alone:

- terminal vs terminal — next token decides
- rule end vs terminal — greedy continuation (dangling-else style); the spec measures which
  existing expressions change meaning (e.g. a terminal that is also an outer led)
- slot vs slot of different type — not decidable by one token → BuildError at install
- identical pattern — redefinition, shadows as today

Decided together with `T-040`: the per-head grammar shape fixes what `_unrule` removes (a shadow-
stack entry vs a branch) and what a rule value must identify. And with `T-023`: both are about how
rules competing for one position are arbitrated. Supersedes ADR 0062 if accepted.

## Links

ADR 0062, 0067 · `lib/grammar.ml` (`install`), `lib/parse.ml` (`led_loop`, `nud`) · `T-014`
(the list setter this would unblock syntactically), `T-023`, `T-040`.
