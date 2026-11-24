# Sprint — kernel-refine

Date: 2026-11-24 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**Refine the kernel `kernel-build` built: fewer words and natives, and dispatch that pays off.**
The kernel still spells one concept several ways: four slot words for one `slot.sort` axis,
`_bindbody` beside `_bindin`, a native per surface variant (`__SCOPE__`/`__CATCHING__`, …), ~18
syntax words for what could be one. And a slot sort only *checks*, so `int + int` runs ProScript's
`_typeof` cascade. At the end each op family has one native whose variants the prelude spells
(`T-088`), parser-equal rules differing in slot sorts are chosen at bind time (`T-080`), and the
interpreter's grammar is one rule, `__bootstrap__`, with every reader form a native the prelude
installs (`T-089`, ADR 0173, 0174).

**Acceptance signal:**
- `T-079` and `T-081` settled (ADR 0173, 0174); `T-088`, `T-080`, `T-089` shipped; unit tests and corpus green after each, every corpus change reviewed case by case,
  blessed per package.
- The natives count drops from 47 to 44 (`T-088`), `konzept.md` §1.4 lists them completely.
- Bubblesort n=200 re-measured after `T-080`, both builds in one session — the figure
  `compiled-bodies` (`T-077`) is shaped against.

## Non-goals

- **Whether `_glued` returns** (`T-085`): stays Draft, no surface need has shown up yet.
- **coreutils** (`T-053`) and the warning channel (`T-042`): the next sprint.
- **Compiled bodies** (`T-077`) and **the optimised ProScript** (`T-071`): `T-080` only measures.
- **User types** (`T-061`): `T-080` leaves its id space open for them, nothing more.

## Behaviour context

No `docs/behaviour.md`; `docs/konzept.md` holds the rules. The slice this sprint works in:

- **§1.4 Kern-Instruktionen.** Today: the reader forms keep `_` names, `__rule__`/`__ruleright__`/
  `__activate__` are `__name__` syntax, the binary loads `kernel/prelude.prs` (ADR 0170); 47
  natives, a prelude rule maps its slots 1:1 to its native's operands (ADR 0161). Shall change:
  a prelude rule may fix native operands to constants, one native per family — scope, rule,
  lexical rule (`T-088`); possibly `_parse` split into `_match`/`_parse`; the syntax words
  collapse into `__bootstrap__ KEYWORD NATIVE` (`T-089`).
- **§3 slots, ADR 0157.** Today: `_bind`/`_bindplace`/`_bindmacro`/`_bindchar` are four words over
  one sort axis; a sort coerces or fails, never selects. Shall change: `_bindtype T X` with a type
  id; int and float get tags of their own; parser-equal rules differing only in slot sorts form a
  group dispatched at bind by operand values, none matching → RunError naming the sorts (`T-080`).
- **§3 `_bindbody` / `_bindin` (ADR 0141, 0150).** Today: one mode inside, two words and two
  parser cases outside. Shall change: both words stay, over one native `__BINDIN__` (ADR 0174).
- **§1.4 / §3 reader forms (ADR 0170).** Today: 18 reader words are parser cases. Shall change:
  `__bootstrap__ K N` is the only one; each reader form is a native with its own pattern,
  installed by the prelude, shadowable like any rule (ADR 0173, `T-089`).

## Decisions

- [0173](sprint-decisions.md#0173--__bootstrap__-replaces-the-reader-forms-adopted-in-full) — `__bootstrap__` replaces the reader forms in full; built as `T-089` after `T-088` and `T-080`
- [0174](sprint-decisions.md#0174--_bindbody-and-_bindin-stay-two-words-over-one-native) — `_bindbody` and `_bindin` stay two words over one native `__BINDIN__`; no `LIVE` grammar value
- [0177](sprint-decisions.md#0177--natives-carry-a-pattern-_fix-drops-its-slot-slot-names-stay-raw-tokens) — natives carry a pattern, `_fix` drops its slot; reader natives incl. `__SLOT__`; slot names stay raw tokens; `_end` balance across openers
- [0176](sprint-decisions.md#0176--one-slot-word-_bindtype-dispatch-groups-by-slot-sort) — `_bindtype T X` over type ids (`_T_*` prelude keys); int/float tags; parser-equal rules differing in sorts dispatch at bind, youngest first
- [0175](sprint-decisions.md#0175--constant-operands-are-_fix-a-value-op-_parse-splits-into-_match_parse) — constant operands are `_fix N I V`; one native per family; `_parse` splits into `_match`/`_parse`

## Pipeline

| # | Tickets | Workflow | Strategy | Mode | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | `T-079`, `T-081` | cowork-workflow | — | — | done |
| 2 | `T-088` | dynamic-workflow | core · inline | autonomous | to test |
| 3 | `T-080` | dynamic-workflow | light-tdd · delegated | autonomous | to test |
| 4 | `T-089`, `T-090` | dynamic-workflow | core · delegated | autonomous | to test |
| 5 | `T-091` | minimal-workflow | — | — | — |

---

## Board

### Tickets

- [`T-079`](../../backlog/T-079-bootstrap-word.md) `__bootstrap__` as the interpreter's only grammar — Replace the ~18 syntax words of ADR 0161 by `__bootstrap__ KEYWORD NATIVE`, the native carrying its own pattern; the reader forms become native macros · done
- [`T-081`](../../backlog/T-081-bindbody-into-bindin.md) `_bindbody` as `_bindin` under the live grammar? — The kernel has no value for the live grammar; decide whether one earns the merge of `_bindbody` into `_bindin`, or both words stay · done
- [`T-088`](../../backlog/T-088-prelude-constant-operands.md) Prelude rules over natives with constant operands — Let a prelude rule bind a native with some operands fixed (`_scope A` → `__SCOPE__ NIL A`), so op variants that differ only in a flag or mode become one native and their surface words live in `kernel/prelude.prs` · [spec](spec_constant-operands.md) · to test
- [`T-080`](../../backlog/T-080-typed-slots-dispatch.md) Typed slots and dispatch by slot sort — One word `_bindtype T X` carries a slot's sort as a type id, replacing `_bindplace`/`_bindmacro`/`_bindchar`; parser-equal rules differing only in slot sorts are chosen at bind time, so `int + int` reaches a native body without the `_typeof` cascade · [spec](spec_typed-slots-dispatch.md) · to test
- [`T-089`](../../backlog/T-089-bootstrap-reader-natives.md) The reader forms as natives under `__bootstrap__` — Build ADR 0173: one interpreter word `__bootstrap__ KEYWORD NATIVE`, every reader form (`_macro`, the pattern blocks, `_word`, the slot words, `_collect`, `_rule`, `_activate`) a native carrying its own pattern, installed by the prelude's first lines · [spec](spec_bootstrap-readers.md) · to test
- [`T-090`](../../backlog/T-090-ebnf-run-native.md) ebnf `run` takes a native body — `rule ebnf … run __ADD__` wraps the native in a macro, which cannot run, so ProScript spells native overloads as `_register _rule … __ADD__`; let `run` pass a native value through · [spec](spec_bootstrap-readers.md) · to test
- [`T-091`](../../backlog/T-091-arith-elem-families.md) `__ARITH__` and `__ELEM__`: two more native families — Fold the ten binary arithmetic natives into `__ARITH__ OP A B` and the four unary pattern-element constructors into `__ELEM__ KIND A`, their surface words spelled by `_fix` in the prelude (ADR 0175), natives 49 → ~37 · to test
