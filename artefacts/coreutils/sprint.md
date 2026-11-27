# Sprint — coreutils

Date: 2026-11-25 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**Give every language a layer to stand on, and give ProScript the speed to be used.** Today a
DSL that unloads ProScript starts from bare core ops — no comments, no imports, no way to load or
drop its rules as a unit — and `_register`/`PROSCRIPT_RULES` are a hand-rolled ruleset in a
language file. coreutils (`T-053`) is the kernel's second sublayer (ADR 0161): rulesets, modules,
delimiter pairs, and the notations as modules (`T-093` brings them to its conventions); its
tools (`T-092`) take formatting, the REPL and dumps out of the binary (ADR 0156). On that layer
ProScript splits in two (ADR 0179): an efficient `proscript.prs` on core ops (`T-071`) that also
gets the missing surface (`T-049`), and `proscript-demo.prs`, today's source, kept as the
tutorial.

**Acceptance signal:**
- `T-053`, `T-092`, `T-093`, `T-094`, `T-097`, `T-071`, `T-049` shipped; unit tests and
  corpus green after each run, every corpus change reviewed case by case, blessed per run.
- A DSL after `_unload PROSCRIPT` still has `_comment`, `_import` and number literals.
- Bubblesort n=200 measured on the old and the new `proscript.prs` in one session — the figure
  `compiled-bodies` (`T-077`) is shaped against.

## Non-goals

- **Compiled bodies** (`T-077`): the next sprint, shaped on the new measurement.
- **Lambdas, user types, libraries** (`T-050`, `T-061`, `T-055`): later sprints; Set/Map stay
  out of the sprint too (`T-055`).
- **New demo surface:** `proscript-demo.prs` keeps today's forms; `T-049` lands in `proscript.prs`
  only.
- **Whether `_glued` returns** (`T-085`).
- **Diagnostics** (`T-042`): widened to warning channels and exception handling, back to Draft for
  a sprint of its own.

## Behaviour context

`docs/konzept.md` is the rulebook here.

- **§1.4 / ADR 0161 layers.** Today: prelude → (nothing) → ProScript, which loads `ebnf.prs`,
  `regex.prs`, `numbers.prs` with `_eval _read`. Shall change: prelude → coreutils → notation
  modules → languages; imports only downward, coreutils survives any language's unload.
- **§9 rulesets.** Today: `rule … run …` appends to `PROSCRIPT_RULES` via `_register`,
  `UNLOAD_PROSCRIPT` deactivates that list; `comment`/`quote`/`tokengroup` stay outside it.
  Shall change: named rulesets from coreutils; ProScript's rules are one of them.
- **§9 `import` / numbers.** Today: `import` is ProScript surface, `numbers.prs` needs ProScript,
  without it `3.14` is a word. Shall change: `import` and number literals come from coreutils and
  the notation layer.
- **§9 ProScript.** Today: one source, `docs/proscript.md` its guided reading. Shall change:
  `proscript.prs` the efficient implementation, specified in §9 incl. `for … of`, `for i in n`,
  `switch`; `proscript-demo.prs` the tutorial `docs/proscript.md` explains.
- **Shipped by `T-053` (ADR 0180), no spec:** coreutils is loaded on demand, not by the prelude;
  its forms are `_set`/`_ruleset`/`_unload HANDLE`/`_import PATH`/`_comment`/`_tokengroup`/
  `_tokensingle`, all over values; loading coreutils, ProScript or a module yields its handle, and a
  program drops ProScript with `_unload PROSCRIPT`; ProScript keeps only its `import "…"` surface
  (no `comment`/`quote`/`tokengroup`/`tokensingle`); `_quote` is an `ebnf.prs` pattern; Set/Map
  moved to `T-055`.
- **Shipped by `T-092` (ADR 0181), no spec:** the kernel's `_print` streams text without a line
  break and `out.trace` is the printed text; coreutils' `_print` adds `EOL` and formats through
  `_string` (dispatch on `_typeof`, lists in Protos); coreutils carries list/string utilities
  (`_list`, `_text`, `_each`, `_cat`, `_slice`, `_init`, `_last`, `_join`, `_not`, `_eq`, `_prefix`,
  `_contains`), `_keys` and a provisional `_dump`; the REPL is `kernel/repl.prs`, `--repl` is gone.
- **Shipped by `T-093` (ADR 0182), no spec:** coreutils loads with the prelude's `_coreutils`, once; `_import`
  reads a module under the prelude, coreutils and its own imports alone, so a module written in a language
  imports it itself and ProScript imports the notations after its token groups; coreutils names the blanks
  (`_SPACE`, `_TAB`, `_CR`, `_BLANKS`); a `regex` class keeps `!`.

## Decisions

- [0183](sprint-decisions.md#0183--tests-that-check-themselves-in-protos-replace-the-snapshot-corpus) — self-checking Protos tests under `test/protos/` replace the snapshot corpus; `_output` native; errors through `_catch ERROR`
- [0182](sprint-decisions.md#0182--coreutils-loads-once-from-the-prelude-_import-reads-a-module-in-isolation) — `_coreutils` loads coreutils once from the prelude; `_import` reads a module in isolation; named blanks
- [0180](sprint-decisions.md#0180--coreutils-rulesets-by-handle-modules-by-file-name-_-forms-over-values) — coreutils: rulesets by handle, modules by file name, `_`-forms over values; Set/Map to `T-055`
- [0179](sprint-decisions.md#0179--proscript-splits-into-the-efficient-implementation-and-the-demo) — ProScript splits: `proscript.prs` efficient and complete, `proscript-demo.prs` the simpler tutorial `docs/proscript.md` explains; `T-049` lands after `T-071`, in the efficient source only

## Pipeline

| # | Tickets | Workflow | Strategy | Mode | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | `T-053` | cowork-workflow | — | — | done |
| 2 | `T-092` | cowork-workflow | — | — | done |
| 3 | `T-093` | cowork-workflow | — | — | done |
| 4 | `T-094` | dynamic-workflow | core | inline | to test |
| 5 | `T-097` | custom subagent | core | delegated | to test |
| 6 | `T-071`, `T-049` | cowork-workflow | — | — | — |

---

## Board

### Tickets

- [`T-053`](../../backlog/T-053-base-layer.md) coreutils: the language-neutral layer below every language — The second sublayer of the Protos kernel (ADR 0161): a ruleset manager, `_import` with a module manager, `_comment` and token groups, loaded on demand below every language and surviving its unload; `numbers.prs`, `ebnf.prs` and `regex.prs` become the notation layer, loaded as modules · done
- [`T-092`](../../backlog/T-092-coreutils-tools.md) coreutils tools: formatting, REPL, dumps — The tools ADR 0156 moved out of OCaml get their home in coreutils: value formatting (what `_print` streams, dispatching on `_typeof`), the REPL and dict dumps, over two new natives `__KEYS__` and `__STR__`; the corpus runner is `T-094` · done
- [`T-093`](../../backlog/T-093-notation-modules-refactor.md) Notation modules on coreutils conventions — `ebnf.prs`, `regex.prs` and `numbers.prs` became coreutils modules in `T-053` but kept their own shape; bring them to the coreutils conventions, loosen what ties their load order to the importing language, and make coreutils load once · done
- [`T-094`](../../backlog/T-094-corpus-redesign.md) A Protos test framework replaces the snapshot corpus — The acceptance corpus is a golden-file oracle run by OCaml whose `out.dict` dumps flood every diff; replace it with a small test framework written in Protos, where tests check themselves (native `_try` for errors, one process per file), and pilot it on one layer · spec: [spec_test-framework.md](spec_test-framework.md) · to test
- [`T-097`](../../backlog/T-097-corpus-migration.md) Migrate the corpus into the Protos test framework, retire the old runner — Rewrite the remaining cases as tests, grow `examples/` with the corpus programs worth showing, remove `corpus/`, `--bless` and the OCaml corpus runner · spec: [spec_corpus-migration.md](spec_corpus-migration.md) · to test
- [`T-071`](../../backlog/T-071-proscript-hot-paths.md) An optimised ProScript written in core Protos — Split ProScript in two (ADR 0179): `proscript.prs` becomes the efficient implementation programs load, hand-written on core ops with `_if` and `_sign`; today's source moves to `proscript-demo.prs`, kept simpler as the Protos tutorial that `docs/proscript.md` explains · open
- [`T-049`](../../backlog/T-049-proscript-surface-completion.md) ProScript covers every core instruction — A ProScript program still has to drop to raw `_`-instructions for some loop shapes; the efficient `proscript.prs` gets the missing forms — flexible `for` (`of`, bare count) and `switch` — while the demo stays as it is (ADR 0179) · open
