# Spec — Lexical rules

Date: 2026-10-31 · Status: done · Tickets: `T-058`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

Where a token ends and what it is made of are still kernel knowledge (`Lex.literal_end`, the
character-class table) plus a hand-written scanner (`numbers.prs`, about 150 lines). ADR 0129–0130
fix the direction: lexical rules, a regular grammar over characters, replace the fixed chunker. This
spec settles their open points (ADR 0132–0134). `T-057` (`_glued`) was deferred out of this run by
the user. It does not depend on this spec.

## Scope

- **In:**
  - lexical patterns (`_chars`, `_notchars`, strings, `_opt`/`_rep`/`_alt`, `_cap`);
  - `_lexrule` and `_lexsplit`;
  - chunking as a longest match over the live lexical rules;
  - parse-time actions with captures, and `_lexmatch`;
  - `_unrule` and re-chunking for lexical rules;
  - removing `literal_end`, `_lead`/`PLead`, the class table and `_tokengroup`/`_tokensingle` from
    the kernel;
  - ProScript's groups and `tokengroup`/`tokensingle` rules;
  - `brainfck.prs` and the corpus on the new spelling;
  - `numbers.prs` on a lexical rule, in raw elements.
- **Out:**
  - regex notation (`T-059`);
  - strings and comments as lexical rules (`T-062`);
  - `_glued` (`T-057`);
  - backreferences and lookaround;
  - character ranges as a kernel element (a class is a string of its characters);
  - user-defined claiming rules beyond `_lexsplit` itself.

## Approach

**Lexical patterns are values.** `_chars S` and `_notchars S` yield a one-element lexical pattern.
So does `_cap X P`. `_pattern`, `_opt`, `_rep` and `_alt` build a lexical pattern
whenever one of their elements is lexical. Strings then become character sequences, and spliced
syntactic sub-patterns made only of terminals, `_opt`, `_rep` and `_alt` convert as well. Otherwise
they build a syntactic pattern as today, with today's checks. The syntactic checks (FOLLOW, gates,
"a `_rep` needs a terminal or a collect slot") never judge a lexical pattern. A lexical pattern has
its own checks (below).

**Chunking** (`Lex.tokenize`) takes the live lexical rules, youngest first. At each non-whitespace
position `s`:

1. Every rule yields its possible match ends from `s` (`Lex.matches`). Zero-length matches do not
   count.
2. A rule's match is cut at the first position `p` in `[s, e)` where a **younger claiming** rule
   (`_lexsplit`) matches. If `p = s`, the rule is out. Otherwise its longest end `≤ p` counts.
3. The **default chunk** is the oldest candidate: the run of non-whitespace characters from `s` up
   to the first position where any claiming rule matches (empty → no candidate).
4. The longest candidate wins, and the youngest rule breaks a tie, the default being the oldest.

The chunk is classified as today (`digit+` that fits an int → `TNum`, else `TWord`). When the
winning rule has an action, the token carries the rule and its captures. Some candidate always
exists: either the youngest claiming rule matching at `s` or the default chunk. So the tokenizer
still cannot fail.

**Actions run at parse time**, where `_lead`'s did. `Parse.literal_or_key` gets the token instead
of the word. For a word token carrying a rule hit, in nud position and without a nud of its own, it
runs the action through the hook with one binding per capture, memoised per (rule, text). `Nil` or
the raw text back means the token stays an `NKey`.

**The grammar holds lexical rules** in one list (`grammar.lex`, youngest first), stamped by version
like a rule. `groups` and `literal` go. `_unrule` takes a lexical rule back. `drive_stream`
re-chunks the unread rest when `lex` changes (ADR 0118, today keyed on `groups`).

## Behaviour delta

- **§1.3 chunking:** as in the Approach. Whitespace is the default boundary. A rule crosses
  whitespace only through a `_chars` class that names a whitespace character (ADR 0130).
  `_notchars` never matches whitespace. A token's `raw` may hold whitespace, and a newline inside a
  raw advances the line count of the following tokens. Only a newline between tokens is a `TNL`.
  `sep` stays whitespace only.
- **§1.3 classes and groups:** the kernel has no character classes and no group ops. Without
  lexical rules every non-whitespace run is one chunk, as today. ADR 0116's "youngest group wins"
  holds through claiming: a younger `_lexsplit` owns its positions against an older one. So under
  brainfck's `tokensingle "+-<>.,[]"`, `++` is still `+` `+`.
- **§1.3 / ADR 0123:** `literal_end` is gone. The extent of a number is the number rule's match. A
  digit-led chunk no longer reaches past a claimed `.` unless a rule says so. `x3`, `2nd` and `3abc`
  stay one word, because the default run is longer than the number rule's match.
- **§3.4d (`_lead` replaced):** `_lexrule PAT MACRO` / `_lexsplit PAT MACRO`. PAT is a lexical
  pattern (or a single class), and MACRO is a macro or `NIL` (no action). Both yield the rule value,
  and `_unrule` takes it back.
  - A capture is `_cap X P`, X a key as for `_store`, P one lexical element (`_pattern … _end` for several). X binds the text of its span, possibly empty. X is `Nil`
    when the capture lies in an `_opt` or `_alt` branch that was not taken. An absent capture
    never overwrites a present one of the same name.
  - Matching prefers: `_opt` taking, `_rep` greedy, `_alt` the first branch, per end position.
  - The action is pure, runs at parse time and is memoised per (rule, text). `Nil` or the raw text
    back declines. Any other value is a literal (`NLit`).
- **`_lexmatch R TEXT`:** R is a lexical rule value. It matches against the whole TEXT. It yields
  the action's value, or TEXT when there is no full match, when the action declines, or when R has
  no action.
- **Lexical pattern checks (`BuildError`):** an empty `_chars`/`_notchars` string; a `_cap` inside
  `_rep`; a `_rep` whose body can match empty; a pattern that can only match empty; a slot,
  `_quote` or `_unit` mark inside a lexical pattern; `_lexrule`/`_lexsplit` given a syntactic
  pattern.
- **§9 ProScript:**
  - Operators (`+-*/=%&|<>!^~`) are declared as a run with `_lexsplit` and punctuation
    (`"'.()[]{},;:`) as single characters, both `_register`ed as today.
  - ProScript offers `tokengroup S` / `tokensingle S` as surface rules that yield the rule value.
    `brainfck.prs` uses `tokensingle`.
- **§9 `numbers.prs`:** one `_lexrule` with three alternatives, stored for `_lexmatch`:
  - hex `0[xX]`, binary `0[bB]`, then `_`-separated digits, `_` allowed right after the prefix;
  - decimal: `_`-separated digits, an optional `.` fraction and an optional `[eE][+-]?` exponent.

  The action folds the captured parts. Every form today's corpus reads gives the same value, and
  every overflow behaves as today (int overflow declines, float mantissa truncation). `toint` /
  `tofloat` trim, take a sign, and go through `_lexmatch`. `_lead` and `NUMBER_PARSE_M`'s character
  loop are gone.

## Components

- **`lib/types.ml`**
  - `lexel = LChars of { cs : int list; neg : bool } | LSeq of string | LOpt of lexel list | LRep of lexel list | LAlt of lexel list list | LCap of string * lexel list`.
  - `lexrule = { lpat : lexel list; action : value (* Macro or Nil *); claims : bool; lv : gv }`.
  - A new value constructor `Lex of lexel list` (a lexical pattern). It is added to every
    exhaustive value match.
  - `rulev = Syntax of rule | Lexical of lexrule` (`Group` goes).
  - `grammar`: `lex : lexrule list` replaces `groups` and `literal`.
  - `tok` gets `hit : lexhit option` with `lexhit = { lr : lexrule; caps : (string * string option) list }`.
    `tok` moves into the recursive type group as needed, and `tw` sets `hit = None`.
  - `opcode`: `Chars | Notchars | Cap | Lexrule | Lexsplit | Lexmatch` added, and
    `Lead | Tokengroup | Tokensingle` removed.
  - `pelem`: `PLead` removed. `cclass`/`tokgroup` removed.
- **`lib/lex.ml`**
  - `matches : lexel list -> string -> int -> (int * (string * string option) list) list`: every end
    `> start` with its preferred captures, as a position-set simulation.
  - `tokenize ?src ?line ?(rules = []) text`: the chunking above.
  - `literal_end` goes, and `num_of_chunk`/`classify_chunk` stay.
  - `is_end_opener` is unchanged: `_cap X P` is a two-operand core op.
- **`lib/grammar.ml`**
  - `add_lex : grammar -> lexrule -> grammar` stamps `lv` with the version it creates.
    `remove_lex : grammar -> lexrule -> grammar option`.
  - `add_group`/`remove_group`/`class_table`/`char_class`/`find_literal`/`is_literal` go, and so
    does the `literal` branch in `add_at`/`remove_at`.
- **`lib/build.ml`:** the `PLead` cases go. It gets the lexical pattern checks above
  (`check_lex : lexel list -> unit`) and `lexels_of_pelems` (terminal/opt/rep/alt only, else a
  `BuildError`).
- **`lib/eval.ml`**
  - `eval_pattern` builds lexical patterns when an element is lexical.
  - `Chars`/`Notchars`/`Cap` yield `Lex`.
  - `Lexrule`/`Lexsplit` install on `Grammar.current` and yield `RuleV (Lexical _)`.
  - `Lexmatch` works as described above.
  - `_unrule` handles `Lexical`.
  - `tokenize_live` passes `!Grammar.current.lex`.
  - `drive_stream` watches `lex`.
  - The literal hook takes `lexhit` and binds the captures as rule bindings. The memo key is
    `(lv, text)`.
  - `eval_tokgroup` and the `Lead` case go.
- **`lib/parse.ml`:** `literal_or_key` reads the token's `hit`. `erase_typ` and the remaining
  matches lose `PLead`.
- **`lib/oracle.ml`:** names for the new opcodes, and dumps of `Lex` values and lexical rules (they
  appear in `out.dict`).
- **`examples/proscript.prs`, `examples/brainfck.prs`, `examples/numbers.prs`,
  `corpus/token-groups-unrule/in.src`:** moved to the new spelling. Other corpus cases change only
  in their dumped `out.dict`, if at all.

## Strategy

- **Testing:** light-tdd · **e2e:** no (the corpus and `examples/` are the acceptance suite)
- **Test scope:**
  - `Lex.matches`: classes, negation, sequences, opt/rep/alt preferences, captures, whitespace.
  - `Lex.tokenize`: longest match, ties, claiming against older rules and the default run,
    `x3`/`2nd`/`3abc`, newline inside a raw, totality.
  - `Grammar.add_lex`/`remove_lex`.
  - Eval: each new op and its `BuildError`s, the polymorphic `_pattern`/`_opt`/`_rep`/`_alt`,
    `_unrule` plus re-chunking, parse-time action, decline, memo, `_lexmatch`.
  - Test files: extend `test/test_lex.ml`, `test/test_grammar.ml`, `test/test_eval.ml` and
    `test/test_build.ml`. `test/test_groups.ml` is rewritten onto `_lexsplit` (same expectations),
    and the `_lead` tests are rewritten as `_lexrule` tests: the old behaviour is kept, the spelling
    changes.
- **Smoke script:** —
- **Delegation:** delegated
- **e2e test case:** —

## Implement packages

1. **Contract & tests** — the types, signatures and stubs from **Components**, with stubs raising
   `Failure "not implemented"`. The kernel removals are done at the type level so that it compiles.
   The tests from **Test scope** are written, and old-model tests are rewritten, not deleted.
   · ticket: `T-058` · files: `lib/types.ml`, `lib/lex.ml`, `lib/grammar.ml`, `lib/build.ml`,
   `lib/eval.ml`, `lib/parse.ml`, `lib/oracle.ml`, `test/*.ml`
   - [x] `dune build` succeeds; `dune test` is red, and every unit failure traces to a stub (no
     compile, fixture or assertion-shape error).
   - [x] The failing-test list is recorded in the report.
2. **Matcher, chunker, grammar** — `Lex.matches`, `Lex.tokenize` with rules, default run and
   claiming; `Grammar.add_lex`/`remove_lex`; `tokenize_live` and re-chunking wired to `lex`.
   · ticket: `T-058` · files: `lib/lex.ml`, `lib/grammar.ml`, `lib/eval.ml` (`tokenize_live`,
   `drive_stream`, `rechunk_rest`)
   - [x] The `test_lex` and `test_grammar` tests from package 1 pass, with no test edited.
3. **Eval surface** — the lexical pattern build and checks, `_chars`/`_notchars`/`_cap`,
   `_lexrule`/`_lexsplit`, `_unrule`, the parse-time action hook with captures and memo,
   `_lexmatch`, and the oracle dumps. · ticket: `T-058` · files: `lib/eval.ml`, `lib/build.ml`,
   `lib/parse.ml`, `lib/oracle.ml`
   - [x] Every unit test in `dune test` passes. The corpus may still be red: the examples are not
     ported yet, and there is no bless in this package.
4. **Port the programs** — ProScript's groups and its `tokengroup`/`tokensingle` rules,
   `brainfck.prs`, `corpus/token-groups-unrule/in.src`, `numbers.prs` on one `_lexrule`, and
   `toint`/`tofloat` through `_lexmatch`. Then bless, and review `git status corpus/` and the diff.
   · ticket: `T-058` · files: `examples/proscript.prs`, `examples/brainfck.prs`,
   `examples/numbers.prs`, `corpus/`
   - [x] `dune test` is fully green, the corpus included. Every example runs as before.
   - [x] The bless diff holds only `out.dict` dump changes (rule values) and the rewritten
     `token-groups-unrule` case. No `out.stdout` value changes, and `number-literals` is unchanged.
   - [x] `numbers.prs` has no `_lead`, no `NUMBER_PARSE_M` character scan, and no character-class
     test in its action.

## Acceptance criteria

- [x] `literal_end`, `_lead`/`PLead`, the class table and `_tokengroup`/`_tokensingle` are gone
  from `lib/`.
- [x] A younger `_lexsplit` owns its positions: brainfck's `++` is `+` `+` under ProScript's
  operator run, and `_unrule` of it restores `++` and re-chunks the unread rest.
- [x] `abc+d` is `abc` `+` `d`, and `x3`, `2nd` and `3abc` are one word each, under ProScript.
- [x] `numbers.prs` reads every form in `corpus/number-literals` to the same value, `toint` /
  `tofloat` included, through one lexical rule.
- [x] A `_chars` class naming a space lets one token span a space. Without it, no token does.
- [x] Captures bind text or `Nil` per the delta, and an action that declines leaves a word.
- [x] The whole corpus and every example are green.
