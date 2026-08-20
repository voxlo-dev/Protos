# T-020 — Is a character its own value, or just an int?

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

- **Summary:** A character is an int at runtime, so `_nth " Hallo " 0` answers `72` and `_typeof` cannot tell a char from a number — revisit ADR 0039 and decide whether `char` becomes a real value form beside int and float
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-018` — its id table is what makes the confusion measurable. — **met**, shipped in sprint `pattern-slots` (2026-08-20); the ticket file dissolved at close, the record is the frozen board plus its ADRs

## Why

ADR 0039 gave `char` a *name* but not a *type*: `tag_ok TChar (Val (Int _))` holds
([eval.ml:32](../lib/eval.ml#L32)), so a character simply **is** an int. Structurally that is
already the right answer — a string is nothing but `VSeq (TChar, …)`, there are zero string
opcodes, and `seq_of_string` only decodes UTF-8 into codepoints. The interpreter's remaining
string knowledge is three I/O-and-display sites, not a data structure.

But the identity leaks where a character is held *alone*. `corpus/string-as-chars` has it blessed:
`C : value = 72`, and `_print C` emits `72` rather than `H`. `T-018` makes it worse by making it
visible — `_typeof` must answer `int` for a character, so its id table needs a "char" id that no
value ever returns.

## What

Decide whether `char` becomes a real value form beside `Int` and `Flt`. Either answer must be
written down; today's is an accident of ADR 0039 rather than a decision.

**What it would not buy:** the `TChar` tag does **not** disappear. An empty string and an empty
list have no element to derive a tag from and must stay distinguishable — ADR 0037, `T-011`, and
the blessed `CHARS : string = ` line all turn on exactly that case.

**What it costs, already pinned by the corpus:** `chars[ 72 97 108 108 111 ]` builds a string from
bare int literals and `_append T 33` appends `!` as a number. Both break. A character literal
syntax and/or a `_char` cast beside `_int`/`_float` (ADR 0042 built the slot for it) would be part
of the answer, not an afterthought.

## Links

Revisits ADR 0039. ADR 0037, ADR 0042. Related: `T-018` (id 7), `T-015`.
