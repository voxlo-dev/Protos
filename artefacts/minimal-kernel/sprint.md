# Sprint — minimal-kernel

Date: 2026-11-10 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**Decide the kernel the v1.0 build is cut for.** Sprints 1–3 settled what a pattern, a lexical
rule and a grammar are. What remains is the kernel's shape: which ops the parser must know while
reading, which become dict-bound primitives, which move up into Protos code, and which layer model
carries that, four layers (`T-037`) or three (`T-038`). "Minimal" is not the only measure:
size is weighed against usability and understandability, and each op must have a single clear
purpose (ADR 0153). The sprint is a decision sprint and runs in a fixed order. First, the
semantics of non-local exit and catchable errors (`T-017`), because `T-036`'s error, REPL and
runner rows depend on them; this includes whether the loop ops split. Then a review of the
kernel by Fable 5.2 (`T-066`) that covers inventory, purpose and refactoring potential and brings
`T-036` to the present state, plus a reproducible performance baseline (`T-067`). Last, `T-036`
itself.

**Acceptance signal:**
- `T-017` and `T-036` settled as decisions in `sprint-decisions.md`, each indexed in
  `docs/decisions.md`; the chosen layer model's ticket opens roadmap sprint 5, the other closes.
- The review exists (inventory, purpose findings, refactoring potential), its proposed
  refactorings are tickets, and `T-036` reflects it.
- One committed command reproduces the baseline on `main`, with its run-to-run band.

## Non-goals

- **Building the kernel.** No primitive moves into the dict and no keyword leaves the parser.
  That is `T-037`/`T-038`, roadmap sprint 5.
- **Refactoring.** The review proposes; its refactorings become tickets for later sprints.
- **Shipping non-local exit.** `T-017` decides semantics only. Whether it becomes a keyword, a
  primitive or a `core.prs` rule is `T-036`'s call. A spike is allowed and is thrown away.
- **Base layer, lambdas, the warning channel** (`T-053`, `T-050`, `T-042`) build on the
  calling convention this sprint picks; they come after it.

## Behaviour context

No `docs/behaviour.md`; `docs/konzept.md` holds the rules. The slice this sprint works in:

- **§1.4 Kern-Instruktionen**: the fixed instruction set and its arities, which the inventory
  classifies.
- **§6.1–6.3 Kontrollfluss**: two loops on a key, `break` by writing the key, the one-shot loop
  as the base of `if`, and **no non-local exit**. With no jumps, no unit is reached twice. `T-017`
  may amend §6.3, since an unwinding escape never re-enters a unit, and must state what it keeps.
  §6.2's "no `_ifz`, because the surface can build it" is minimality over clarity, which ADR 0153
  makes one criterion among several. A loop-op split reopens it.
- **§6.5 `_exec`**: macro activation vs a string as a nested top level, sharing dict and
  grammar. Unwinding has to define what it does across both.
- **Errors**: kernel errors (`RunError`, `ParseError`, `BuildError`) end the program and carry
  a token position and source name (§6.5). ADR 0032's frame chain must be copied before any
  unwind.
- **§10 Interpreter structure**: the module map that a kernel decision may redraw. A new
  boundary is a decision, not a refactor.

## Decisions

- [0153](sprint-decisions.md#0153--kernel-ops-are-judged-by-purpose-not-only-by-count) Kernel ops are judged by purpose, not only by count: minimality is weighed against usability and understandability
- [0154](sprint-decisions.md#0154--non-local-exit-is-one-dynamic-mechanism-with-tags-as-values) Non-local exit is one dynamic mechanism, `_catch T M` / `_throw T V`; kernel errors throw `[KIND, MESSAGE, WHERE]` to `ERROR`; `return`/`break`/`try` use fresh tags in ProScript
- [0155](sprint-decisions.md#0155--the-loop-ops-split-by-purpose) The loop ops split by purpose: `_while K M`, `_if V T E`, `_sign X`
- [0156](sprint-decisions.md#0156--three-layers-_macro-stays-syntax-a-closed-δ-set-everything-else-in-coreprs) Three layers: `_macro` stays syntax, no `_raw`, a closed δ-set generous on hot paths, policy in `core.prs`
- [0157](sprint-decisions.md#0157--a-primitive-is-a-rule-with-a-native-body-applied-without-a-frame) A primitive is a rule with a native body, applied without a frame
- [0158](sprint-decisions.md#0158--purpose-splits-and-drops-for-the-kernel-build) Purpose splits and drops: `_eval`, `_read P`, `_parse` throws, no `_setnth`/`NIL_KEY`, strict `_len`
- [0159](sprint-decisions.md#0159--the-module-map-splits-primitives-dict-and-formatting) The module map splits primitives, dict and formatting
- [0160](sprint-decisions.md#0160--the-kernel-build-is-held-to-the-august-speed) The kernel build is held to the August speed
- [0161](sprint-decisions.md#0161--the-interpreter-holds-values-and-the-first-rules-syntax-coreprs-gives-every-op-its-rule) The interpreter holds values and the first rule's syntax; `core.prs` gives every op its rule; naming and the kernel sublayers

---

## Board

### Tickets

- [`T-017`](../../backlog/T-017-non-local-exit.md) Non-local exit and catchable errors: one mechanism or three — Decide the semantics of `return`, `break` and a catchable error across frame boundaries — whether they are one mechanism, what an error value carries, and how unwinding meets the frame stack; where the mechanism lives is `T-036`'s call · done
- [`T-066`](../../backlog/T-066-kernel-inventory.md) Kernel review: inventory, purpose and refactoring potential — Review every core op and hard-coded parser keyword: irreducible, mechanism or policy, whether its purpose is single and clear, and where refactoring shrinks or clarifies the kernel; bring `T-036` up to date with sprints 1–3 and `T-017` · to test
- [`T-067`](../../backlog/T-067-perf-baseline.md) A reproducible performance baseline — A committed, one-command benchmark (bubblesort plus load time and a parse-heavy case) with its run-to-run band, measured on `main` before the kernel moves · to test
- [`T-068`](../../backlog/T-068-perf-regression.md) Find where the interpreter lost 4x since August — The same bubblesort program runs ~4x slower than in August, and the function form adds ~60 % on top; find the commits and mechanisms that cost it · to test
- [`T-036`](../../backlog/T-036-minimal-kernel.md) A minimal kernel: two instructions, a quote, and primitives as dict values — Decide the kernel the v1.0 build is cut for: which of the parser's 60 words stay syntax, which become dict-bound primitives and which become Protos code, under which calling convention, and with which layer model, four layers (`T-037`) or three (`T-038`) · done
