# Sprint — kernel-build

Date: 2026-11-23 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**Build the kernel `T-036` chose (ADR 0153–0161).** Today every op is a parser word and an
opcode in `eval.ml`, errors are OCaml strings, and several ops carry two purposes. At the end the
interpreter holds the reader, ~18 syntax words and a set of native macros; `core.prs` gives every
other op a frameless rule; errors are thrown values; each op has one purpose. The behaviour
changes land first on today's op structure, so the restructure after them is behaviour-neutral
and measured against a green corpus.

**Acceptance signal:**
- `T-078`, `T-082`, `T-083`, `T-084`, `T-038`, then `T-087` and `T-086` on the new kernel, shipped; unit tests and corpus green after each,
  every corpus change reviewed case by case, blessed per package.
- `konzept.md` §1.4 lists the syntax words and native macros completely.
- The budget of ADR 0160/0162: bubblesort n=200 (August shape, ProScript programs load) at the
  August build's figure, both builds re-measured in one session; a miss schedules `T-077`.

## Non-goals

- **Typed slots and dispatch by slot sort** (`T-080`), **opcode classes** (`T-075`), **`_bindbody`
  into `_bindin`** (`T-081`): the next sprint, on the finished kernel. `T-084` only keeps room
  for `T-080`.
- **Whether `_glued` returns** (`T-085`) and **`__bootstrap__`** (`T-079`): after the build.
- **coreutils** (`T-053`): formatting, the REPL and the corpus runner stay OCaml this sprint.
- **The optimised ProScript** (`T-071`) and **compiled bodies** (`T-077`): the budget was missed, it gets a sprint of its own after coreutils.

## Behaviour context

No `docs/behaviour.md`; `docs/konzept.md` holds the rules. The slice this sprint works in:

- **§1.4 Kern-Instruktionen.** Today: 60 parser words, each an opcode (the list itself has
  drifted, kernel review §8). Shall change: the interpreter holds `__name__` syntax words and
  `__NAME__` native macros only; `core.prs` binds `_name` to them as rules at the tightest
  precedence (`T-084`, `T-038`). The section becomes the complete list.
- **§3.1 rule groups.** Rules differing only in `_glued` form one group (ADR 0131, 0145). Shall
  change: `_glued` and that grouping go (`T-078`, ADR 0165).
- **§5.3 Aktivierung.** Every rule reduction that runs a body opens an activation. Shall change:
  a rule whose body is a native macro reduces without one (ADR 0157, `T-084`); a macro literal is
  still built once per site with its parse cache.
- **§6.3 Kein nicht-lokaler Ausstieg, §6.2 `break`.** Today there is none. Shall change:
  `_catch T M` / `_throw T V`, kernel errors thrown as `[KIND, MESSAGE, WHERE]` to `ERROR`,
  WHERE naming the user's line (ADR 0154, `T-082`).
- **§6.5 `_exec` trägt zwei Semantiken.** Shall change: `_exec M` only activates, `_eval TEXT
  NAME` drives text, `_read P` yields text without the `origin` table; `_parse` failure throws;
  `_setnth`, `NIL_KEY` go; `_len` of a non-sequence is a RunError (ADR 0158, `T-083`).
- **§4.4 Places, §1.4 `_nth`.** Today `_nth` dereferences its operand, so only a rule slot hands
  it a place. Shall change: `_nth` on a key yields the element's place, `_store _nth X I V`
  writes one element in core (ADR 0171, `T-087`).
- **§6.3 `return`, §1.4 `_catching`.** Today a function leaves early only through a flag. Shall
  change: `_catching K M` makes every activation of M a catch target with a fresh tag at K;
  ProScript `return V` / bare `return` leave the innermost `define`d function (ADR 0172, `T-086`).
- **§10 Interpreter — Strukturvorgaben.** The δ-set and the dict defaults get modules of their
  own (ADR 0159); names fixed in `T-084`'s spec.

## Decisions

- [0165](sprint-decisions.md#0165--_glued-leaves-the-kernel-for-the-build) — `_glued` leaves the kernel for the build in one revertible commit; whether it returns is `T-085`
- [0166](sprint-decisions.md#0166--the-details-of-the-throw-channel) — the throw channel's details: structural tags, `ERROR` as a string, one conversion in the innermost frame, the fallback printer in `drive_frame0`
- [0167](sprint-decisions.md#0167--proscript-return-waits-for-the-kernel-build-break-and-try-ship-now) — ProScript `return` waits for `T-038` (`T-086`); `break` and `try` ship
- [0168](sprint-decisions.md#0168--the-details-of-the-purpose-splits) — purpose-split details: `_eval`'s NAME is a path, `_parse` throws on no-match only, `NUMBER_PARSE_M` rethrows non-ParseErrors
- [0169](sprint-decisions.md#0169--native-macros-as-prim-records-_macro-as-a-rule-needs-a-wider-body-balance) — native macros are `prim` records, `opcode` goes, `native.ml`/`defaults.ml`; `_macro` as a rule needs a wider body balance
- [0170](sprint-decisions.md#0170--the-reader-forms-keep-_-names-the-binary-loads-kernelpreludeprs) — the reader forms keep `_` names, `__rule__`/`__ruleright__`/`__activate__` are the only `__name__` syntax; the binary loads `kernel/prelude.prs`
- [0171](sprint-decisions.md#0171--_nth-on-a-key-yields-the-elements-place) — `_nth` on a key yields the element's place; core writes an element as `_store _nth X I V`
- [0172](sprint-decisions.md#0172--proscript-return-over-_catching-k-m) — ProScript `return` over a kernel op `_catching K M`; lexical rule bodies rejected

## Pipeline

| # | Tickets | Workflow | Strategy | Mode | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | `T-078` | minimal-workflow | — | — | — |
| 2 | `T-082` | dynamic-workflow | light-tdd | delegated | [spec](spec_catch-throw.md) |
| 3 | `T-083` | dynamic-workflow | core | delegated | [spec](spec_purpose-splits.md) |
| 4 | `T-084` | dynamic-workflow | core | delegated | [spec](spec_native-macros.md) |
| 5 | `T-038` | dynamic-workflow | core | delegated | [spec](spec_prelude.md) |
| 6 | `T-087` | minimal-workflow | — | — | — |
| 7 | `T-086` | dynamic-workflow | core | inline | [spec](spec_proscript-return.md) |

Row 1 is one commit with nothing else in it. Row 4's spec opens with the `_macro`-as-a-rule spike
and decides whether the opcode type survives. Row 5 closes with the budget measurement. Rows 6–7 were pulled after it (re-plan 2026-11-23): `T-087` settles element places on the prelude's `_nth`, `T-086` completes ADR 0154.

---

## Board

### Tickets

- [`T-078`](../../backlog/T-078-glued.md) `_glued` leaves the kernel for the build — Remove `_glued` and its rule-group handling (ADR 0131, 0145) in one commit that a revert restores, so the kernel build does not carry ~95 lines of parser for a word with no bootstrap user; whether it returns is `T-085` · to test
- [`T-082`](../../backlog/T-082-catch-throw-errors.md) `_catch`/`_throw` and kernel errors as values — Non-local exit is one dynamic mechanism (ADR 0154): ship `_catch T M` / `_throw T V` with tags as values, throw kernel errors as `[KIND, MESSAGE, WHERE]` to the dict default `ERROR`, and print an uncaught one with a fallback printer · [spec](spec_catch-throw.md) · to test
- [`T-083`](../../backlog/T-083-purpose-splits.md) Purpose splits: `_exec`, `_eval`, `_read`, `_parse`, `_setnth`, `_len` — Land ADR 0158 on today's ops: `_exec M` only activates, `_eval TEXT NAME` drives text, `_read P` yields text and the `origin` table goes, `_parse` failure throws, `_setnth` and `NIL_KEY` go, `_len` of a non-sequence is a RunError · [spec](spec_purpose-splits.md) · to test
- [`T-084`](../../backlog/T-084-native-macros.md) Native macros: a rule with a native body reduces without a frame — Add the native macro as a value form (`__NAME__`, pre-filled in the dict, meaningful only as a rule body); a rule whose body is one reduces without an activation (ADR 0157); the δ-set and the dict defaults leave `eval.ml` and `build.ml` for modules of their own (ADR 0159) · [spec](spec_native-macros.md) · to test
- [`T-038`](../../backlog/T-038-three-layer-model.md) Three-layer kernel: `core.prs` over ~18 syntax words — Move the op set onto native macros: the parser keeps ~18 syntax words, `core.prs` gives every other op a frameless rule and owns precedence, interpreter words become `__name__`, the complete list goes into `konzept.md`, and the build meets the August budget · [spec](spec_prelude.md) · to test
- [`T-087`](../../backlog/T-087-nth-place-in-core.md) Writing one list element in core — Core code cannot write one element of a list without a rule: `_nth` dereferences its operand, so `_store (_nth X I) V` fails; decide how a core-only `.prs` addresses an element as a place once `_nth` becomes a `core.prs` rule · to test
- [`T-086`](../../backlog/T-086-proscript-return.md) ProScript `return` over a per-activation tag — Give `define`d functions `return V` / bare `return` over a fresh `_catch` tag per activation (ADR 0154), once the kernel can run a rule body under a catch without losing the body's self-sight · to test
