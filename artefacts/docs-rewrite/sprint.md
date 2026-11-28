# Sprint — docs-rewrite

Date: 2026-11-28 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**Protos 1.0: the kernel is done; give it the docs and the ProScript it deserves.** This sprint
sets the 1.0 scope (ADR 0186); `release` publishes it after the close. ProScript is rewritten as
the efficient implementation every program loads (`T-071`), completed (`T-049`) and rid of its two
parse bugs (`T-101`, `T-102`); the examples are brought up to it and every program's comments cleaned (`T-104`). The docs move to the
workspace schema (ADR 0184): `docs/behaviour.md` becomes the rulebook and `konzept.md` an artefact
(`T-105`), and the user gets real product docs under `docs/product/` — a reference per layer
(`T-106`) and a tutorial that builds a simpler ProScript step by step (`T-107`, ADR 0185); `AGENTS.md` and `README.md` are rewritten over them (`T-108`).

**Acceptance signal:**
- `T-071`, `T-049`, `T-101`, `T-102`, `T-104`, `T-105`, `T-106`, `T-107`, `T-108` shipped; unit tests and
  Protos tests green after each run.
- Bubblesort n=200 measured on the old and the new `proscript.prs` in one session (`T-077`'s
  baseline).
- No durable doc, source comment or open ticket points at `docs/konzept.md`, `docs/proscript.md`
  or `Projektdokumentation.md`.
- No `.prs` comment cites a ticket or an ADR.
- A reader can follow the tutorial from the REPL to the whole demo, every step running.

## Non-goals

- **Everything after 1.0** (ADR 0186): compiled bodies (`T-077`, shaped on this sprint's
  measurement), the final kernel review (`T-103`), lambdas, user types, libraries (`T-050`,
  `T-061`, `T-055`) — 1.1 and later.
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
- **Programs.** Shall change: every `.prs` comment English and general, no ticket/ADR references;
  `examples/` holds one idea per file: `fakultaet`, `mixfix` and `return` become `functions` and
  `control`; new are `calc` (a language on coreutils without ProScript), `regex-demo`,
  `numbers-demo` and `helloworld-bare` (`say` built from `__bootstrap__` under `--bare`). The
  `ebnf`, `regex` and `numbers` demos run on coreutils and their one module alone, no ProScript;
  every ProScript program loads it with `_coreutils` + `_import _word proscript.prs`.
- **Docs.** Shall change: rules in `docs/behaviour/` per layer (English); `konzept.md`,
  `proscript.md`, `Projektdokumentation.md` frozen in `artefacts/docs-rewrite/`; user docs in
  `docs/product/` (reference 0–4, tutorial); a new `examples/proscript-demo.prs`.

## Decisions

- [0184](sprint-decisions.md#0184--docs-on-the-workspace-schema-behaviourmd-product-docs-konzeptmd-frozen) — docs on the workspace schema: `behaviour.md` the rulebook, `docs/product/` the user docs in English, `konzept.md`, `proscript.md`, `Projektdokumentation.md` frozen as artefacts
- [0185](sprint-decisions.md#0185--the-proscript-demo-is-a-new-simpler-implementation-written-with-the-tutorial) — the ProScript demo is a new, simpler implementation written with the tutorial, not today's source
- [0186](sprint-decisions.md#0186--protos-10-is-this-sprint-everything-else-is-11) — Protos 1.0 is this sprint's state; compiled bodies, the kernel review, lambdas, types and libraries are 1.1+
- [0187](sprint-decisions.md#0187--an-absent-optional-anchor-reparses-its-slot-at-the-rules-precedence) — an absent optional anchor reparses its slot at the rule's precedence (`T-102`, kernel fix)
- [0188](sprint-decisions.md#0188--proscript-strings-and-chars-end-at-their-line) — ProScript strings and chars end at their line (`T-101`)
- [0189](sprint-decisions.md#0189--proscripts-operator-bodies-are-raw-macros-with-no-native-members) — ProScript's operator bodies are raw macros, no native members; notations stay loaded (`T-071`)
- [0190](sprint-decisions.md#0190--for--of-iterates-indices-for-i-in-n-counts-switch-chains-like-if--else) — `for … of` indices, `for I in N` counts, `switch` chains like `if … else` (`T-049`)
- [0191](sprint-decisions.md#0191--escapes-in-proscript-strings-and-chars) — escapes in ProScript strings and chars, `"""…"""` verbatim

## Pipeline

| # | Tickets | Workflow | Strategy | Mode | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | `T-071`, `T-049`, `T-101`, `T-102` | dynamic-workflow | core, no e2e | inline | done |
| 2 | `T-104` | minimal-workflow | — | inline | done |
| 3 | `T-105` | minimal-workflow | — | inline | done |
| 4 | `T-106` | minimal-workflow | — | inline | done |
| 5 | `T-107` | cowork-workflow | — | inline | done |
| 6 | `T-108` | minimal-workflow | — | inline | done |

---

## Board

### Tickets

- [`T-071`](../../backlog/T-071-proscript-hot-paths.md) An optimised ProScript written in core Protos — Rewrite `proscript.prs` as the efficient implementation programs load, hand-written on core ops with `_if` and `_sign`, same surface and behaviour; the tutorial's simpler `proscript-demo.prs` is written fresh in `T-107` (ADR 0179, 0185) · [spec](spec_proscript-rewrite.md) · done
- [`T-049`](../../backlog/T-049-proscript-surface-completion.md) ProScript covers every core instruction — A ProScript program still has to drop to raw `_`-instructions for some loop shapes; the efficient `proscript.prs` gets the missing forms — flexible `for` (`of`, bare count) and `switch` — while the tutorial's demo leaves them out (ADR 0179, 0185) · [spec](spec_proscript-rewrite.md) · done
- [`T-101`](../../backlog/T-101-proscript-quote-pairs-across-unload.md) A ProScript `"` pairs with a later one across `_unload PROSCRIPT` — a `"` inside an unfinished construct under ProScript (the `"c'` in a `regex … end`) pairs with any later `"` in the file, even after `_unload PROSCRIPT`, and swallows the lines between; a scope's closing `end` is lost and the parse fails with "expected terminal end" · [spec](spec_proscript-rewrite.md) · done
- [`T-102`](../../backlog/T-102-slot-led-define-captures-run.md) A slot-led `define` captures `run K = 7` — once a slot-led function exists (`define A mxmax B`), `run K = 7` fails with `_exec: expected a macro, got a int`: `K = 7` is read as `run`'s slot; without such a define it works · [spec](spec_proscript-rewrite.md) · done
- [`T-109`](../../backlog/T-109-import-error-lost-after-nested-import.md) A module's error is lost once it has imported another module — an error in a module after its own `_import` of another module is swallowed: the load stops at the failing line, the importer goes on and the run exits 0 · done
- [`T-104`](../../backlog/T-104-examples-review.md) Review the programs and clean their comments — Every `.prs` program (`kernel/`, `examples/`, `test/protos/`) gets clean, general English comments with no ticket or ADR references; the examples are brought up to the efficient ProScript, each showing one idea a newcomer would want to copy · done
- [`T-105`](../../backlog/T-105-behaviour-rulebook.md) `docs/behaviour.md`: the rulebook, and `konzept.md` as an artefact — Write `docs/behaviour.md` to the workspace schema — the declarative rulebook of the shipped language, split per layer under `docs/behaviour/` (kernel, prelude, coreutils, notation modules, ProScript) — and freeze `docs/konzept.md` into `artefacts/docs-rewrite/`, with 2–3 earlier milestone versions from the git history filed in their sprints' artefacts (ADR 0184) · done
- [`T-106`](../../backlog/T-106-product-reference.md) Product reference: natives, prelude, coreutils, modules, ProScript — End-user reference under `docs/product/reference/`, one page per layer — 0 kernel natives, 1 prelude, 2 coreutils, 3 notation modules (ebnf, regex, numbers), 4 ProScript — each word with its form, operands, result and a short example, dry and complete (ADR 0184) · done
- [`T-107`](../../backlog/T-107-proscript-tutorial.md) ProScript tutorial: build a simpler ProScript step by step — An interactive tutorial `docs/product/tutorials/proscript.md` that builds a simplified ProScript from the core up — REPL-driven, short steps, in the style of `Projektdokumentation.md` — together with its source `examples/proscript-demo.prs`, smaller than today's ProScript; `docs/proscript.md` and `Projektdokumentation.md` retire into artefacts (ADR 0184, 0185) · done
- [`T-108`](../../backlog/T-108-agents-readme-rewrite.md) Rewrite `AGENTS.md` and `README.md` for 1.0 — Rewrite the two entry files for 1.0 once the new docs stand: `README.md` as the user's front door (what Protos is, install, first run, where the docs are), `AGENTS.md` as a lean contributor guide over the new doc map — no stale counts, ADR trails or pointers into frozen docs · done
