# T-024 — The Brainfuck loop rule runs, but `[ > + + . < - ]` is a RunError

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

- **Summary:** `examples/brainfck.prs` runs its linear part correctly, but the one loop line is
  commented out because it raises `RunError: arithmetic on a non-value` — the sprint's acceptance
  program is green only up to `[ … ]`
- **Category:** bug
- **Importance:** high
- **Effort:** M
- **Depends on:** none

## Why

The sprint `pattern-slots` names `examples/brainfck.prs` as its acceptance signal. As of
2026-08-20 it runs: `+ + + + .` `> + + .` `< - .` print `4 2 3`, which is correct. The last line
is `// [ > + + . < - ]` — commented out, because uncommenting it gives

```
RunError: arithmetic on a non-value (line 43)
  in macro#10 (line 46) <- macro#52 (line 43) <- macro#6 (line 27) <- macro#58 (line 23) <- …
```

So the loop rule `_rule 2 _pattern _word [ _rep _collect _binddefer INNER _end _word ] _end`
installs, dispatches and enters `RUNLOOP` — the failure is inside, at an arithmetic op whose
operand is not a value. This is a runtime bug, **not** a grammar gap: nothing here waits on
`T-021`, `T-022` or the FOLLOW work.

## What

Diagnose and fix. Two leads worth checking first, in this order:

- **`ARR [ CUR ]` reaching the `+`.** `PLUS` is `{ ARR ( CUR ) = ARR [ CUR ] + 1 }`. If the getter
  answers `Nil` — index past the end, or `CUR` holding something other than an int after the
  deferred `INNER` items have run — the `+` sees a non-value and this is exactly the message.
- **`[` as one head terminal serving two rules.** ProScript's list literal is a nud on `[`, the
  element getter a led on `[`, and brainfck installs a *third* rule on `[`. `Grammar.install`'s
  arbitration for a repeated head is what to read (`T-014` is the same collision from the setter
  side).

Fix, then uncomment the line and make the whole program part of the acceptance check.

## Links

Found while speccing `T-016`/`T-010`/`T-021`
(`artefacts/pattern-slots/spec_follow-gate.md`). Related: `T-014` (one head terminal, two rules),
`T-015` (the sequence core by hand).

Settled 2026-08-20 as **ADR 0069** (`artefacts/pattern-slots/sprint-decisions.md`): neither lead
above was the cause. `ARR [ CUR ]` and the three rules on `[` are both fine — the loop line was
folded into one arithmetic expression before it ever ran, because a `_rep` element parsed at the
rule's own precedence (2), below `+`'s 60. The same line of `slot_prec` also kept the list
literal from holding `[ 1 + 2 , 3 ]`.
