# Sprint — lambdas-types

Date: 2026-12-10 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**Code as a value, and a program that shapes its own grammar sets.** Roadmap sprint 12, toward
0.2. A function today exists only as a rule; `T-050` makes it a value a program can pass, return and
apply. `T-061` settles how a program declares its own types, structs and objects on top of that —
decided here, built later. Beside them the surface grows where programs hit walls: `continue`
(`T-110`), ProScript forms for lexical rules (`T-111`) and rulesets written without activating them,
usable as a `_bindin` grammar (`T-112`). The output and formatting path that `T-061`'s
`_string` question stands on is cleaned first: one output native (`T-099`) and a native
concatenation (`T-095`).

**Acceptance signal:**
- `T-050`, `T-095`, `T-110`, `T-111`, `T-112` shipped; `T-099` and `T-061` settled in
  `sprint-decisions.md`, `T-061`'s build tickets in `backlog.md`; unit and Protos tests green after
  each run.
- A ProScript `map` applies a lambda to every element of a list, and a function returns a lambda that
  is applied afterwards.
- `examples/brainfck.prs` writes its grammar with ProScript `rule` and the lexical forms inside a
  ruleset, with no core lexing op.
- Bubblesort n=200 no slower than at `0.1.0` (`bench/bench.py`), `continue` and the new natives
  included. Accepted at 0.194 s against 0.186 s: the sort itself holds, the growth is the load cost of
  the new ProScript forms, left to `T-113`.

## Non-goals

- **Building user types:** `T-061` ends as a decision plus tickets; structs, objects and type hooks are
  a later sprint.
- **Compiled bodies and the kernel review** (`T-077`, `T-103`): roadmap sprint 11 stays next in line
  after this one.
- **Libraries** (`T-055`): `map`/`filter` appear here only as the acceptance check of `T-050`, not as a
  library.
- **Other kernel refinements:** `T-096` (`_end` bootstrappable), `T-085` (`_glued`), `T-042`
  (diagnostics), `T-100` (coreutils reload) stay unscheduled.

## Behaviour context

Slice of `docs/behaviour.md` this sprint touches; `close-sprint` folds the deltas back.

- **Values and types** ([machine](../../docs/behaviour/machine.md#values-and-types)). `_typeof` ids
  0–9 and `16 + e`; a string is a sequence of chars; `struct` is no value type, a field is a rule name →
  index. *Changes:* `T-050` may add a value form (a new id) or build lambdas from macros — its spec
  decides; `T-061` decides what a user type is and how it meets `_typeof`, `_bindtype`, `==`,
  `_string`.
- **Namespaces and activation** ([machine](../../docs/behaviour/machine.md#state)). A namespace ends
  with its activation; resolution is dynamic, innermost-out; a macro keeps its first call site; a place
  into an ended namespace is read through. *Changes:* `T-050` decides capture — a lambda keeps its
  activation alive, or sees only its parameters (ADR 0104's accepted limit).
- **Parse before evaluate** ([machine](../../docs/behaviour/machine.md#execution)). Whether a source
  parses never depends on the dict; a call's arity comes from its rule. *Holds:* a lambda's application
  needs an explicit, delimited form.
- **Output natives** ([prelude](../../docs/behaviour/prelude.md)). `_print` streams without a line
  break, `_output M` captures, `_write` writes a file; coreutils' `_print` reaches the kernel's under
  the alias `_CU_EMIT`. *Changes:* `T-099` decides one native with a destination operand or three.
- **Concatenation** ([coreutils](../../docs/behaviour/coreutils.md#utilities)). `_cat A B` is an
  `_each` loop over `_append`; `_string`, `_join`, `_print` of lists run through it. *Changes:* `T-095`
  makes it native — `__CAT__` or `_append` on two sequences — `_cat` unchanged for callers.
- **Lexical rules and `_bindin`** ([parsing](../../docs/behaviour/parsing.md#lexical-rules)).
  `_lexrule`/`_lexsplit`/`_lexskip` build inactive rules; `_bindin G X` reads under exactly the list
  G. **Rulesets** ([coreutils](../../docs/behaviour/coreutils.md#rulesets)): `_set` always activates
  and files in the current set. *Changes:* `T-111` gives ProScript a form per lexical kind; `T-112`
  opens a set for writing without activation, nested and additive, its rules a grammar value.
- **ProScript control** ([ProScript](../../docs/behaviour/proscript.md#control)). `break` leaves the
  innermost loop, which yields 0; `return` leaves the innermost function. *Changes:* `T-110` adds
  `continue` to every loop form, at no cost to loops without it: it ends the innermost loop's round and
  goes on with the next (`while` tests its condition again); outside a loop it is a RunError. Every loop
  yields 1 at its natural end and 0 after `break` (`for` no longer yields S or N).
- **ProScript lambdas** ([ProScript](../../docs/behaviour/proscript.md)). *Changes:* `T-124` writes a lambda
  `fun (A, B) { … }`, `fun x { … }`, `fun () { … }` in place of `=>`; `fun` is reserved, `( X )` only brackets.

## Decisions

- [0193](sprint-decisions.md#0193--lambdas-types-runs-before-compiled-bodies-t-061-is-settled-only) `lambdas-types` runs before `compiled-bodies` and takes `T-099`, `T-095`, `T-110`, `T-111`, `T-112`; `T-061` is settled here, built later
- [0194](sprint-decisions.md#0194--concatenation-is-a-mode-of-one-sequence-native-__seq__) `__APPEND__` becomes `__SEQ__` with modes `_SEQ_ELEM`/`_SEQ_ALL`; `_append`, `_cat` are prelude `_fix` rules (`T-095`)
- [0195](sprint-decisions.md#0195--output-and-input-are-one-native-each-capturing-output-moves-to-the-test-framework) `__EMIT__ MODE V T` and `__READ__ SRC`; `_print` follows the sink `_SINK`, `_output` becomes a `test.prs` rule, `_CU_EMIT` goes (`T-099`)
- [0196](sprint-decisions.md#0196--a-lambda-is-a-kernel-value-form-one-native-applies-lambdas-macros-and-natives) lambda is value form 10, `__LAMBDA__`/`__APPLY__`, apply takes lambdas, macros, natives (`T-050`)
- [0197](sprint-decisions.md#0197--a-lambda-captures-the-environment-it-was-made-in) lambdas capture their environment: closures (`T-050`)
- [0198](sprint-decisions.md#0198--proscript-writes-lambdas-as-a-b----and-applies-them-as-f) ProScript `(A, B) => { … }`, `F(…)`, trailing block (`T-050`)
- [0199](sprint-decisions.md#0199--a-ruleset-is-on-or-off-_set-follows-it-a-grammar-is-an-off-ruleset) rulesets on or off, `_set` follows; `_activate`/`_deactivate H` (creates off), `_ruleset` yields the previous handle, `_rules`; ProScript `ruleset NAME with { … }`, `activate`/`deactivate`, `rule token|split|skip` (`T-111`, `T-112`)
- [0200](sprint-decisions.md#0200--proscript-lambdas-start-with-the-keyword-fun) ProScript lambdas `fun (A, B) { … }`, `fun x { … }` instead of `=>` (`T-124`)

## Pipeline

| # | Tickets | Workflow | Strategy | Mode | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | `T-110` | minimal-workflow | — | — | — |
| 2 | `T-095`, `T-099` | dynamic-workflow | core · no e2e | inline | done |
| 3 | `T-050`, `T-114` | dynamic-workflow | light-tdd · no e2e | inline | done |
| 4 | `T-111`, `T-112` | dynamic-workflow | core · no e2e | inline | done |
| 5 | `T-122` | cowork-workflow | — | inline | done |
| 5b | `T-124` | cowork-workflow | — | inline | done |
| 6 | `T-061` | shape | — | — | — |

---

## Board

### Tickets

- [`T-110`](../../backlog/T-110-proscript-continue.md) `continue` in ProScript loops — ProScript has `break` and `return` but no `continue`; add it to every loop form without slowing down loops that never use it · feature · low · S · done
- [`T-095`](../../backlog/T-095-sequence-concat-native.md) Concatenating two sequences natively — coreutils' `_cat` joins two sequences element by element in Protos, and every `_print` pays for it; make concatenation native — a new `__CAT__`, or `__APPEND__` taking a second sequence · refactor · medium · S · done · [spec](spec_io-seq-families.md)
- [`T-099`](../../backlog/T-099-io-family-native.md) One native for the output family — `_print`, `_write` and `T-094`'s `_output` are three natives that each send text somewhere; decide whether they become one native with the destination as an operand (ADR 0175), the three words rules over it, `_CU_EMIT` gone, and whether `_input`/`_read` join · decision · low · M · done · [spec](spec_io-seq-families.md)
- [`T-050`](../../backlog/T-050-lambdas.md) Lambdas: functions as values — A function can only exist as a rule (ADR 0106); add a value form with parameters (`{ X Y -> X + Y }`) and an explicit way to apply it, so code can be passed, returned and called · feature · medium · L · done · [spec](spec_lambdas.md)
- [`T-114`](../../backlog/T-114-index-precedence.md) `S[I]` binds looser than a call — ProScript's `F(…)` is a led at 96, `S[I]` stays at 92 below `run`, so the two postfix forms bind differently in a `define` call's last slot; give indexing the call's precedence · ux · low · S · done · [spec](spec_lambdas.md)
- [`T-111`](../../backlog/T-111-proscript-lexical-rules.md) ProScript syntax for lexical rules — ProScript's `rule` writes syntax rules only; a program that adds a literal, a token split or a comment drops to the core `_lexrule`/`_lexsplit`/`_lexskip`; give ProScript a surface form for all three · feature · medium · M · done · [spec](spec_grammar-sets.md)
- [`T-112`](../../backlog/T-112-ruleset-builder.md) Open a ruleset and write rules into it without activating them — Let a program open a ruleset, write rules into it with the normal `rule` (and `T-111`'s lexical) forms without activating them, nest and reopen such sets, and use the result as a grammar for `_bindin` · feature · medium · L · done · [spec](spec_grammar-sets.md)
- [`T-122`](../../backlog/T-122-examples-rework.md) Rework the example programs for the new ProScript — This sprint gave ProScript lambdas, `continue`, lexical `rule` forms and rulesets, but most programs in `examples/` predate them; rework the examples together so each shows one idea in today's idiom and the new features have a home · chore · medium · M · to test
- [`T-124`](../../backlog/T-124-lambda-keyword.md) A keyword instead of `=>` for ProScript lambdas — `add = (a, b) => { a + b }` reads badly aloud and `=>` sits close to `>=`/`<=`; decide whether a lambda is introduced by a keyword, prefix `fun (a, b) { a + b }` or an infix word `(a, b) on { … }`, and which word · decision · medium · M · to test
- [`T-061`](../../backlog/T-061-configurable-type-system.md) A configurable type system: types, objects, structs — A program cannot declare its own types; decide how it defines types, objects and real structs, and how they meet `_typeof`, slot sorts, `==` and `_print` · decision · medium · L · open
