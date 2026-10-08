# Sprint — core-hygiene

Date: 2026-10-07 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**Clear the ground before the namespace.** `T-030` (activation namespaces) is the next large
semantic change, and it will move every slot binding in ProScript. This sprint takes everything
that is sensible to settle *before* it and does not depend on it: the binding step that reads its
own writes (`T-034`), output that only appears after the run (`T-033`), source comments that
describe a system that no longer exists (`T-035`), and the sequence core that is hostile to code
written directly against it (`T-015`, `T-020`, `T-019`) — plus the one parser-dispatch decision
that stands alone (`T-023`) and removable grammar rules (`T-040`).

**Acceptance signal:** `B <+> A` prints `2 1` and ProScript's `TEMP` rescues are gone; a failing
program shows what it printed before the error; no comment in `lib/`/`bin/` narrates history or
runs past ~5 lines; `" a " + " b "` concatenates; `_unrule R` takes back the rule
`R = _rule …` installed; and `T-020`/`T-023` each stand as an ADR.

## Non-goals

- **Activation namespaces and everything behind them** — `T-030`, `T-031`, `T-032`, `T-017`.
  `T-034` fixes a single binding step reading its own writes; two activations sharing one set of
  keys stays broken (nested `while`, `corpus/recursion` unchanged).
- **Places as lvalues** (`T-014`). Which namespace a `_bindkey` key resolves in is `T-030`'s
  answer; a place slot builds on it, so it waits.
- **`_unpack`/`_unpackmacro`** (`T-006`) — a `_raw` quote from `T-036` would absorb it.
- **Live macro bodies** (`T-004`/`T-005`, deliberately closed) and the **corpus rework** (`T-013`).
- **The minimal kernel and layer models** (`T-036`–`T-039`, Draft). `T-023` is decided with
  `T-039` in view — a number rule is exactly a nud without a fixed head — but nothing is built for it.

## Behaviour context

The rulebook is `docs/konzept.md`; the slice this sprint touches:

- **§4.2 Post-order eval** — the invariant "every slot operand is evaluated before any slot is
  written" holds for flowed values only; a bare key is dereferenced in the write phase. The
  caveat paragraph and its authoring rule (a slot key must not be a bare operand of an expression
  that binds it) **shall be replaced by the invariant itself** (`T-034`, ADR).
- **§4.4 Bind coercion** — `_bind` derefs once at bind time, `_bindkey` binds raw. Unchanged in
  meaning; `T-034` only moves *when* the deref happens relative to sibling stores.
- **§2 Type system** — `char` is "a codepoint, narrowed to int"; `string` is `listof char`, and
  `_nth` on a string yields an int. **May change** with `T-020` (char as its own value form) and
  `T-015` (`_char` cast). Fixed regardless: an empty string stays distinguishable from an empty
  list (ADR 0037), and `_setnth`/`_append` construct new sequences (value semantics, ADR 0078).
- **§1.4 Core instructions** — `_append` takes an element; there is no sequence initialiser and
  no `_char` cast. **Shall change** per `T-015`'s decisions.
- **§3 / §3.1 Parsing** — nud rules are keyed by their head terminal. **May change** with
  `T-023` (a unit-level dispatch role), or the rejection becomes a stated rule.
- **§3.1–§3.2 Grammar versions and capture** — install only ever grows the grammar. **Shall
  change** (`T-040`): `_rule` yields a rule value, `_unrule` removes it as a new version; captured
  grammars (`cap`) keep it. **§4.3** — a `_rule` line now has a value, so it counts for the
  result register.
- `_print` semantics are unchanged; a plain run and the REPL now write each `_print` to stdout as it
  happens, so output before an error or an `_input` is visible (`T-033`); `--trace` still dumps the log.

## Decisions

- **0088** — End of input counts as a line end · [sprint-decisions.md](sprint-decisions.md#0088--end-of-input-counts-as-a-line-end)
- **0089** — A grammar rule is a value; `_unrule` removes it, `_del` stays a dict operation · [sprint-decisions.md](sprint-decisions.md#0089--a-grammar-rule-is-a-value-_unrule-removes-it-_del-stays-a-dict-operation)
- **0090** — A bind step reads every operand before it writes any slot · [sprint-decisions.md](sprint-decisions.md#0090--a-bind-step-reads-every-operand-before-it-writes-any-slot)
- **0091** — A char is its own scalar value; kernel arithmetic is permissive · [sprint-decisions.md](sprint-decisions.md#0091--a-char-is-its-own-scalar-value-kernel-arithmetic-is-permissive-float-contagious-otherwise-left-determined)
- **0092** — Empty sequences as preset keys, `_char`; concatenation is grammar · [sprint-decisions.md](sprint-decisions.md#0092--the-core-spells-empty-sequences-as-preset-keys-and-casts-with-_char-concatenation-is-grammar)
- **0093** — Rules sharing a head form a group, chosen LL(1) where their patterns diverge · [sprint-decisions.md](sprint-decisions.md#0093--rules-sharing-a-head-form-a-group-chosen-ll1-where-their-patterns-diverge)
- **0094** — A rule needs a head terminal · [sprint-decisions.md](sprint-decisions.md#0094--a-rule-needs-a-head-terminal)

`T-015`/`T-020` are settled (0091/0092), `T-041`/`T-023` (0093/0094).

---

## Board

### Tickets

- [`T-033`](../../backlog/T-033-print-is-buffered.md) `_print` output is held back until the run ends — A plain run writes `_print` output only after the program finishes, so everything printed before an error is lost, a prompt before `_input` never appears, and a long loop shows nothing · to test
- [`T-034`](../../backlog/T-034-bind-reads-its-own-writes.md) A rule's slot binding reads its own writes — A bare identifier operand is dereferenced only when its slot is stored, after sibling slots are already written — so `B <+> A` into slots `A`/`B` yields `2 2` instead of `2 1`, and ProScript needs `TEMP` rescues to avoid it · to test
- [`T-035`](../../backlog/T-035-comment-sweep.md) Comments in `lib/` and `bin/` describe a system that no longer exists — Source comments assert removed mechanisms as fact, narrate history, and run to essay length — correct them, strip the history, and move the long explanations to `docs/` · to test
- [`T-015`](../../backlog/T-015-sequence-core-by-hand.md) The sequence core is unusable by hand — The core cannot make an empty or computed sequence, `_append` takes only an element, and there is no `_char` cast — the sequence core works as specified and stays hostile to code written directly against it · [spec](spec_char-and-sequences.md) · to test
- [`T-020`](../../backlog/T-020-char-as-value-subtype.md) Is a character its own value, or just an int? — A character is an int at runtime, so `_nth " Hallo " 0` answers `72` and `_typeof` cannot tell a char from a number — revisit ADR 0039 and decide whether `char` becomes a real value form beside int and float · [spec](spec_char-and-sequences.md) · to test
- [`T-019`](../../backlog/T-019-overloaded-plus.md) `+` overloads on the sort of its operands — `" a " + " b "` is a RunError — with `_typeof` available, `ADD_M` can dispatch on its operands' sort and concatenate strings and lists instead of failing · [spec](spec_char-and-sequences.md) · to test
- [`T-023`](../../backlog/T-023-headless-nud-rule.md) Can a rule have no head terminal? — A rule whose pattern begins with `_rep` or `_opt` has no head terminal, so the head-keyed nud table cannot hold it — "this rule matches the whole unit" is a different dispatch, not a missing case · [spec](spec_rule-groups.md) · to test
- [`T-040`](../../backlog/T-040-removable-rules.md) Grammar rules cannot be removed — Once installed, a rule holds for the rest of the run — `_rule` should yield the rule as a value, and `_unrule` should remove exactly that rule again · [spec](spec_rule-groups.md) · to test
- [`T-041`](../../backlog/T-041-rule-overloading.md) Rules sharing a head cannot coexist — Per head and role the youngest rule wins and every older one is unreachable — rules with a common prefix could instead merge and dispatch at their divergence point on one token, keeping LL(1) · [spec](spec_rule-groups.md) · to test
