# Decisions — sprint coreutils

<!-- Template: ~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md -->

## 0179 — ProScript splits into the efficient implementation and the demo

- **Ticket:** `T-071`, `T-049` — settled in the sprint planning

`proscript.prs` serves two goals that pull apart: it shows the language growing its own surface
layer by layer, and it is what every program loads, so its cost is the interpreter's cost
(431 activations per bubblesort inner iteration). ADR 0162 ordered `T-071` after `T-049` so the
optimised source would be written once, against the complete surface — on the assumption that
both sources carry the same surface.

Decided: the two sources stop sharing a surface. `examples/proscript.prs` becomes the efficient,
complete implementation programs load, hand-written on core ops; today's source moves to
`examples/proscript-demo.prs`, kept simpler as the Protos tutorial with its own smoke test.
`docs/proscript.md` explains the demo only; the language ProScript is specified in
`docs/konzept.md` §9. Since the surface completion lands in the efficient source alone, `T-049`
follows `T-071` instead of preceding it, and both run in one cowork run. Keeping one surface in
two sources was rejected: every form would be written twice, and the demo would grow past what a
tutorial should hold.

Consequences: the corpus and the examples run against the efficient source; a demo-only
regression shows in its smoke test, not in the corpus. Amends 0162 (the order `T-071` after
`T-049`); 0058 holds for both sources, neither is part of the interpreter.

## 0180 — coreutils: rulesets by handle, modules by file name, `_`-forms over values

- **Ticket:** `T-053` — settled in the cowork run

A DSL that drops ProScript started from bare core ops, and `_register`/`PROSCRIPT_RULES` were a
ruleset hand-built inside one language. The layer below every language had to give each one
rules it can load and drop as a unit, a way to load files, and its delimiters, without taking any
word a language may want.

Decided: `kernel/coreutils.prs`, kernel-layer code, is loaded on demand by a language or program
(`_store COREUTILS _eval _read _word …/coreutils.prs _word …`), never by the prelude. Every word is a
`_name` and every operand a value (`_word x` in core), so the plain words stay free: `_set RULE`
activates and files a rule in the current ruleset, `_ruleset NAME` switches (creating it empty),
`_unload HANDLE` takes a ruleset back, `_import PATH` loads a file once with its own ruleset
current. A handle is the ruleset's name; loading coreutils, a language (`proscript.prs`) or a
module yields it. A module is named by its file name without directories — `regex.prs` imported
from `numbers.prs` and from ProScript is one module — and its path resolves only against the
importing file. `_comment`, `_tokengroup`, `_tokensingle` are rules; `_quote O C` is a pattern in
`ebnf.prs`, so a char literal and a string literal build their own `_lexrule`. `numbers.prs`,
`ebnf.prs`, `regex.prs` move to `kernel/` as modules, numbers in kernel code; `toint`/`tofloat`
stay ProScript. Set/Map leave the ticket for `T-055` (hash-based, maybe on `T-061`).

Rejected: loading coreutils from the prelude (every run pays for it); a search path (needs a native
exposing the stream's directory); bare-token operands (they split under a language's groups and
need a second overload per word); keying modules by the written path (one file, two modules).

Consequences: a module is read under the importer's live grammar, so the notations load before
ProScript's groups and ProScript re-activates the number rule after them to stay younger; boot
grows by ~60 ms. `UNLOAD_PROSCRIPT` goes, a program unloads with `_unload PROSCRIPT`.

## 0181 — `_print` streams text as is; formatting, utilities and the REPL in coreutils

- **Ticket:** `T-092` — settled in the cowork run; amends 0156, 0169

ADR 0156 put formatting, the REPL and dumps in Protos code, but they still lived in OCaml
(`trace_line`, the REPL in `bin/main.ml`). coreutils (0180) is their layer. A REPL in Protos needs a
prompt without a line break, and writing these tools by hand-counted `_while` loops kept bloating
coreutils.

Decided: the kernel's `_print` streams its value's text **without** a line break; a line break is
`EOL`, and `out.trace` is the text a run printed. coreutils' `_print V` emits `_string V` plus `EOL`,
so ProScript output is unchanged; kernel-only programs that print several times print one line.
Two natives, named after their words: `__STRING__` (the fallback printer's text, the ticket's
`__STR__`) and `__KEYS__` (the dict's keys, sorted). coreutils' `_string` dispatches on `_typeof`:
a string is itself, a list is built in Protos (`seq(int) = [ 1 2 ]`), the rest is `__STRING__`; per-type
hooks wait for user types (`T-061`). coreutils opens with list and string utilities (`_list`, `_text`,
`_each`, `_cat`, `_slice`, `_init`, `_last`, `_join`, `_not`, `_eq`, `_prefix`, `_contains`) and is
written in them; `_list`/`_text` run to the end of the line, because the macro reader balances `_end`
against a fixed set of openers. `_keys` and a provisional `_dump` (its form is `T-094`'s). The REPL is
`kernel/repl.prs`, started as a program; `--repl` goes. An input whose ParseError waits for a closing
terminal reads the next line and runs again from its start.

Rejected: a no-newline variant of `_print` beside the line-printing one (two print ops for one job);
keeping `--repl` as a flag that loads the file; counting `_end` openers in the REPL (kernel-only, a
copy of `lex.ml`'s list); `__CAT__` as a native for now (a δ-set change to be measured first).

Consequences: a rule body cannot call itself or a younger rule, so `_eq` and the list formatter are
stored macros run by `_exec`. A language that `_eval`s coreutils again resets it, which breaks
`_import` of `proscript.prs` and keeps the REPL from shadowing `_print` (it reads `_CU_LAST`); the
load-once guard is `T-093`'s. Relative paths in the REPL resolve against `kernel/`.

## 0182 — coreutils loads once from the prelude; `_import` reads a module in isolation

- **Ticket:** `T-093` — settled in the cowork run; amends 0180, 0181

A language that `_eval`ed coreutils a second time reset it and installed every rule twice (0181).
A module was read under the importer's live grammar, so ProScript had to import the notations
before its token groups and re-activate the number rule after them, and `;` in a module broke
under a host's trivia.

Decided: the prelude reads coreutils' text into `__COREUTILS__`; `_coreutils` evaluates it on first
use and yields the handle `coreutils.prs` after that, path-free (`_CU_ON` is the mark, coreutils'
own unload clears it). A dump hides every `__` key, like `_keys` (whether it stays is `T-094`'s).
`_import` hides every filed rule but coreutils' own (`_CU_ORDER`, in activation order) while the
module loads, then restores them and re-activates the module's rules after them: a module sees the
prelude, coreutils and its own imports alone, and a module imported later is younger. Importing a
loaded module shows it and, transitively, what it imported (`"_DP <ruleset>"`). The handle is the
module's name; a failed load restores the host and unloads what it filed. A module written in a
language imports that language itself. coreutils names the blanks (`_SPACE`, `_TAB`, `_CR`,
`_BLANKS`); ebnf/regex/numbers use `_EB_`/`_RX_`/`_NUM_` keys, `_if`/`_each` and an unfiled `;` rule.

Rejected: a probe line in coreutils (every loading line grows) or a guard file; isolation of
kernel/ modules only; two import forms (`_import` isolated, `_include` under the host's grammar);
tracking every `_activate` in the prelude (scope-ended activations leave the list stale); `_esc`
escapes (named keys suffice beside `EOL`).

Consequences: rules activated outside any ruleset stay visible to a module; coreutils itself is
read under whatever grammar is live when `_coreutils` first runs. A path under a language's token
groups has to be a key stored before them. ProScript's `import` has a raw body (a `{ }` scope would
withdraw the restored rules). Classes in `regex` keep `!`.

## 0183 — Tests that check themselves, in Protos, replace the snapshot corpus

- **Ticket:** `T-094` — settled while shaping the ticket and its spec

The corpus pins each case as golden files run by OCaml: `out.dict` alone is 28,574 of ~32,800
fixture lines, so a change to any layer's private keys rewrites dozens of cases, every run needs
`--bless`, and the diff is too long for a real failure to stand out (CRLF noise and an agent's
context included). ADR 0156 already moves the runner out of OCaml; porting it would keep the shape.

Decided: acceptance tests are Protos programs under `test/protos/`, one file per layer, on a coreutils
module `kernel/test.prs` (`_test`, `_expect`, `_expect_error`, `_report`) that checks values with
`_eq`; a green test is silent, a red check one line, a red file exits 1. No dictionary dump is an
oracle any more (`_dump` stays a debug tool, `__` keys stay hidden). Errors need no new native: the
kernel already throws them to `ERROR` as `[KIND, MESSAGE, WHERE]` (ADR 0166), so `_catch ERROR` pins
them, a ParseError from a source string included. Printed text is captured by a new native `_output M`
over the print hook, which sees every printer — shadowing coreutils' `_print` in Protos was rejected,
it misses the kernel's printer and an `_unrule` reaches running callers. Isolation is one process per
file, not per test: per-test isolation needed a reset native and a boot per test. Tests use
`examples/` instead of redefining programs.

Consequences: `T-094` pilots the coreutils cases; `T-097` migrates the rest and removes `corpus/`,
`--bless` and the OCaml runner; `T-098` makes the benchmark a group of the framework; `T-099` decides
whether `_print`/`_write`/`_output` become one native, which would also retire `_CU_EMIT`. Amends 0156
(the runner as Protos code).
