# Spec — Numbers as grammar (split)

Date: 2026-10-22 · Status: done · Tickets: `T-039`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

The kernel holds the whole number grammar: `Lex.num_of_chunk` reads decimal, float, exponent and
hex, and `_int`/`_float` reuse it to read text with a sign. A program cannot add a literal form
(`1_000`, `0b1010`) and cannot change one. After this spec the kernel recognises only `digit+` as
a number. Every other digit-led literal is a word, and a **literal rule** that `numbers.prs`
installs turns it into a number when the unit is parsed. `_int`/`_float`/`_char` become type
builders that read no text, `_float M E` builds M·10^E, and text → number is ProScript code too
(ADR 0123–0125, superseding 0117).

## Scope

- **In:**
  - the lexer split (`digit+` → `TNum`, the literal extent stays lexical)
  - the `_lead` pattern element and literal rules: first-char lookup, parse-time fold, memo,
    decline to a word
  - `_float M E` (two operands) and the three type builders reading no text
  - `examples/numbers.prs`, imported by ProScript, covering decimal floats, exponents, hex,
    binary and `_` separators, plus the text → number path behind `toint`/`tofloat`
  - migrating unit tests and core-only corpus cases that write float or hex literals
- **Out:**
  - `_glued` (adjacency element) → `T-057`
  - literals that do not start with a digit (`.5`)
  - hex floats, number → text formatting (`_print` stays native)
  - a general parse-time fold for non-`_lead` rules

## Approach

**Lexer.** A token starting with a digit takes its *literal extent*, which replaces
`number_prefix_end`:
- a run of `CWord` characters
- then a `.` that is followed by a digit, while the chunk so far is decimal (digits and `_`
  only), and the `CWord` run behind it
- then a `+`/`-` directly after a final `e`/`E`, followed by a digit, while the chunk before the
  `e` is a decimal mantissa (digits, `_`, at most one `.`), and the `CWord` run behind it

The chunk is a `TNum (Int _)` when it is `digit+` and fits an int, else a `TWord`. So `3.14`,
`1_000.5`, `1e-5`, `0x_FF` and `2nd` are one word each, while `1..10`, `3-1` and `0x1e-5` split.
Without groups, chunks are whitespace runs as today and the same `digit+` test applies.

**Literal rules.** `_lead <string> <slot>` builds a pattern element `PLead (chars, slot)` that
matches one word whose first character is in `chars` and binds its text as a string.
- A pattern holding a `PLead` holds nothing else. It installs as a nud **literal rule**, kept
  apart from the head maps, and the youngest literal rule holding a character wins, as with
  token groups.
- When the parser meets a word in nud position that has no nud group of its own, it asks the
  literal rule for the word's first character. It hands rule and text to `Parse.literal_hook`,
  which `eval.ml` sets.
- The hook runs the rule's macro with the slot bound and returns its result. Its own text back
  (or `Nil`) means the rule declines, and the word parses as it does today (`NKey`). A
  multi-unit body never yields `Nil` (ADR 0073), so the text is the signal. Any other value
  becomes an
  `NLit`.
- Results are memoised per `(rule.rv, text)`. Together with the per-macro parse cache
  (ADR 0112), a literal in a loop body converts once, and 100 × `prec 61` converts once too.
- The contract is that a literal rule is pure: it computes from its text and has no effects.

**Type builders.** `_int X` (number or char → int, a float truncates) and `_char X` (int or
char → char) keep one operand. `_float M E` takes two:
- It gives the float nearest to M·10^E for a number M and an int E, via OCaml `float_of_string`
  over M's decimal form with `eE` appended. So `_float X 0` is the old cast, and
  `_float 3.5 2` is `350.0`.
- A non-int E or a string or sequence operand is a `RunError`.
- Cast transparency (ADR 0042/0071) stays on M: `_div _float A 0 2` writes into `A`.

This is the one float helper that needs the kernel. Correct rounding beyond the 10^±22 fast path
needs big-int arithmetic, and a 63-bit int cannot hold a double's bit pattern.

**`numbers.prs`.**
- It defines `NUMBER_PARSE_M`, text → number, or the text itself when it is none. It reads characters with
  `_nth`/`_int`, builds decimal with `_mul 10`/`_add` and hex/binary with `_lshift`/`_or`,
  floats via `_float M E`, and allows a leading sign for text.
- One literal rule: `_register _rule 100 _pattern _lead _word 0123456789 _bind TEXT _end`, whose
  body calls the parser and lets a leading sign decline.
- `toint`/`tofloat` route a string operand through `NUMBER_PARSE_M`, with a `RunError` if it
  declines.
- `proscript.prs` imports the file once the layers it uses exist. Nothing in ProScript before
  that point writes a non-`digit+` literal.

## Behaviour delta

- §1.3: the tokenizer recognises only `digit+` as a number. A digit-led chunk keeps its literal
  extent (rules above) and is otherwise a word.
- §3.x (new): `_lead S X` is a pattern element, and a pattern holding it is a literal rule. It is
  tried for a word with no nud rule of its own whose first character is in `S`. It runs **at
  parse time**, once per distinct text, must be pure, and declines by returning its text (or
  `Nil`), which leaves the
  word a word.
- §1.4: `_float` takes two operands, `_float M E` → the float nearest M·10^E, so a plain cast is
  `_float X 0`. `_int`/`_float`/`_char` are type builders over numbers and chars, and a string
  operand to `_int`/`_float` is a `RunError`.
- §9: ProScript imports `numbers.prs`. With it, `3.14`, `1e-5`, `10e6`, `0xFF`, `0b1010` and
  `1_000` read as numbers. A digit-led word that is no valid number stays a word (`2nd`, `1O`).
  Overflowing integers decline. A float mantissa is exact up to `max_int`; further digits are
  truncated, not
  rounded. `toint "-42"` and `tofloat " 1.5 "` work as before.

## Components

- `lib/lex.ml`
  - `num_of_chunk` shrinks to `digit+` → `Int`, with `None` on overflow.
  - `number_prefix_end` becomes the literal extent (`literal_end`).
  - `classify_chunk` stays the whole-chunk entry.
- `lib/types.ml`
  - `pelem` gains `PLead of int list * slot`.
  - `opcode` gains `Lead`; `Cast ToFloat` takes two operands (`Parse.core_ops` arity).
  - `grammar` gains `literal : rule list`, youngest first.
- `lib/grammar.ml`
  - `install`/`remove` handle a literal rule, recognised by its `PLead` pattern.
  - `find_literal g (c : int) : rule option`.
- `lib/build.ml`
  - `install_rule` accepts `[PLead _]` as a nud whose head is the char string, used for dumps
    only.
  - A shape check rejects `PLead` next to other elements, inside `_opt`/`_rep`, or under
    `_unit`.
- `lib/parse.ml`
  - `literal_hook : (rule -> string -> value) ref`, which raises until it is set.
  - In the nud, a `TWord` with no nud group tries `find_literal`.
  - `_lead` is a core op with 2 operands at `tightest`.
- `lib/eval.ml`
  - Sets `Parse.literal_hook`: memo table, activation with the slot bound to the string.
  - `Lead` builds the `Pat`.
  - `_float M E` in the cast arm. The operand-cast transparency is read off M.
  - `num_of_text` and the string arms of `_int`/`_float` are removed.
- `lib/oracle.ml`, `test/helpers.ml`: opcode strings and the `PLead` dump.
- `examples/numbers.prs` (new), `examples/proscript.prs`: import, `toint`/`tofloat`.
- `docs/architecture.md`: tokenizer, grammar and parser sections and the module map. Done at the
  workflow's docs step.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:**
  - lexer literal extent and the `digit+` split → `test/test_lex.ml`
  - `_lead` install, shape errors, lookup and youngest-wins → `test/test_grammar.ml`
  - fold, decline and memo → `test/test_parse.ml` / `test/test_eval.ml`
  - `_float M E` and the text-free builders → `test/test_eval.ml`
  - `numbers.prs` forms and `toint`/`tofloat` text → new corpus case `corpus/number-literals`,
    plus the existing `convert-surface`
- **Smoke script:** —
- **Delegation:** inline
- **e2e test case:** —

## Implement packages

1. **Kernel split** — lexer extent and `digit+`, `_float M E`, builders without text, migration
   of the unit tests, core-only corpus cases and ProScript's `tofloat` (`_float VALUE 0`) that
   write float/hex literals, cast text or call `_float` · ticket:
   `T-039` · files: `lib/lex.ml`, `lib/types.ml`, `lib/eval.ml`, `lib/parse.ml`, `lib/oracle.ml`,
   `test/helpers.ml`, `test/test_lex.ml`, `test/test_eval.ml`,
   `corpus/sequence-core-by-hand/in.src`
   - [x] `Lex.tokenize` with ProScript's groups chunks `3.14 1e-5 0x_FF 1_000.5 2nd` as five
     words and `1..10 3-1 0x1e-5` as before (`1` `.` `.` `10` …). `42` and `007` are `TNum`.
   - [x] `_float 314 _sub 0 2` is `flt:3.14`, `_float 7 0` is `flt:7`, `_float 1 400` is `inf`, and
     a float E is a `RunError`. `_store A 7` then `_store A _div _float A 0 2` gives `flt:3.5`.
   - [x] `_int`/`_float` on a string is a `RunError`. `Lex.num_of_chunk` is no longer called
     from `eval.ml`.
   - [x] Unit tests and core-only corpus cases build their floats via `_float M E` and stay green.
     ProScript cases may be red until package 3.
2. **Literal rules** — `PLead`, `_lead`, literal-rule install and lookup, the parse hook with
   memo and decline · ticket: `T-039` · files: `lib/types.ml`, `lib/grammar.ml`,
   `lib/build.ml`, `lib/parse.ml`, `lib/eval.ml`, `lib/oracle.ml`, `test/test_grammar.ml`,
   `test/test_parse.ml`, `test/test_eval.ml`
   - [x] A core-only literal rule over `#` turns `#ab` into its macro's result. A word with its
     own nud rule is not tried.
   - [x] A rule returning `Nil`, or its own text from a multi-unit body, leaves the word an `NKey`.
   - [x] A handler that `_print`s runs once for a literal inside a loop body that runs 3 times,
     and once for two equal literals.
   - [x] `_unrule` on a literal rule gives the character back to the older literal rule, or to
     plain words.
   - [x] `PLead` beside another element, inside `_opt`/`_rep`, or under `_unit` is a
     `BuildError`.
3. **numbers.prs** — the parser macro, the literal rule, `toint`/`tofloat` over text, the
   ProScript import and the corpus case · ticket: `T-039` · files: `examples/numbers.prs`,
   `examples/proscript.prs`, `corpus/number-literals/`, every corpus `out.dict` (bless)
   - [x] `corpus/number-literals` prints the right value and type for `3.14`, `0.5`, `1e-5`,
     `10e6`, `2.5E+3`, `0xFF`, `0X_ff_ff`, `0b1010`, `1_000` and `007`. `2nd` reads as a key, and
     `4611686018427387904` (max_int + 1) declines.
   - [x] `toint "-42"` is `-42`, `tofloat " 1.5 "` is `1.5`, `toint "x"` is a `RunError`;
     `convert-surface` stays green unchanged.
   - [x] Full corpus and unit suite green. After the bless, no `out.trace` changed except the
     new case's, and `git status corpus/` shows no class change.

## Acceptance criteria

- [x] The kernel holds no number grammar beyond `digit+` and the literal extent: no hex, `.` or
  exponent reading in `lex.ml` or `eval.ml`.
- [x] Every literal form that read as a number before reads as the same number with ProScript
  loaded. `1_000` and `0b1010` are new.
- [x] A literal converts once per distinct text per literal rule, whatever the loop count.
- [x] Without `numbers.prs` (core-only, or after `UNLOAD_PROSCRIPT`), `3.14` is a word.
- [x] `dune test`: unit suite and corpus green.
