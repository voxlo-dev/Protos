# T-018 — `_typeof`: the sort becomes observable at runtime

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

- **Summary:** A program cannot ask what it is holding — `_typeof` answers with a small int id, making an absent `_opt`, a string-vs-list and a macro-vs-value distinction testable from ProScript for the first time
- **Category:** feature
- **Importance:** high
- **Effort:** S (core op) + S (id table & aliases)
- **Depends on:** none in the interpreter — but the id space is fixed by `T-011`'s sort set, so land it after

## Why

ProScript has no way to interrogate a value. Every workaround fails differently: `_whilenot0` on
`Nil` **raises** rather than answering false; `_len` answers `1` for a scalar *and* for `Nil`
([eval.ml:133](../lib/eval.ml#L133), deliberately — "a scalar has length 1, not an error"); and a
`_bindcollect` counting trick is out because an absent `_opt` binds `Nil`, not an empty list. The
only sort that is testable today is *macro*, and only via `_exec` on `Nil` being a no-op
(ADR 0015).

That gap is what forced the list setter onto `( )` (`T-014`): the single-rule form
`a [ i ] _opt = v _end` parses, but the macro cannot tell "the `_opt` was absent" from "the value
was `0`". It is also why no operator can be overloaded — `ADD_M` is `_add ACC OP` and has no way
to notice that both operands are strings.

This is the runtime half of the sprint's thesis. ADR 0065 makes a slot's sort spellable **in the
pattern**; `_typeof` makes it observable **at runtime**. Without it, ADR 0066's stronger `_opt`
mostly produces optional slots that no program can inspect.

**Int ids, not names.** A string answer would need string equality bootstrapped first, i.e. a
character loop, ahead of everything that uses characters. Ints make the comparison a `_sub`.

## What

A core op `_typeof <any>`, arity 1, answering a small int id. It replaces the `_isnil` that
ADR 0067 originally proposed — `_typeof X` = 0 **is** the nil test.

One id space serves both value forms and element tags, sequences composed as `16 + <elem-id>`:

| id | as a value | as an element tag |
| --- | --- | --- |
| 0 | `Nil` | `value` (`TNil`/`TValue`, merged by ADR 0065) |
| 1 | `Key` | `key` |
| 2 | `Macro` | `macro` |
| 3 | `Pat` | `pattern` |
| 4 | `NT` | `slot` |
| 5 | `Val (Int _)` | — |
| 6 | `Val (Flt _)` | — |
| 7 | *not yet* — see `T-020` | `char` |
| `16 + t` | `VSeq (tag, _)` | — |

So `string` = 23, `listof value` = 16, `listof key` = 17, `listof macro` = 18 (which is what
`examples/brainfck.prs`'s `_collect _binddefer INNER` produces). "Is it a sequence" is `t >= 16`,
the element sort is `t - 16`.

**Id 7 is not returned for a value today.** A character *is* an int at runtime —
`seq_of_string` builds `Val (Int codepoint)` ([types.ml:227](../lib/types.ml#L227)) and
`tag_ok TChar (Val (Int _))` holds ([eval.ml:32](../lib/eval.ml#L32)). ADR 0037 puts the tag on
the sequence, not on the element, so `char` is meaningful only as a tag. Writing that down is the
point; hiding it would make the table lie. Whether it *stays* true is `T-020` — the id is reserved
rather than forbidden, so the table survives that decision either way.

Also in scope: named aliases for the ids in `proscript.prs`, so programs compare against a name
rather than a magic number.

**Three things this ticket must settle in its spec:**

- **The result convention.** Every arity-1 core op writes its result into the first operand's
  target ([eval.ml:129](../lib/eval.ml#L129)), so `_typeof ACC` would *destroy* `ACC` before the
  dispatch can use it — every overloaded operator and every `T-014` access would pay a TEMP copy
  and the ACC/OP aliasing rule. `_typeof` is the first core op that is a *predicate* rather than a
  transformation, so breaking the convention is arguable; deliberately left to the spec, which can
  see the real call sites.
- **Nesting.** `16 + t` has no answer for `VSeq (TSeq _, _)`. That is `T-009`'s open rank ≥ 2
  question — until it is settled, nested sequences need a defined behaviour here (reserve, or
  raise), not an accident.
- **Alias naming.** Bare `nil`/`key`/`macro` as dict keys collide in spelling with ADR 0065's
  pattern sort-words. Different worlds (the meta cursor never runs the grammar), but same
  spelling; `proscript.prs` otherwise uses SHOUTY names for its constants (`NEGONE`).

## Links

Supersedes the `_isnil` proposal in ADR 0067. ADR 0037 (the tag rides on the value), ADR 0015,
ADR 0065. Related: `T-014` (its actual unblocker), `T-019`, `T-020` (owns id 7's future),
`T-009`, `T-015`.
