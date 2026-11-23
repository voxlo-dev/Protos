# Spec — The prelude: every op a rule over ~18 syntax words

Date: 2026-11-23 · Status: done · Tickets: `T-038`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

Since `T-084` every δ-op is a `prim` with a `__NAME__` native in the dict, and a rule over a
native reduces without a frame. The parser still reads every op as a built-in word (the generic
core-op nud), so the op set and its precedence live in OCaml. This ticket moves them out: the
parser keeps the reader forms and the three words the first rule needs, and
`kernel/prelude.prs`, which the binary loads before every program, gives every op its rule
(ADR 0161, 0170).

## Scope

- **In:** the parser cut down to the syntax inventory below; `kernel/prelude.prs` with one rule
  per native, the precedence constant and the aliases; the binary and the test helpers loading
  it (`--prelude PATH`, `--bare`); `__NIL__` and the other constants as `__` pre-fills; the OCaml
  tests moved; a kernel gate test under `--bare`; the budget measured against August.
- **Out:** the reader forms as prelude rules and the wider body balance (`T-079`, which turns
  them into natives carrying their pattern). coreutils and moving `ebnf.prs`/`regex.prs`/
  `numbers.prs` into `kernel/` (`T-053`). Compiled bodies (`T-077`, scheduled if the budget is
  missed). ProScript `return` (`T-086`), list-element writes (`T-087`).

## Approach

**The syntax inventory.** The parser reads exactly these words:

- **reader forms, `_name` spelling (ADR 0170):** `_macro … _end`, `_pattern`/`_opt`/`_rep`/`_alt
  … _end`, `_word`, the `_bind*` slot literals (with `_bind _get X`), `_bindin`, `_collect`;
- **the first rule's words:** `__rule__`, `__ruleright__`, `__activate__`.

The generic core-op nud and the standalone `_get` arm go. Every other `_name` is a rule the
prelude activates, found through the grammar like any rule. `_rule`/`_ruleright` get dict names
`__RULE__`/`__RULERIGHT__` so the prelude can bind them; `__activate__` parses to the `__ACTIVATE__`
prim. A prim's `word` stays the kernel-layer name (`_add`), so error messages name the prelude
rule, not the native. The parser table is filled only for the syntax words; `prim.word` is no
longer a parser word.

**Pre-fills are `__` names only.** `Defaults.preload` writes the natives and `__NIL__`,
`__EOL__`, `__BOL__`, `__EMPTY_STRING__`, `__EMPTY_LIST__`, `__ERROR__`. The prelude aliases them
(`_store NIL __NIL__`, …). `Oracle.dump_dict` hides every pre-filled `__` key, natives and
constants alike.

**`kernel/prelude.prs`.** Its first unit installs `_store` written in syntax words with the
precedence as a literal; the next stores that literal once as `_OP_PREC`; every later rule reads
`_OP_PREC`. One rule per named native: pattern `_word _name` plus one `_bindraw` slot per
operand, body the native. Raw, not `_bind`/`_bindplace`: the native coerces each value by its own
operand sort, so a `_bind` slot would deref a second time (`_get _TARGET`, path places broke).
A native-bodied rule whose slots are all plain raw values takes a fast path in `eval_node`
(evaluate the operands in order, coerce, `run`) instead of the generic `NRule` path, which
allocates per call and cost ~40 % on bubblesort. Plus `_rule`,
`_ruleright`, `_activate`. `_OP_PREC` is the tightest precedence any rule may use, so an operand
stays one atom (`_add a b * c` takes `b` only; `_store x _add 1 2` nests). The value is the
implementer's to pick against `Grammar` (a literal above every precedence a program uses, or
`Grammar.tightest` if a rule accepts it), stated with its reason in one line.

**Loading.** dune copies `kernel/prelude.prs` next to `bin/main.exe` and next to the test
executables. The binary finds it through `Sys.executable_name`; `--prelude PATH` overrides,
`--bare` skips it. It is driven after `Defaults.preload` and before the program, the REPL and
every corpus case, as its own stream (relative paths resolve against `kernel/`'s copy). An error
in the prelude is fatal with its location. ADR 0058 stands: ProScript is still loaded by the
program.

**Corpus.** No `in.src` changes. The prelude's rules and keys shift version and macro numbers in
every `out.dict` and add `_OP_PREC`. Those shifts are blessed after a diff that normalises
`v<N>`/`#<N>`/`cap=v<N>` and the one new line; every other changed line is reviewed case by case.

## Behaviour delta

Against the sprint's Behaviour context, §1.4:

- **The interpreter's grammar is the syntax inventory above.** Every other kernel op is a rule
  of `kernel/prelude.prs` over its `__NAME__` native, at the tightest precedence. The ops'
  words, arities, operand sorts, results and error messages are unchanged.
- **The interpreter pre-fills `__` names only:** natives and `__NIL__`, `__EOL__`, `__BOL__`,
  `__EMPTY_STRING__`, `__EMPTY_LIST__`, `__ERROR__`. `NIL`, `EOL`, `BOL`, `EMPTY_STRING`,
  `EMPTY_LIST`, `ERROR` and `_OP_PREC` are prelude keys.
- **The binary drives `prelude.prs` before every program** (amends ADR 0100); `--bare` gives the
  syntax inventory alone.
- A program may rebind or `_deactivate` a prelude rule like any rule.

## Components

- `lib/parse.ml`: the generic core-op nud and the `_get` arm go; `__rule__`/`__ruleright__`/
  `__activate__` arms; the registration table holds the syntax words only.
- `lib/native.ml`: `_rule`/`_ruleright` get names; `generic`/`special` split by what the parser
  reads, not by arity; registration follows.
- `lib/defaults.ml`: the `__` constants; prelude loading (find, `--prelude`, `--bare`, drive,
  fatal error) or a small `Prelude` entry in it — no new module unless `architecture.md`'s map is
  updated in the docs step.
- `lib/oracle.ml`: `dump_dict` hides pre-filled `__` keys.
- `kernel/prelude.prs` (new), `kernel/dune` or `bin/dune`/`test/dune` copy rules, the root `dune`
  corpus rule's `deps`.
- `bin/main.ml`: flags, loading before file/REPL/corpus.
- `test/helpers.ml`: loads the prelude for every suite; `test/test_parse.ml` and others that build
  `NCore` by hand or dump op parses.
- Docs step: `docs/konzept.md` §1.4 as the complete list (syntax words, natives with operand
  sorts, constants) and kernel review §8's drift; `docs/architecture.md`, `docs/dev.md` (loading,
  flags), `AGENTS.md`'s project outline.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** the prelude loading (found next to the binary, `--prelude`, `--bare`, fatal
  error) in `test/test_eval.ml` or the suite that owns `Defaults`; precedence (`_add a b * c`,
  nesting) and a rebound/deactivated prelude rule in `test/test_parse.ml`; the dump hiding `__`
  constants in `test/test_oracle.ml`; one **kernel gate test** under `--bare` that writes a rule
  with `__activate__ __rule__` over a native and runs it. Everything else is guarded by the
  existing 532 unit tests and 150 corpus cases.
- **Smoke script:** —
- **Delegation:** delegated

## Implement packages

1. **The prelude beside the old parser** — pre-fill the `__` constants, write
   `kernel/prelude.prs`, add the three syntax words, load the prelude in the binary and the test
   helpers. The generic core-op nud still exists and shadows the prelude's rules, so behaviour is
   unchanged · ticket: `T-038` · files: `lib/defaults.ml`, `lib/native.ml`, `lib/parse.ml`
   (syntax-word arms only), `lib/oracle.ml`, `kernel/prelude.prs`, dune files, `bin/main.ml`,
   `test/helpers.ml`, `test/test_oracle.ml`
   - [x] `kernel/prelude.prs` activates one rule per named native plus `_rule`, `_ruleright`,
         `_activate`, defines `_OP_PREC` once and the six aliases; `--bare` and `--prelude` work.
   - [x] `dune test` green: 532+ unit, 150/150 corpus. The only `out.*` changes are the
         normalised shifts and the `_OP_PREC` line, shown by the normalising diff in the report.
   - [x] bubblesort n=200 (August shape) and the ProScript load measured before and after the
         package in one session, figures in the report.
2. **Every op through the prelude** — remove the generic core-op nud and the `_get` arm; the
   parser reads the syntax inventory only; the native-rule fast path in `eval_node` · ticket:
   `T-038` · files: `lib/parse.ml`, `lib/native.ml` (registration), `lib/eval.ml` (`NRule` arm),
   `test/helpers.ml`, the corpus
   - [x] `grep` shows no op word but the syntax inventory in `lib/parse.ml`; `Parse.core_op`
         and the generic registration are gone.
   - [x] Corpus 150/150. Any case whose output changes beyond normalised shifts is reviewed and
         named in the report with its diff and cause (an extent change is a defect unless the
         report argues it is the intended tightest precedence).
   - [x] bubblesort n=200 and the load measured before and after in one session.
3. **The OCaml tests and the kernel gate** — move the unit tests onto the new parser and add the
   tests of the Test scope · ticket: `T-038` · files: `test/*.ml`
   - [x] `dune test` green, no test deleted without a replacement named in the report.
   - [x] The kernel gate test passes under `--bare`; the precedence, rebind and dump tests exist.

## Acceptance criteria

- [x] `lib/parse.ml` reads the syntax inventory and nothing else; every other kernel op is a
      `kernel/prelude.prs` rule over its native.
- [x] The precedence lives in the prelude as `_OP_PREC`, stated once.
- [x] The interpreter pre-fills `__` names only; the dump hides them.
- [x] The binary loads the prelude from beside itself; `--prelude`, `--bare` work.
- [x] Unit tests and corpus green; every changed corpus case reviewed, blessed per package.
- [x] `docs/konzept.md` §1.4 lists the syntax words and native macros completely.
- [x] **Budget (ADR 0160, 0162):** bubblesort n=200, August shape, against `efc1938`, both
      re-measured in one session. Pre-`T-038` reference (2026-11-23, 7 runs × 2): August
      0.475 s total / 0.031 s load; `f19e321` 0.764 s / 0.222 s. A miss schedules `T-077`.
      **Result (2026-11-23, 7 runs × 2):** August 0.495 s, `cc5b413` (before the packages)
      0.756 s, `34c542a` 0.775 s, load 0.217 s on both. Missed by 1.56x; `T-038` itself costs
      +2.5 %. `T-077` is scheduled.
