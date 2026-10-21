# Sprint — live-bodies

Date: 2026-10-18 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**A body parses like the top level, starting from its own grammar.** Today a macro body is read
whole under the grammar frozen at its definition, so a rule installed inside a body is invisible to
the rest of that body. A `define` inside a function body therefore cannot be called from the
following lines. ProScript works around the freeze: `define` takes its body as raw text, which
needs the nesting quote (ADR 0107) and a `FN_…` trampoline. The sprint makes bodies parse unit by
unit under their snapshot plus their own changes (`T-004`, `T-005`). On top of that, `define`
moves to the ordinary block machinery (`T-051`) and functions get local helper functions (`T-052`).

**Acceptance signal:** a function body defines a helper, calls it on the next line and removes it
with `_unrule`, and the helper can recurse. All of this is in green corpus cases. `define` builds
no source text, and `_quote` stops at the first close again. A body that changes no grammar runs
unchanged: the corpus stays green apart from the expected move of block parse errors.

## Non-goals

- **A grammar scope.** Grammar changes stay global, and cleanup is explicit (ADR 0109). There is no
  automatic `_unrule` at the end of a body.
- **Dynamic grammar (variant B).** A body never sees a rule installed by someone else after its
  snapshot.
- **Lambdas** (`T-050`) and **non-local exit** (`T-017`).
- **`for` scoping its loop variable.** That is a separate question, not part of this sprint.

## Behaviour context

No `behaviour.md`; `konzept.md` is the slice. What holds today:

- §3.1: the grammar is a persistent, versioned map. `_rule`/`_unrule` make a new version, which
  takes effect from the next unit. A macro whose capture is older keeps a removed rule.
- §3.4a / ADR 0107: `_quote` nests when its delimiters differ and its closer is not the line end.
  This exists only for `define`'s raw body.
- §3.4c / ADR 0085: a `_bindbody` slot reads units by **parsing** them up to its stop terminal,
  at the parse time of the enclosing rule, so the grammar cannot grow inside it.
- §3.5 / §5.1 / ADR 0031: a literal's `cap` is the grammar it was parsed under. An executed
  definition captures the grammar current when it runs.
- §5.2: a body is parsed whole at first activation under `cap`, and the result is cached forever.
- §9 / `docs/proscript.md`: `define` reads the pattern and the body raw, installs the rule
  first, then runs `FN_… = { body }` as driven text. `declare` installs only the rule.

What shall change (ADR 0108–0111):

- §5.1/§5.2: the table "top level live / body frozen" collapses. A body parses each unit under
  `cap` plus the grammar changes its own activation has made so far.
- §3.4c: a body's extent is a token balance of its delimiters. A parse error in a block surfaces at
  its first activation.
- §3.4a: the nesting rule leaves `_quote`, and block comments stop nesting.
- §9: `define` binds its body as a block and recaptures it after installing the rule. A function
  may define, call and `_unrule` local functions.

## Decisions

- [0108](sprint-decisions.md) A body parses unit by unit under its `cap` plus the grammar changes of its own activation; rules installed elsewhere after its snapshot stay invisible
- [0109](sprint-decisions.md) Grammar changes stay global; a local function is removed explicitly with `_unrule`, with no grammar scope
- [0110](sprint-decisions.md) A `_bindbody` slot finds its end by a token balance of its delimiters, never by a parse
- [0111](sprint-decisions.md) A core primitive recaptures a macro onto the current grammar; `define` installs the rule, then recaptures the body
- [0112](sprint-decisions.md) Frame grammars by propagation to every frame on the stack; the body cache holds only units parsed under an empty delta
- [0113](sprint-decisions.md) Every rule's body sees the rule itself; `define` builds no source text (supersedes 0111)
- [0114](sprint-decisions.md) `define` installs with `_rule`; `PROSCRIPT_RULES` holds only ProScript's own syntax
- [0115](sprint-decisions.md) `declare` is removed; mutual recursion goes through stored blocks

---

## Board

### Tickets

- [`T-004`](../../backlog/T-004-macro-bodies-parse-live.md) Macro bodies parse live — A body parses unit by unit under its `cap` plus the grammar changes of its own activation; `_bindbody` finds its end by token balance; the body-parse cache and `--parse-dump` follow · [spec](spec_live-bodies.md) · to test
- [`T-005`](../../backlog/T-005-collapse-body-record.md) Collapse the `body` record — `type body = { units : node array }` is a one-field record; collapse it to the bare array, or close the ticket if `T-004` gives it real fields · [spec](spec_live-bodies.md) · to test
- [`T-051`](../../backlog/T-051-quote-flat-again.md) Simplify `_quote` once bodies parse live — `_quote` goes back to stopping at the first close (ADR 0107 reverted), and `define` takes its body through `_bindbody` and recaptures it after installing the rule · [spec](spec_define-on-blocks.md) · to test
- [`T-052`](../../backlog/T-052-local-functions.md) Local functions — A function body may `define` a helper, call it on the following lines and remove it with `_unrule`; `define` yields its rule, and ProScript's rule bookkeeping stays consistent · [spec](spec_define-on-blocks.md) · to test
