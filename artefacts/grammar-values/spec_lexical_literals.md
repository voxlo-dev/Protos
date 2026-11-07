# Spec — Strings and comments as lexical rules, `_quote` out of the kernel

Date: 2026-11-06 · Status: done · Tickets: `T-062`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

ProScript's strings, chars and comments are `_quote` rules at parse level. Their text is chunked
before the parser sees a delimiter, so `//note` is no comment and `/* */` ends at the first `*/`
*token*. ADR 0143/0144 settled the direction: lexical rules get a trivia mode, comments become
trivia rules, strings and chars lexical rules with actions, and `_quote` leaves the kernel.
ADR 0148/0149 settle the details this spec fixes.

The obstacle: lexical rules take the **longest** match, and a negated class never holds
whitespace (ADR 0130). A naive `/* any* */` would swallow `/* a */ x /* b */` whole. A lazy
quantifier does not help under longest match (laziness picks a path, not the end). The kernel gets
one element that stops at the **first** occurrence of a pattern, `_till P`, and two line anchors.

## Scope

- **In:** the lexical element `_till P`, `BOL` and `EOL` as anchors; the trivia rule
  `_lexskip PAT`; ProScript's comments, strings and chars on them; ProScript's `comment O C` and
  `quote O C`; `ebnf.prs`/`regex.prs` `;` comments as trivia; `regex.prs` notation `(?~P)`, `^`,
  `$`; `brainfck.prs`; `_quote` and EBNF's `quote` element removed; corpus.
- **Out:** escapes inside strings (konzept §3.4a, a grammar question). Nested block comments.
  A sub-language slot's outer tokenization ignoring host trivia (see Limits). `T-043`.

## Approach

**Lexical layer.** `_till P` is the tempered token `(?:(?!P).)*`. From each position it advances
over any character, whitespace and newline included, to the first position where P matches, and
does not consume P. It is deterministic and needs no backtracking, so it fits the position-set
matcher (ADR 0133). `EOL` (the `"\n"` string) in a lexical pattern becomes a zero-width
line-end anchor: it holds before a `\n` or at the end of the text. `BOL` is its twin, a dict default
like `EOL`, as if a virtual BOL character stood after every `\n` (and at a text start). A newline cannot be consumed as a token anyway, so "line end" is the only useful
reading of `EOL` there.

**Trivia.** `_lexskip PAT` installs a lexical rule whose match is discarded like whitespace. At
every token start the trivia rules are tried **first**: the longest trivia match wins, the youngest
breaks a tie, and no claim cuts it. Only when none matches do the token rules compete as today. A
position where a trivia rule matches also ends a default run, as a claimed position does. Trivia
never cuts a *rule's* match, so `"a // b"` stays one string. The trivia text goes into the next
token's `sep`.

**ProScript.** Comments, strings and chars are lexical rules registered at the top of
`proscript.prs`. They are trivia-first or claim-free, so later token groups cannot break them.
`comment O C` and `quote O C` are the two-place surface: a delimiter pair in place of the old
`_quote` triple.

## Behaviour delta

- **`_till P`** (lexical only). Shortest run of arbitrary characters (whitespace and `\n`
  included) from the current position to the first position where P matches. P is not consumed.
  No such position → the path dies. A `_cap` inside P is a BuildError. `_till` is nullable (P may
  match at once). In a `_rule` pattern it is a BuildError ("lexical only").
- **`BOL`** (lexical only). A dict default like `EOL`, holding a one-character string of a
  reserved code point no source text contains (U+0002). That exact string in a lexical pattern is
  a zero-width line-start anchor: position 0 of a text whose start the tokenizer is told is a line
  start, or right after a `\n`. Nothing is inserted into the text, so `raw`, `sep`, `_cap` and
  positions never see it. In a `_rule` pattern it is a BuildError.
- **`EOL` in a lexical pattern.** The exact one-character string `"\n"` translates to a zero-width
  line-end anchor: it holds before `\n` or at the end of the text. A longer string containing
  `\n` stays a character sequence. Parse-level `EOL` is unchanged.
- **`_lexskip PAT`** yields a lexical rule value (`_unrule`-able, valid in a grammar value for
  `_bindin`/`_parse`). It takes no action and no `_unit` pattern. Its match:
  - is tried before every token rule at a token start (longest trivia match, youngest on a tie),
    and is never cut by a claim;
  - makes its start positions end a default run, like a claimed position, but cuts no rule match;
  - is appended to the separator buffer, so it lands in the next token's `sep`. It therefore
    separates for `_glued` (`a/**/b` is not glued), and `_cap`, `rechunk` and `rechunk_rest`
    reproduce it;
  - emits no `TNL`. A `\n` inside a trivia match does not end the unit (`x = 1 /* … \n … */ + 2`
    is one unit), but the line counter advances over it. A trivia rule that ends at `EOL` leaves the
    `\n` to the tokenizer, which emits `TNL` as before;
  - unterminated (P never matches) does not match at all. The characters chunk as they would
    without the rule, and the parser reports the error. The tokenizer stays total.
- **`sep`** is whitespace and trivia text. `Parse.quote_literal`'s invariant goes with `_quote`.
- **String and char literals** (ProScript) are the exact text between the delimiters: no
  trimming, any characters, newlines included, no escapes. `""` is the empty string. `"a // b"` is
  one string. An unterminated `"` is a ParseError at the `"`.
- **Comments** (ProScript): `// … EOL` and `/* … */` are trivia anywhere a token may start, so
  `//note`, `x = 1//c` and `a/**/b` work. `/* outer /* inner */` stays flat (ends at the first
  `*/`).
- **`comment O C`** (ProScript, prec 85) → `_lexskip _pattern O _till C C _end`. **`quote O C`** →
  `_lexrule _pattern O _cap TEXT _till C C _end _macro TEXT _end`. Both yield the rule value. O and
  C are strings (`EOL` for C works through the anchor). The user does not register them, so
  `UNLOAD_PROSCRIPT` leaves them alone.
- **`regex.prs`** notation: `^` → `BOL`, `$` → `EOL`, `(?~P)` → `_till P` ("everything before
  the first P"). A literal `^`/`$` outside a class is written `\^`/`\$`.
- **`_quote` is gone**: the op, `EQuote`/`PQuote`, `Parse.quote_literal`/`trim_one`/`tokens_join`
  (if no other user), `Lex.is_end_opener "_quote"`, the printers. EBNF's `quote O X C` element is
  gone. `ebnf.prs`/`regex.prs` comment with a `;` trivia rule they `_unrule` at the end of the file.

**Limits.** A sub-language slot (`regex … end`, `ebnf … end`) is first tokenized under the host
grammar, so host trivia applies there. `regex a/* end` opens a comment and loses the `end`. A
comment inside such a slot is no comment unless G carries a trivia rule.

## Components

- `lib/types.ml` — `pel`: `ETill of pel list`. `lexel`: `LTill of lexel list`, `LBol`,
  `LEol`. `lexrule`: `claims : bool` becomes `kind : lexkind` with
  `lexkind = Chunk | Split | Skip` (exhaustive matching at every user). Ops: `Till`, `Lexskip`. `EQuote`, `PQuote`, `Quote` go (package 4).
- `lib/lex.ml` — `matches`: `LTill`, `LBol`, `LEol` (zero-width ends must be visible inside
  `_till`, so the `p > start` filter applies only to the rule's whole match). `tokenize`: gains
  `?(bol = true)` (whether position 0 is a line start); the trivia pass; trivia starts end a
  default run. `cap_names`, `dedupe` extended.
- `lib/build.ml` — `lexels_of`: `ETill`, `EStr "\n"` → `LEol`, the BOL string → `LBol`; `check_lex` (`_cap` in
  `_till` rejected; nullability: anchors and `_till` are nullable). `_rule` translation: `ETill`
  and the BOL string → BuildError "lexical only".
- `lib/eval.ml` — `_till P` builds a pel (beside `_glued`/`_cap`); the `BOL` dict default (beside `EOL`); `_lexskip PAT` installs
  (beside `eval_lexrule`, kind `Skip`); arity table; `rechunk_rest` passes `~bol`.
- `lib/parse.ml` — `rechunk` passes `~bol`; `quote_literal` & co. go (package 4).
- `lib/grammar.ml` — `add_lex`/`remove_lex`/`of_rules` carry the kind; `Quote` cases go.
- `lib/oracle.ml` — print `_till[…]`, `BOL`, the `_lexskip` kind.
- `examples/proscript.prs`, `ebnf.prs`, `regex.prs`, `brainfck.prs`.

## Strategy

- **Testing:** light-tdd · **e2e:** no
- **Test scope:** `Lex` (`_till` first-occurrence incl. across `\n`, `_till` with no P → no
  match, `LEol` at `\n` and at EOF, `LBol` at 0 / after `\n` / not after indentation / `~bol:false`,
  trivia: discarded, text in `sep`, lines counted, no `TNL` inside, `TNL` after an `EOL`-ended
  trivia, first over token rules, not cut by a younger claim, ends a default run, does not cut a
  string rule's match, unterminated falls back) → `test/test_lex.ml`. `Build.lexels_of` and
  `_rule` rejection (`ETill`/`BOL` in a parse rule, `_cap` in `_till`) → `test/test_build.ml`.
  `_lexskip`/`_till` ops, the `BOL` default, `_unrule` of a trivia rule, trivia in a `_parse` grammar →
  `test/test_eval.ml`. Oracle printing → `test/test_oracle.ml`. Corpus (acceptance): new
  cases `comment-lexical`, `string-lexical`, `quote-comment-rules`, `regex-anchors-till`, and the
  rewritten `_quote` cases.
- **Smoke script:** —
- **Delegation:** delegated

## Implement packages

1. **Contract & tests** — the types, ops (arity table, names) and stubs of Components, every stub
   `failwith "not implemented: …"`; the unit tests of Test scope. No logic. · ticket: `T-062` ·
   files: `lib/types.ml`, `lib/lex.ml`, `lib/build.ml`, `lib/eval.ml`, `lib/grammar.ml`,
   `lib/oracle.ml`, `test/test_lex.ml`, `test/test_build.ml`, `test/test_eval.ml`,
   `test/test_oracle.ml`
   - [x] `dune build` compiles; `dune test` is red only on the new tests, each failing on a
         `not implemented` stub; the corpus is unchanged green
   - [x] the report lists the failing tests
2. **Lexer and kernel** — `_till`, the `BOL`/`EOL` anchors, `_lexskip` and the trivia pass, the
   `~bol` callers, printing. · ticket: `T-062` · files: as package 1 plus `lib/parse.ml`
   (`rechunk`)
   - [x] every package-1 test green, tests unchanged (a wrong signature changes test and signature
         together, reported)
   - [x] the whole corpus green; one decided re-bless for the `BOL` dict line (see Deviations)
3. **ProScript and the sub-languages** — `proscript.prs`: comments as `_lexskip` at the top,
   string and char literals as lexical rules (after the token groups or claim-proof; check which),
   `comment O C` and `quote O C`; `ebnf.prs`: `;` comment as trivia, unruled at the end of the file,
   the `quote` element gone; `regex.prs`: `;` trivia, `^`/`$`/`(?~P)`; `brainfck.prs`:
   `comment ";" EOL`. Corpus: new cases `comment-lexical` (`//note`, `x = 1//c`, `a/**/b` not
   glued, two block comments on a line, a multi-line block comment inside a unit, `//` inside a
   string, comment at EOF), `string-lexical` (exact text, multi-line, empty, `"a // b"`,
   unterminated → error, char literals), `quote-comment-rules` (`quote "<<" ">>"`,
   `comment "#" EOL`), `regex-anchors-till`; every case whose output moves is checked by hand, then
   re-blessed (bless per package, check `git status corpus/`). · ticket: `T-062` · files:
   `examples/*.prs`, `corpus/`, `docs/proscript.md` untouched (docs step)
   - [x] no `_quote` left in `examples/`; every example runs, `brainfck` included
   - [x] `//note` is a comment; `"a // b"` is one string; `" Hallo "` keeps its spaces
   - [x] the whole corpus green, every moved output justified in the report
4. **`_quote` out of the kernel** — remove op, `EQuote`/`PQuote`, `quote_literal`/`trim_one`
   (and `tokens_join` if unused), `is_end_opener`, printers, Grammar cases; delete
   `test/test_quote.ml` and rewrite the tests that build `_quote` patterns; rewrite the corpus cases
   on kernel `_quote`: `quote-literal`/`quote-reserved`/`quote-whitespace` onto a kernel
   `_lexrule … _till …` string rule, the `_quote` halves of `notword-quote` dropped,
   `token-groups-unrule` onto `_rep _notword EOL` rules, the `quote` lines of `corpus/ebnf`. ·
   ticket: `T-062` · files: `lib/*.ml`, `test/`, `corpus/`
   - [x] `grep -rn "_quote\|Quote" lib test` finds nothing; exhaustive matches compile with no
         wildcard added
   - [x] the whole suite green

## Acceptance criteria

- [x] `//note` and `x = 1//c` are comments; `a/**/b` does not satisfy `_glued`
- [x] `/* a */ x /* b */` leaves `x`; `/* outer /* inner */` stays flat
- [x] a block comment spanning lines does not end the unit; line numbers after it are right
- [x] `"a // b"` is one string; `" Hallo "` keeps both spaces; an unterminated string is a
      ParseError and the tokenizer does not fail
- [x] `_till`, the lexical `BOL`/`EOL` anchors and `_lexskip` behave per the Behaviour delta
      (unit tests)
- [x] `regex` notation `^`, `$`, `(?~P)` build the matching elements
- [x] ProScript `comment O C` and `quote O C` work; `brainfck.prs` runs on `comment ";" EOL`
- [x] `_quote` is gone from the kernel, EBNF's `quote` element is gone
- [x] `dune test` green: unit suites and the whole corpus

## Deviations in the run

- **`BOL` in every dump.** The new dict default adds a `BOL` line to every `out.dict` and shifts
  the macro ids by one; package 2 re-blessed that line once, nothing else moved.
- **`regex.prs` `\n` escape.** A `"\n"` string in a lexical pattern is the `EOL` anchor, so the
  single-element handler turns a `\n` element into `_chars`, which consumes the newline.
- **`define`** is a kernel rule with `_cap PATTERN _rep _notword _word = _end`, in place of the
  EBNF `quote "define" PATTERN "="` element.
- **`(?~ P)`** is a branch of `regex.prs`'s group rule (`_alt` with `_cap RX_TL ~`), since a
  second rule on the `(` head broke `(?<`.
- **Unterminated string.** `print "offen` reports `ParseError: trailing token "offen"`, after the
  `"`, not at it. It is a ParseError, and the tokenizer stays total.
- **`Parse.starts_line`** decides `~bol` for a rechunk: a token opens its stream or follows a
  `TNL`. A newline inside trivia text in a `sep` is not seen, so `BOL` right after such a trivia
  reads false.
- **New corpus cases:** `comment-lexical`, `string-lexical`, `string-unterminated`,
  `quote-comment-rules`, `regex-anchors-till`. `corpus/quote-proscript` binds `k = /* … */ 7`,
  since a comment is no operand. Suite: 473 unit tests, 141 corpus cases.
