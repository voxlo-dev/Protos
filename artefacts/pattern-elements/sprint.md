# Sprint — pattern-elements

Date: 2026-10-28 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**What a pattern and a slot can express.** Three gaps in the pattern model share one bug surface
(`build.ml`, `slot_prec`, the lockstep parse of a rule group, ADR 0093). A slot cannot end at a
terminal that is also a led, so `local x = v` is two rules and declares before it evaluates
(`T-048`). A pattern has no choice element, so `{ a | b }` cannot be written and `ebnf.prs` lacks
`|` (`T-044`). A writer binds only a bare key, so every writer × accessor pair needs its own
overload and `m[i][j] = v` cannot be written (`T-014`). These are roadmap sprint 1 because all
three shape the kernel that `T-036` later cuts.

**Acceptance signal:**
- `local x = v` is one ProScript rule, and `local X = X + 1` reads the outer `X`.
- A pattern with `_alt`, also inside `_rep`, parses LL(1). `ebnf.prs` offers `|`.
- `a[i] += v`, `a[i]++` and `m[i][j] = v` work through one place-taking writer each. The per-pair
  setter overloads are gone.
- The whole corpus and every example are green.

## Non-goals

- **Adjacency** (`_glued`, `T-057`) and anything below the token. That is sprint 2,
  `lexical-rules`.
- **Grammar-scoped slots** (`T-045`) and a unit role (`T-043`). That is sprint 3.
- **Backtracking or more lookahead than LL(1)** in `_alt`. A branch is chosen by its first token.
- **The kernel cut** (`T-036`). Places may add a core write primitive, but which layer owns it is
  `T-036`'s question.

## Behaviour context

No `behaviour.md`. `konzept.md` is the slice. What holds today:

- §2 / §4.2 / ADR 0020: a slot followed by a terminal parses at `loosest`, because the terminal was
  assumed to stop the fold. A terminal that is also a led (`=`) is folded into the slot instead.
- §3.3: five bind keywords (`_bind`, `_bindkey`, `_bindmacro`, `_bindchar`, `_binddefer`). Sorts
  are `nil`, `key`, `macro`, `char` and `listof …`. A sort belongs to the rule's pattern position.
- §3.4: the sub-patterns are `_opt` (LL(1), gated on FOLLOW) and `_rep _collect` (stop terminal or
  unit end). A `_rep` body is flat, and alternation exists only between whole rules (a rule group).
- §4.4 / ADR 0064: a `key` slot binds the key raw (lvalue), and the guard judges only literals and
  inline builds. A writer's target is a bare key, and `a[i] = v` is its own overload of `[`
  (ADR 0093). The core writes through one level with `_setnth` (ADR 0078).
- §9 / ADR 0102: ProScript's `local x` is a nud that declares `NIL`, and `=` then writes into it.

What shall change:

- §2 / §4.2: a slot followed by a terminal ends where that terminal stands, even when it is a led
  (ADR 0126).
- §3.4: a new sub-pattern `_alt … _end` with branches, allowed inside `_rep` (ADR 0127).
- §3.3 / §4.4: a sixth bind keyword `_bindplace`, which binds a key plus an index path. Writers
  take places and accessors yield them (ADR 0128).
- §9: `local` becomes one rule, the writers take places, the setter overloads go, and `ebnf.prs`
  offers `|`.

## Decisions

- [0126](sprint-decisions.md#0126--a-slot-ends-at-its-anchoring-terminal) A slot followed by a terminal ends at that terminal even when it is a led; the terminal stops the fold (`T-048`)
- [0127](sprint-decisions.md#0127--patterns-get-a-choice-element-_alt) Patterns get a choice element `_alt … _end`, LL(1) per branch, allowed inside `_rep` (`T-044`)
- [0128](sprint-decisions.md#0128--places-are-a-bind-sort-_bindplace) Places are a bind sort `_bindplace` (key plus index path, folding the key sort); writers take places, accessors yield them (`T-014`)

---

## Board

### Tickets

- [`T-048`](../../backlog/T-048-slot-before-led-terminal.md) A slot cannot end at a terminal that is also a led — A slot followed by a pattern terminal parses at `loosest`, so a terminal that is also a led (`=`) is swallowed; `local x = v` declares before it evaluates · [spec](spec_slot-anchor.md) · to test
- [`T-044`](../../backlog/T-044-alt-pattern-element.md) An alternative inside a pattern — A pattern has no choice element; alternation exists only between whole rules, so `{ a | b }` cannot be written exactly — decide whether patterns get an `_alt … _end` · [spec](spec_alt-element.md) · to test
- [`T-014`](../../backlog/T-014-list-setter-syntax.md) What may be an lvalue? — Every writer (`=`, `+=` …, `++`/`--`, the list setter) binds a bare key, so a writer cannot compose with an accessor — `a[i] += v` needs its own overload, `m[i][j] = v` cannot be written; decide whether a slot can bind a *place* (key plus path) · [spec](spec_places.md) · to test
