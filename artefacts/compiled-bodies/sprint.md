# Sprint — compiled-bodies

Date: 2026-12-12 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**Cheaper reductions, measured.** Roadmap sprint 11, after `0.2.0`. The budget of ADR 0160 is met
(bubblesort n=200 ≈ 0.19 s against 0.47 s), so this sprint lowers the interpreter's cost floor
without a numeric target (ADR 0202): `T-077` decides which step short of a JIT pays — inlining
single-op bodies (`T-125`), compiling cached units to closures (`T-126`) — and the kept steps are
built. Beside it the two known slow spots are found and cut: `define` calls against lambdas
(`T-123`) and the cost of installing a rule (`T-113`). Three small ProScript defects ride along
first (`T-117`, `T-120`, `T-119`).

**Acceptance signal:**
- `T-077` and `T-123` settled in `sprint-decisions.md`; the build tickets they keep shipped; unit
  and Protos tests green after each run.
- Every performance run measured with `bench/bench.py` in one session against the build before it;
  no case slower, the gains recorded in the run's spec.
- A `define` inside `ruleset NAME with { … }` is filed in NAME; an error through that block leaves
  the previous ruleset current; a list literal spans lines.

## Non-goals

- **A numeric speed target** (ADR 0202) and a machine-code JIT.
- **The kernel review** (`T-103`): stays Draft, after this sprint.
- **The benchmark in the test framework** (`T-098`): `bench/bench.py` stays the measure.
- **User types** (`T-061`), **libraries** (`T-055`), the other ProScript UX tickets (`T-115`, `T-116`,
  `T-118`, `T-121`) and kernel refinements (`T-085`, `T-096`, `T-042`, `T-100`).
- **Language changes for speed:** no observable rule of `docs/behaviour/` moves to make something
  faster unless `T-077` decides it as an ADR.

## Behaviour context

Slice of `docs/behaviour.md` this sprint touches; `close-sprint` folds the deltas back.

- **Namespaces and resolution** ([machine](../../docs/behaviour/machine.md#state)). Every key access
  resolves innermost-out, dynamically: a stored helper sees its caller's namespaces, a computed key
  named like a slot hits that slot. *Holds:* `T-126`'s index-resolved slots keep this through a
  fallback; `T-077` decides it.
- **Evaluation** ([machine](../../docs/behaviour/machine.md#evaluation)). Post-order, all slots coerced
  before any binds, operands left to right; two activations share nothing. *Holds* under inlining and
  compilation.
- **Macros and activation** ([machine](../../docs/behaviour/machine.md#macros)). Parses are cached per
  macro value and position; a unit parsed after a grammar change of its own activation is not cached. A
  native body reduces without a frame, namespace or depth count; the depth limit counts frames and a
  RunError names the frame chain. *Changes:* `T-125` lets a single-op body reduce like a native body,
  `T-126` runs cached units compiled — what that does to the frame chain and depth count is `T-077`'s
  call.
- **Grammar versions** ([parsing](../../docs/behaviour/parsing.md#grammar-and-rules)). Every
  `_activate`/`_deactivate` makes a new version; a rule body captures its macro's grammar plus itself;
  an activation ends with its scope. *Holds:* compiled code is invalidated along these versions;
  `T-113` cuts install cost without changing them.
- **Rulesets** ([coreutils](../../docs/behaviour/coreutils.md#rulesets)). `_set` files a rule in the
  current ruleset and follows its on/off state. **Functions** ([ProScript](../../docs/behaviour/proscript.md#rules-and-functions)):
  `define` activates its rule in the caller's scope; `ruleset NAME with { … }` switches back after the
  block. *Changes:* `T-117` routes `define` through `_set`; `T-120` switches back on an error too;
  `T-123` may change how `define` builds its call (a lambda behind the call shape, inner defines
  installed once).
- **Shipped, `T-117`/`T-120`:** `define` installs through `_set` — filed in the current ruleset (not in
  none), activated in the caller's scope only when that ruleset is on; a local helper is filed on each
  call. An error in `ruleset NAME with { … }` switches back to the previous ruleset and is thrown on
  unchanged.
- **Shipped, on the spot:** ebnf has `cap X E` (`_cap` around the element E) and `not "x"` (`_notword`);
  `cap` before a word and `not` before an element are reserved. The demo's `define` is a `rule ebnf` built on them.
- **Shipped, `T-119`:** a slot-led `_opt` with a FOLLOW of its own looks past line breaks (parsing: the
  construct is still open), so `[`, `(` and every comma list may break right after the opener; ProScript's
  comma lists (`[…]`, `F(…)`, `fun (…)`, `( … )`, `run … with (…)`) allow a comma after the last element,
  an empty element between two commas is skipped.
- **Shipped, `T-127`:** `_set` files only a permanent activation; one a scope owns (an inner `define`, a
  rule set in a block of an on ruleset) is filed nowhere and ends with its scope (ADR 0205).
- **Shipped, `T-125` (ADR 0206):** an unscoped rule or lambda body of one unit reduces without a frame:
  its unit runs in the caller's frame with the slot namespace in front, resolving and capturing as in a
  frame of its own; the depth limit still counts it; a RunError's frame chain has no entry for it.
- **Lists** ([ProScript](../../docs/behaviour/proscript.md#lists)). `[a, b, …]`. *Changes:* `T-119` lets
  it span lines.

## Decisions

- [0202](sprint-decisions.md#0202--compiled-bodies-runs-without-a-speed-target) — `compiled-bodies` runs
  without a numeric speed target; `T-077` becomes a decision with `T-125`/`T-126` as its builds;
  `T-103` and `T-098` stay out.

## Pipeline

| # | Tickets | Workflow | Strategy | Mode | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | `T-117`, `T-120` | minimal-workflow | — | — | — |
| 2 | `T-119` | minimal-workflow | — | — | — |
| 3 | `T-123`, `T-113` | dynamic-workflow | light-tdd · delegated | autonomous | — |
| 4 | `T-127` | minimal-workflow | — | — | — |
| 5 | `T-077`, `T-125` | dynamic-workflow | light-tdd · inline | — | — |
| 6 | `T-126` | dynamic-workflow | core · inline | autonomous | — |

---

## Board

### Tickets

- [`T-117`](../../backlog/T-117-define-through-set.md) `define` installs through `_set` — ProScript's `define` activates its call rule with `_activate` directly, so it ignores the current ruleset's on/off state (ADR 0199) and is never filed in the ruleset; route it through `_set` · done
- [`T-120`](../../backlog/T-120-ruleset-block-unwind.md) `ruleset … with` switches back on an error — An error unwinding through a `ruleset NAME with { … }` block leaves NAME the current ruleset, so every later `rule` lands there; switch back to the previous ruleset however the block ends · done
- [`T-119`](../../backlog/T-119-multiline-list-literal.md) A list literal may span lines — `[` … `]` across lines is a ParseError (`expected terminal "]"`), so a long list such as a grammar of rule values cannot be written one element per line · done
- [`T-123`](../../backlog/T-123-define-vs-lambda-speed.md) Lambdas run faster than `define`: find out why, speed up `define`, settle the bench — The examples rewritten on lambdas sort faster than their frozen `define` copies (quicksort n=600: 0.147 s against 0.343 s); find where `define` loses the time, whether it can be cut by building on what makes lambdas fast, and decide which forms the benchmark runs · [spec](spec_define-and-lex-speed.md) · done
- [`T-113`](../../backlog/T-113-rule-install-cost.md) Installing a rule costs about 0.2 ms — Each `_set` rule a language installs adds about 0.2 ms to its load (10 dummy rules: +2 ms on ProScript's 0.085 s), so every new ProScript form makes every program start slower; find where the install time goes and cut it · [spec](spec_define-and-lex-speed.md) · done
- [`T-077`](../../backlog/T-077-compiled-bodies.md) Compiled bodies: which step, what invalidates, what the fallback costs — Stop paying one activation per rule reduction — decide which of two steps short of a JIT to build (inline bodies that are a single op over their slots, `T-125`; compile cached units to closures with slots resolved by index, `T-126`), what invalidates compiled code on a grammar change, and what the dynamic-resolution fallback costs · [spec](spec_inline-bodies.md) · done
- [`T-125`](../../backlog/T-125-inline-trivial-bodies.md) Inline rule bodies that are a single op over their slots — A rule whose body is one op over its slots (`{ _add A B }`) still pushes a frame per reduction, while a native body reduces without one; reduce such a body the way a native body is reduced, with no observable difference · [spec](spec_inline-bodies.md) · done
- [`T-126`](../../backlog/T-126-compiled-units.md) Compile cached units to closures with slots resolved by index — A macro's units are parsed once and cached, yet every evaluation redoes the per-node work — slot shapes, operand sorts, allocations, name resolution; compile a cached unit to closures that decide these once, slots reached by index, falling back to name resolution where the language demands it · [spec](spec_compiled-units.md) · to test
- [`T-127`](../../backlog/T-127-local-helper-filing-grows.md) A local helper is filed again on every call — A `define` inside a function is filed in the current ruleset and in coreutils' `_CU_ORDER` on every call, so both lists grow with every call of the function and keep rules long withdrawn; decide what filing a rule activated in a scope means · done
