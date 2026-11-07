# Spec — `_bindin` and `_parse`, a slot and a string under another grammar

Date: 2026-11-04 · Status: done · Tickets: `T-045`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

`ebnf … end` and `regex … end` scope their notation with `_quote` + `_exec` + `_unrule`. That
cannot nest, lets host leds fold into the scope, re-lexes a synthesised string and reports errors
against it. ADR 0141/0142 settled the direction: a grammar is a value, a slot `_bindin G X` parses
its contents under exactly that grammar, and `_parse L S` does the same for a runtime string,
replacing `_lexmatch`. ADR 0146 settles the details this spec fixes.

## Scope

- **In:** grammar values (a rule value or a list of them), the slot `_bindin G X` as a member of
  the `_bindbody` family, `_collect` on that family, `_parse` (and `_lexmatch` gone),
  `ebnf.prs`/`regex.prs` onto `_collect _bindin`, `toint`/`tofloat` and `TOKEN_SPLIT` onto
  `_parse`, corpus cases.
- **Out:** a snapshot of the live grammar as a value (no program needs it yet). A grammar value
  type of its own, or comparing/printing a grammar beyond the dump. Removing `_quote` and the
  `quote` element of EBNF, and the `cmt` comment rules on top of `ebnf.prs`/`regex.prs` (`T-062`).
  A unit-level rule role (`T-043`, decided after this run). Nesting `regex` in `regex` (its lexer
  splits `regex`/`end` into chars, so its inner rule can never match).

## Approach

**One body family.** `_bindbody X` already ends by token balance and wraps its slice as an inline
macro parsed under the grammar it was read under. `_bindin G X` is the same slot with two
differences: its grammar is G plus the rule that holds the slot, and its slice is first
re-chunked under G's lexical rules. The two differ only in the grammar, so they are one mode
`Body of grammar option` (`None` = the host grammar, as `_bindbody` today).

**Two bindings.** Plain, the slot binds a **macro** (lazy: its units parse when it runs, under
its `cap`). With `_collect`, the slot's contents parse eagerly, during the outer parse, as a
sequence of maximal expressions, and the slot binds the **list of their values**, each evaluated
as a `_bindraw` slot would be (a bare word stays its place). ebnf and regex use the list.

**G is rules.** A grammar value is a rule value or a list of rule values (syntax and lexical
alike). `_bindin` and `_parse` build the grammar map from it (`Grammar.of_rules`). Rule values come
from the existing idiom: install and `_unrule` in the same block, then keep the value.

**`_parse` is `_collect _bindin` on a string.** Under a lexical rule it keeps `_lexmatch`'s
answer. Under a syntax rule or a list, S is chunked under G's lexical rules and parsed and
evaluated as a `_collect _bindin` slot's contents would be. A ParseError declines with S.

## Behaviour delta

- **Grammar value.** A grammar is given as a rule value (`_rule`/`_ruleright`/`_lexrule`/
  `_lexsplit` yield one) or a flat list of them. Rules keep
  their identity (`rv`/`lv`). Any other element is a RunError. Within the list, the youngest rule
  (the highest `rv`/`lv`) shadows the way a live install would, so group activity (ADR 0093) is
  computed exactly as if those rules alone were installed.
- **`_bindin G X`.** G is an operand (evaluated when the pattern is built), X a name as in
  `_bind X`. It yields a slot of mode `Body (Some g)`, `typ = TMacro`, placed under the same rules
  as `_bindbody`: a terminal must precede and follow it, not inside `_opt`/`_rep`/`_alt`, and not
  as a led's leading slot.
- **Extent** (both members): token balance over the **host** tokens. The terminal before the slot
  raises the depth, the terminal behind it lowers it, and that terminal at depth 0 ends the slot.
  The extent never depends on parsing the contents. `ebnf … ebnf … end … end` ends at the second
  `end`. The host may chunk an `end` inside a string literal as a word, so that `end` closes the
  slot: the limit `_quote` has today stays until `T-062`.
- **Re-chunk** (`_bindin` only): the slice's text Σ (`sep ^ raw`) is tokenized again under G's
  lexical rules only (no host lexical rule applies; with none in G, the default whitespace
  chunker). Tokens keep their real line and source, so errors point into the file.
- **Grammar inside** (`_bindin` only): G plus the rule (or, in a rule group's shared prefix, the
  candidate rules) whose pattern holds the slot, the counterpart of §3.2 / ADR 0113. So a
  sub-language nests inside itself without G holding the rule that holds G. No host rule applies:
  a host led cannot fold inside.
- **Plain binding**: a macro value over the (re-chunked) tokens with `cap` = the grammar inside,
  parsed when it runs. `_bindbody` is unchanged.
- **`_collect` binding** (both members, previously a BuildError for `_bindbody`): the contents
  parse at outer-parse time as expressions in sequence. Each is a maximal parse at the loosest
  precedence, the next begins where the previous ended, newlines between them are skipped, and
  `_unit` marks play no role. At bind, each is evaluated in order without the deref (as
  `_bindraw`), and X binds the list, empty for empty contents. Lexical-rule actions run during
  that parse, as anywhere.
- **Rule groups**: two rules sharing a `_bindin` slot conflict unless they share the same G (the
  same list, physically) and the slot's FOLLOW. Otherwise it is the body-slot rule.
- **`_parse L S`** (replaces `_lexmatch`, same arity):
  - L a lexical rule: unchanged `_lexmatch` semantics. All of S one match of L yields its action's
    value, or S when L has no action, the action declines, or no match covers S.
  - L a syntax rule or a list: S is chunked under the lexical rules of the grammar, parsed under
    exactly that grammar (no own-rule addition, since no rule holds a string), and evaluated as a
    `_collect _bindin` slot's contents would be. It yields the list. A ParseError yields S as a
    string. A RunError during evaluation propagates.
  - Anything else as L is a RunError. `_lexmatch` is gone from the kernel.
- **`_exec` on a string (ADR 0053)** is unchanged. It drives a live nested top level under the
  current grammar, one unit at a time. `_parse` and `_collect _bindin` parse everything under a
  fixed grammar first, so a grammar change made by one of the values reaches none of the others.
- **Examples**: `ebnf … end` is `ebnf _collect _bindin EB_G EB_SRC end`, `regex … end` is
  `regex _collect _bindin RX_G RX_SRC end`. EBNF's terminal strings, brackets and `|` are lexical
  rules of `EB_G` (no new `_quote`), so `"x"` and `" x "` both work, with or without ProScript.
  `toint`/`tofloat` and `TOKEN_SPLIT` call `_parse`.

## Components

- `lib/types.ml`: `bindmode` `Body` becomes `Body of grammar option`. The opcode `Lexmatch`
  becomes `Parse` and gains `Bindin`. Exhaustive matches follow the compiler.
- `lib/grammar.ml`: `of_rules : rulev list -> grammar`, the grammar those rules alone form (a
  fresh `v`, active groups computed, `lex` youngest first). `with_rules : grammar -> rule list ->
  grammar` adds the own rule(s), keeping their `rv`. `conflicts` treats `Body (Some _)` per the
  rule-group line above.
- `lib/build.ml`: `check_body_slots` covers both members and admits `_collect`. A helper turns a
  grammar value (`RuleV` / `VSeq` of `RuleV`) into its `rulev list` or raises RunError, used by
  `eval.ml`.
- `lib/parse.ml`: `_bindin` is a nud reading G at `Grammar.tightest` and a slot name, producing
  `NCore (Bindin, …)`. `_collect _bindin` nests as `_collect` does around `_bind*`. The `Body`
  branch of the walk: the extent via `read_body`, then for `Some g` the re-chunk (`Lex.tokenize
  ~rules:g.lex`, the first token's line/src) and the grammar inside. Plain: `NBuild` over the
  slice under that grammar. `_collect`: a sequence parse (`parse_seq g toks : node list`, also
  used by `_parse`) yielding a `BCollect`. `_parse`'s chunk+parse entry point lives here too, so
  `eval.ml` does not reach into tokenizer details.
- `lib/eval.ml`: `Bindin` evaluates G and yields `NT` of mode `Body (Some (Grammar.of_rules …))`.
  `Parse` replaces `Lexmatch`'s arm. The `_collect` body binding evaluates each node without the
  deref.
- `lib/oracle.ml`: a `_bindin` slot dumps as `_bindin <n> X` (`n` = the grammar's rule count),
  `_collect` prefixed as usual. `_parse` names the opcode.
- `examples/ebnf.prs`, `examples/regex.prs`: build `EB_G`/`RX_G` once at load (install +
  `_unrule` inside one block), one `_collect _bindin` rule each, the scope macro folding the list.
  The per-call install/`_exec`/`_unrule` machinery goes.
- `examples/numbers.prs`, `examples/proscript.prs`: `_lexmatch` → `_parse`.

## Strategy

Decided by `spec-design`; the pipeline follows it without re-deciding.

- **Testing:** light-tdd · **e2e:** no
- **Test scope:** `grammar.ml` (`of_rules`, `with_rules`, the `_bindin` group conflict), `build.ml`
  (placement of both body members, `_collect` admitted), `parse.ml` (extent by balance, re-chunk,
  no host rule inside, own rule inside, nesting, `_collect` sequence parse), `eval.ml` (`Bindin`
  op, `_parse` under each L kind and its declines, raw evaluation of `_collect` elements),
  `oracle.ml` (dump). Extend `test/test_grammar.ml`, `test/test_build.ml`, `test/test_parse.ml`,
  `test/test_eval.ml`, `test/test_oracle.ml`. Corpus: new cases `bindin-slot` (plain and
  `_collect`, both members, re-chunk, own-rule nesting), `bindin-host-led` (a host led that folds
  inside today's layered scope does not under `_bindin`), `parse-op` (every L kind, declines), and
  `ebnf-nested`. `regex-notation` moves to `_parse`.
- **Smoke script:** —
- **Delegation:** delegated
- **e2e test case:** —

## Implement packages

1. **Contract & tests** — types, stubs and tests, no logic · ticket: `T-045` · files:
   `lib/types.ml`, `lib/grammar.ml`, `lib/build.ml`, `lib/parse.ml`, `lib/eval.ml`,
   `lib/oracle.ml`, the five test files, new corpus `in.src` + `notes`
   - [x] `Body of grammar option`, `Bindin`, `Parse` exist. `_lexmatch` is renamed to `_parse`
     with its old semantics only, so lexical-rule callers stay green. Every new function the
     Components name exists as a stub that raises `Failure "not implemented"`. The tree builds.
   - [x] Unit tests for every Test-scope item. New corpus cases carry `in.src` and a `notes` file
     stating the expected output. Outputs are blessed in the package that makes them pass,
     against those notes.
   - [x] `dune test` is red, and every failure comes from a stub. The failing-test list is in the
     report.
2. **Grammar values and `_bindin`** — `of_rules`/`with_rules`, the conflict, placement, the parse
   (extent, re-chunk, grammar inside, plain and `_collect`), `Bindin`'s eval, the dump · ticket:
   `T-045` · files: `lib/grammar.ml`, `lib/build.ml`, `lib/parse.ml`, `lib/eval.ml`, `lib/oracle.ml`
   - [x] The package-1 tests for grammar/build/parse/oracle and `Bindin` are green. Corpus
     `bindin-slot` and `bindin-host-led` are blessed and match their notes.
   - [x] Every pre-existing corpus case and unit test is still green (`_bindbody` unchanged).
3. **`_parse` under a grammar** — the syntax-rule/list branch, declines, `TOKEN_SPLIT`,
   `numbers.prs`, `regex-notation` · ticket: `T-045` · files: `lib/parse.ml`, `lib/eval.ml`,
   `examples/numbers.prs`, `examples/proscript.prs`, `corpus/regex-notation/`
   - [x] The package-1 `_parse` tests are green. `parse-op` is blessed against its notes. No
     `_lexmatch` is left in `lib/`, `examples/`, `corpus/`, `test/`.
4. **`ebnf … end` on `_bindin`** — `EB_G` with its own lexical rules, one `_collect _bindin` rule,
   the fold over the list · ticket: `T-045` · files: `examples/ebnf.prs`, `corpus/ebnf/`,
   `corpus/ebnf-nested/`
   - [x] `corpus/ebnf` and every ProScript-loading case are green with unchanged expected output,
     or a changed output is the spaced-terminal difference, called out in the report.
   - [x] `ebnf-nested` is blessed: an `ebnf` inside an `ebnf` splices its pattern.
   - [x] `ebnf.prs` no longer calls `_exec` on source text, `_unrule`s per call, or uses `_quote`
     for terminals (the `quote` element and `cmt` stay for `T-062`).
5. **`regex … end` on `_bindin`** — `RX_G` built once, one `_collect _bindin` rule, `RX_M` folding
   the list · ticket: `T-045` · files: `examples/regex.prs`, `corpus/regex-*`
   - [x] `regex-notation`, `regex-proscript` and every ProScript-loading case are green with
     unchanged expected output.
   - [x] `regex.prs` no longer builds a source string, calls `_exec` on it, or installs/withdraws
     rules per call.

## Deviations in the run

- A `_collect` list keeps a bare word as its place, and every list op derefs it. So `ebnf.prs`
  turns bare words and the sorted-slot forms (`place K`, …) into lexical rules that yield the slot
  itself, and `|` into a marker value. Its list holds no places.
- A slot-led `_rep` stops at a line end inside `( … )` (`T-064`). So `regex.prs` makes `(`/`)`
  markers and folds the flat list with a frame stack. An unbalanced group is a RunError.
- A comment inside an `ebnf … end` slot is not skipped, since only `EB_G`'s lexical rules apply.

## Acceptance criteria

- [x] `_bindin G X` parses its slot under G plus its own rule only. A host led does not fold
  inside (`bindin-host-led`), and positions in a ParseError are real source lines.
- [x] The extent is token balance. Nesting works (`ebnf-nested`, own-rule nesting in
  `bindin-slot`).
- [x] G's lexical rules re-chunk the slot, and host lexical rules do not apply inside.
- [x] Plain binds a macro. `_collect` binds the list of raw-evaluated expression values, for
  `_bindin` and `_bindbody` alike.
- [x] `_parse` keeps the lexical-rule semantics and yields the list under a syntax rule or a list.
  A ParseError declines with S. `_lexmatch` is gone.
- [x] `ebnf … end` and `regex … end` run on `_collect _bindin`, and `toint`/`tofloat` run on
  `_parse`.
- [x] `dune test` is green: every unit test, the whole corpus, every example.
