# T-022 — `_rule` takes a bare sub-pattern, not only `_pattern … _end`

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

- **Summary:** `_rule` demands a `_pattern … _end` wrapper even where the pattern is a single
  `_end`-closed element — `_opt`, `_rep` and `_quote` delimit themselves and should be accepted
  bare, so the four pattern forms read alike
- **Category:** feature
- **Importance:** low
- **Effort:** S
- **Depends on:** none

## Why

`_pattern`, `_opt`, `_rep` and `_quote` are all `_end`-closed sub-patterns read by the same
`read_pelems` recursion, but only `_pattern` may follow `_rule <prec>`. Where a rule's whole
pattern *is* one of the other three, the wrapper carries no information:

```
_rule 95 _pattern _quote _word /* _bind CMT _word */ _end _end   _macro _end
```

The `_end _end` at the tail is the tell — two closers for one construct. The comment rule at
`examples/proscript.prs:1` is the shape every reader meets first, so the noise is paid on line 1.

## What

After `_rule <prec>` / `_ruleright <prec>`, accept `_opt`, `_rep` or `_quote` in place of
`_pattern`: the element is read by the existing recursion (it consumes its own `_end`) and
becomes the rule's one-element pattern. `_pattern … _end` keeps working unchanged.

**Not in scope, and the reason the `_rep` form still will not install:** `install_rule` derives a
rule's role and head from `pattern[0]`, and the nud table is keyed *by* head terminal. A
`_quote`-led pattern has a head (its opening delimiter) and installs; a `_rep`- or `_opt`-led one
has none and stays a BuildError — with a message that names that reason. Whether a headless nud
rule can exist at all is `T-023`.

## Links

Asked for by the user while speccing `T-016`/`T-010`/`T-021`
(`artefacts/pattern-slots/spec_follow-gate.md`, package P4). `install_rule`:
[build.ml:236](../lib/build.ml#L236). Related: `T-023`.
