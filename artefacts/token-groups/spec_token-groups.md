# Spec — Token groups

Date: 2026-10-22 · Status: done · Tickets: `T-056` (settles `T-039` as keep)

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

Chunking splits only at whitespace, so `f(x)`, `ARR[CUR]`, `a<=b`, `"text"` and brainfck's
`+++[>+<-]` need spaces, and `//x` is a word. A program declares character groups whose
boundaries are token boundaries too: `_tokengroup` (runs join) and `_tokensingle` (one char per
token). Each declaration is a rule value that `_unrule` withdraws (ADR 0116–0119).

## Scope

- **In:** the two declarations, `_unrule` on them, number munching ahead of groups, re-chunking of
  unread stream text, the revised `_quote` trim, the migration of ProScript, `ebnf.prs`, every
  example and the corpus, and brainfck written dense.
- **Out:** numbers as grammar, longest-match against terminals, the base layer (`T-053`),
  slot-end parser work (`T-048`), `T-055`.

## Approach

Groups live in the grammar (`grammar.groups`, youngest first) and bump its version like a rule.
The lexer stays grammar-independent. It takes a classifier `int -> cclass`, and the caller builds
that from `Grammar.current` (`Grammar.char_class`). With no classifier every character is `CWord`,
which chunks exactly as today.

Re-chunking is lazy per stream. `drive_stream` remembers the `groups` list its tokens were
chunked under. After every unit it compares that list physically against
`!Grammar.current.groups`. On a change it re-chunks `btoks[pos..]` from `Σ sep ^ raw`, keeping
lines, and resumes. An outer stream makes the same check once its running unit (the one that
`_exec`'d the inner stream) returns, so every stream on the stack is covered without walking the
stack. Macro bodies are never re-chunked (ADR 0118).

Group changes are **not** propagated to `Own` frames (`Frame.propagate`). They steer no parse, so
the body caches stay valid. `_quote` classifies its trim against the groups in force when it is
parsed (`Grammar.current`).

## Behaviour delta

- **Chunking (konzept §1.3):**
  - Whitespace and newlines still split.
  - Every other character has a class: `CWord` (never declared), `CJoin gv` (a `_tokengroup`) or
    `CSingle` (a `_tokensingle`). A character in several groups takes the youngest.
  - Adjacent characters stay in one token only if both are `CWord`, or both are `CJoin` of the
    same group. A `CSingle` is always a token of its own.
- **Numbers:**
  - At the start of a run, a digit makes the chunker take the longest prefix matching the number
    form (hex, or `digit+ (.digit+)? ([eE][+-]?digit+)?`).
  - If the character after that prefix is `CWord`, the prefix is discarded and the run chunks by
    class (`2nd`, `1e`, `1O` are words).
  - Otherwise the prefix is one `TNum` token: `1e-5`, `3.14`, `0x1F`. `3-1` and `1..10` split.
- **Declarations:**
  - `_tokengroup <string>` and `_tokensingle <string>` each take one char-string operand. An empty
    string or a whitespace character is a RunError.
  - Each declaration creates grammar version v+1 and returns `RuleV (Group g)`.
  - `_unrule` withdraws a group, which uncovers older groups for its characters. Withdrawing a
    group that is not installed is the same RunError as for a rule.
- **Re-chunking (§1.2):** after a unit that changed the groups, the unread rest of every frame-0
  stream on the stack is re-chunked. An `_exec`'d string and every REPL input are tokenized under
  the groups in force when they are read. Tokens already read keep their chunking.
- **`_quote` (§3.4a):**
  - At each end at most one whitespace character is dropped, and only if the characters on both
    sides of it would join. Those are the delimiter's edge character and the content's edge
    character, or the other delimiter's when the content is whitespace only. "Join" means the same
    `CWord`/`CJoin` class, never `CSingle`.
  - With no groups, today's behaviour holds exactly (`" "` is `""`). With `"` a single,
    `"Hallo Welt"` is verbatim and `" "` is one space.
- **Dumps:** a group value is shown as `group@v<gv> join "<chars>"` or
  `group@v<gv> single "<chars>"`.
- **ProScript (§9):**
  - It declares, right after `_register`:
    - `_register _tokengroup _word +-*/=%&|<>!`
    - then `_register _tokensingle _word "'.()[]{},;:`
  - `UNLOAD_PROSCRIPT` withdraws them with its rules.
  - Strings and terminals are written unpadded (`"rule"`, empty string `""`).

## Components

- **`lib/types.ml`**
  - `type cclass = CWord | CJoin of gv | CSingle`
  - `tokgroup = { chars : int list; single : bool; gv : gv }`. The name avoids "group", which
    already means a head's active rules in `grammar.ml`.
  - `rulev = Syntax of rule | Group of tokgroup`, so the value constructor is
    `RuleV of rulev`.
  - `grammar` gains `groups : tokgroup list`.
  - `body.btoks` becomes `mutable`, written only by frame 0's driver.
  - Opcodes `Tokengroup | Tokensingle`.
  - Exhaustive matches mark every site that needs to change.
- **`lib/lex.ml`**
  - `tokenize : ?src:string -> ?line:int -> ?classes:(int -> cclass) -> string -> tok array`,
    defaults `line = 1` and `classes = fun _ -> CWord`.
  - It decodes UTF-8 to classify, but `raw` and `sep` stay byte-exact.
  - It holds the number-munch logic, with `num_of_chunk` reused for the prefix value.
  - It still depends on nothing but `Types`.
- **`lib/grammar.ml`**
  - `add_group : grammar -> tokgroup -> grammar` stamps and bumps the version, like `install`.
  - `remove_group : grammar -> tokgroup -> grammar option`.
  - `char_class : grammar -> int -> cclass` resolves to the youngest group (precompute a table
    when the list changes, or cache it by physical `groups`).
  - `empty.groups = []`.
- **`lib/parse.ml`**
  - `_tokengroup`/`_tokensingle` in the core-op table (arity 1).
  - `trim_one` becomes class-aware, taking the opening/closing delimiter raws and
    `Grammar.char_class !Grammar.current`.
- **`lib/eval.ml`**
  - The two ops validate the operand (`TSeq TChar`), build the group and install it on
    `Grammar.current`. They do not propagate.
  - `Unrule` dispatches on `Syntax`/`Group`.
  - `exec_text` tokenizes with the live classifier.
  - `drive_stream` re-chunks as described in Approach.
  - `type_id`/`sort_name` and the rest follow the new shape.
- **`lib/oracle.ml`:** the group dump line.
- **`bin/main.ml`:** file run, REPL input and `block_balance` tokenize with the live classifier.
- **`examples/*.prs`, `corpus/*`:** the migration (package 4).
- **`ebnf.prs`:** besides its strings, the internal delimiters `<<ebnf` / `ebnf>>` fall apart
  under the operator group. They get group-proof names made of word characters only.

## Strategy

- **Testing:** light-tdd · **e2e:** no
- **Test scope:**
  - Lexer chunking (`test/test_lex.ml`): classes, youngest wins, number munch and fallback,
    no-classifier identity, UTF-8, the `line` start, and `Σ sep ^ raw` round-trip.
  - Grammar groups (`test/test_grammar.ml`): add/remove/version, and `char_class` uncovering an
    older group.
  - Quote trim (`test/test_quote.ml`).
  - Ops, `_unrule` and re-chunking (`test/test_eval.ml`): an outer stream that `_exec`s a
    declaring string, a captured body keeping its chunking, and a REPL-style second tokenize.
  - Oracle dump (`test/test_oracle.ml`).
  - Corpus cases for the acceptance signals (package 4).
- **Smoke script:** —
- **Delegation:** delegated for packages 1–3. Package 4 (migration) runs inline, at the user's
  call.
- **e2e test case:** —

## Implement packages

1. **Contract & tests** · ticket: `T-056` · files: `lib/types.ml`, `lib/lex.ml`,
   `lib/grammar.ml`, `lib/parse.ml`, `lib/eval.ml`, `lib/oracle.ml`, `bin/main.ml`, `test/*.ml`
   - [x] The type changes from Components land, and every existing match site is adapted to
     compile. A syntax rule behaves exactly as before.
   - [x] New functions and ops are stubs that `failwith "T-056: not implemented"`:
     `Grammar.add_group`/`remove_group`/`char_class`, the two ops, `_unrule` on `Group`, the
     `?classes` path of `tokenize`, re-chunking, and the class-aware trim.
   - [x] Tests for the Test scope exist in the named files, and the suite builds.
   - [x] The suite is red only from the stubs. The pre-existing tests stay green, except
     `test_quote` cases asserting the old trim, which are rewritten to the new rule. The failing
     test list is recorded in the report.
2. **Lexer + grammar groups** · ticket: `T-056` · files: `lib/lex.ml`, `lib/grammar.ml`
   - [x] The package-1 tests for lexing and grammar groups are green.
   - [x] With no classifier, every corpus case is unchanged (`dune test` corpus green).
3. **Ops, re-chunking, quote, CLI** · ticket: `T-056` · files: `lib/eval.ml`, `lib/parse.ml`,
   `lib/oracle.ml`, `bin/main.ml`
   - [x] Every remaining package-1 test is green.
   - [x] Without declarations the corpus is unchanged.
4. **Migration** (inline) · tickets: `T-056`, `T-039` · files: `examples/*.prs`, `corpus/*`,
   `docs/proscript.md` only where code is quoted
   - [x] ProScript declares its groups at the top, in the documented order. Every padded string
     and terminal in ProScript, `ebnf.prs`, the examples and the corpus is unpadded, and the ebnf
     delimiters are renamed.
   - [x] `brainfck.prs` declares `_tokensingle "+-<>.,[]"` and runs `+++[>+<-]`-style code; it shadows
     ProScript's groups instead of unloading them (ADR 0121).
   - [x] New corpus cases: `f(x)` / `ARR[CUR] = 1` / `"Hallo Welt"` / `//comment`; numbers
     `3.14`, `1e-5`, `1..10`, `3-1`; a group withdrawn with `_unrule` gives its characters back;
     a captured body keeps its chunking.
   - [x] The corpus is blessed per step, with `git status corpus/` checked after each bless.
   - [x] Every example runs.

## Acceptance criteria

- [x] A program without declarations chunks exactly as today (the full corpus is unchanged
  before migration).
- [x] ProScript code reads without spaces at group boundaries: `f(x)`, `ARR[CUR] = 1`,
  `"Hallo Welt"` verbatim, `//comment`.
- [x] `3.14`, `1e-5` and `0x1F` are numbers, `2nd` is a word, and `1..10` / `3-1` split.
- [x] `_unrule` of a group restores the older classification for the text read after it.
- [x] A body captured under one set of groups runs unchanged under another (brainfck).
- [x] `dune test` is green: unit suites and the whole migrated corpus.
