# Sprint — docs-rewrite

Date: 2026-11-28 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**The kernel is done; give it the docs and the ProScript it deserves.** ProScript is rewritten as
the efficient implementation every program loads (`T-071`), completed (`T-049`) and rid of its two
parse bugs (`T-101`, `T-102`); the examples are brought up to it (`T-104`). The docs move to the
workspace schema (ADR 0184): `docs/behaviour.md` becomes the rulebook and `konzept.md` an artefact
(`T-105`), and the user gets real product docs under `docs/product/` — a reference per layer
(`T-106`) and a tutorial that builds a simpler ProScript step by step (`T-107`, ADR 0185).

**Acceptance signal:**
- `T-071`, `T-049`, `T-101`, `T-102`, `T-104`, `T-105`, `T-106`, `T-107` shipped; unit tests and
  Protos tests green after each run.
- Bubblesort n=200 measured on the old and the new `proscript.prs` in one session (`T-077`'s
  baseline).
- No durable doc, source comment or open ticket points at `docs/konzept.md`, `docs/proscript.md`
  or `Projektdokumentation.md`.
- A reader can follow the tutorial from the REPL to the whole demo, every step running.

## Non-goals

- **Compiled bodies** (`T-077`): next sprint, shaped on this sprint's measurement.
- **Lambdas, user types, libraries** (`T-050`, `T-061`, `T-055`).
- **Kernel changes:** the rewrite and the docs stand on today's kernel; a kernel gap they find
  becomes a ticket, not a fix here. Kernel refinements (`T-095`, `T-096`, `T-099`) stay unscheduled.
- **A docs site:** `docs/product/` is Markdown in the repo; publishing it is later.
- **Rewriting the history:** `artefacts/` and `docs/decisions.md` stay as they are, German included.

## Behaviour context

No `docs/behaviour.md` yet; `docs/konzept.md` is the rulebook until `T-105` replaces it, plus the
deltas the coreutils sprint left unfolded (`artefacts/coreutils/sprint.md`, Behaviour context).

- **§9 ProScript.** Today: one source `examples/proscript.prs`, loads ebnf/regex/numbers as
  modules, rules filed in its ruleset, `docs/proscript.md` its guided reading. Shall change: the
  same surface on core ops (`_if`/`_sign` inline, raw `_macro` bodies, `_local`/`_exec` direct),
  `+` with native int/float group members again; new `for … of`, `for i in n`, `switch`; `run K = 7`
  unaffected by a slot-led define; a `"` does not pair across `_unload PROSCRIPT`.
- **§1.4 / coreutils layers** (ADR 0161, 0180–0182): prelude → coreutils → notation modules →
  languages, unchanged; the reference documents them as shipped.
- **Docs.** Shall change: rules in `docs/behaviour/` per layer (English); `konzept.md`,
  `proscript.md`, `Projektdokumentation.md` frozen in `artefacts/docs-rewrite/`; user docs in
  `docs/product/` (reference 0–4, tutorial); a new `examples/proscript-demo.prs`.

## Decisions

- [0184](sprint-decisions.md#0184--docs-on-the-workspace-schema-behaviourmd-product-docs-konzeptmd-frozen) — docs on the workspace schema: `behaviour.md` the rulebook, `docs/product/` the user docs in English, `konzept.md`, `proscript.md`, `Projektdokumentation.md` frozen as artefacts
- [0185](sprint-decisions.md#0185--the-proscript-demo-is-a-new-simpler-implementation-written-with-the-tutorial) — the ProScript demo is a new, simpler implementation written with the tutorial, not today's source

## Pipeline

| # | Tickets | Workflow | Strategy | Mode | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | `T-071`, `T-049`, `T-101`, `T-102` | dynamic-workflow | — | — | — |
| 2 | `T-104` | minimal-workflow | — | — | — |
| 3 | `T-105` | dynamic-workflow | — | — | — |
| 4 | `T-106` | dynamic-workflow | — | — | — |
| 5 | `T-107` | cowork-workflow | — | — | — |

---

## Board

### Tickets

- [`T-071`](../../backlog/T-071-proscript-hot-paths.md) An optimised ProScript written in core Protos — Rewrite `proscript.prs` as the efficient implementation programs load, hand-written on core ops with `_if` and `_sign`, same surface and behaviour; the tutorial's simpler `proscript-demo.prs` is written fresh in `T-107` (ADR 0179, 0185) · open
- [`T-049`](../../backlog/T-049-proscript-surface-completion.md) ProScript covers every core instruction — A ProScript program still has to drop to raw `_`-instructions for some loop shapes; the efficient `proscript.prs` gets the missing forms — flexible `for` (`of`, bare count) and `switch` — while the tutorial's demo leaves them out (ADR 0179, 0185) · open
- [`T-101`](../../backlog/T-101-proscript-quote-pairs-across-unload.md) A ProScript `"` pairs with a later one across `_unload PROSCRIPT` — a `"` inside an unfinished construct under ProScript (the `"c'` in a `regex … end`) pairs with any later `"` in the file, even after `_unload PROSCRIPT`, and swallows the lines between; a scope's closing `end` is lost and the parse fails with "expected terminal end" · open
- [`T-102`](../../backlog/T-102-slot-led-define-captures-run.md) A slot-led `define` captures `run K = 7` — once a slot-led function exists (`define A mxmax B`), `run K = 7` fails with `_exec: expected a macro, got a int`: `K = 7` is read as `run`'s slot; without such a define it works · open
- [`T-104`](../../backlog/T-104-examples-review.md) Review and improve the example programs — Go through every program in `examples/` against the efficient ProScript: each one runs, shows one idea cleanly, and reads as a program a newcomer would want to copy; trim, fix or replace the ones that don't · open
- [`T-105`](../../backlog/T-105-behaviour-rulebook.md) `docs/behaviour.md`: the rulebook, and `konzept.md` as an artefact — Write `docs/behaviour.md` to the workspace schema — the declarative rulebook of the shipped language, split per layer under `docs/behaviour/` (kernel, prelude, coreutils, notation modules, ProScript) — and freeze `docs/konzept.md` into `artefacts/docs-rewrite/`, with a short history from the first concept to v3 (ADR 0184) · open
- [`T-106`](../../backlog/T-106-product-reference.md) Product reference: natives, prelude, coreutils, modules, ProScript — End-user reference under `docs/product/reference/`, one page per layer — 0 kernel natives, 1 prelude, 2 coreutils, 3 notation modules (ebnf, regex, numbers), 4 ProScript — each word with its form, operands, result and a short example, dry and complete (ADR 0184) · open
- [`T-107`](../../backlog/T-107-proscript-tutorial.md) ProScript tutorial: build a simpler ProScript step by step — An interactive tutorial `docs/product/tutorials/proscript.md` that builds a simplified ProScript from the core up — REPL-driven, short steps, in the style of `Projektdokumentation.md` — together with its source `examples/proscript-demo.prs`, smaller than today's ProScript; `docs/proscript.md` and `Projektdokumentation.md` retire into artefacts (ADR 0184, 0185) · open
