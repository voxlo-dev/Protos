# Spec — Purpose splits: `_exec`, `_eval`, `_read`, `_parse`, `_setnth`, `_len`

Date: 2026-11-23 · Status: done · Tickets: `T-083`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

ADR 0158 splits ops that carry two purposes, before the kernel restructure (`T-084`, `T-038`), so
that the restructure stays behaviour-neutral. Today `_exec` activates a macro and also drives a
string as a nested top level. `_read K P` writes a key so that `_exec K` can find the file again
through `Build.origin`. `_parse` reports failure by returning its input. `_setnth` duplicates
`_store` on a `_nth` place, `NIL_KEY` has two corpus users, and `_len` calls everything a scalar.

## Scope

- **In:** `_exec`, a new `_eval`, `_read`, `_parse`'s failure channel, dropping `_setnth` and
  `NIL_KEY`, `_len`'s domain. Every `.prs` file, unit test and corpus case moves along.
- **Out:** splitting `_parse` into `_match`/`_parse` (rejected, ADR 0158). Native macros and the
  module split (`T-084`). ProScript `return` (`T-086`).

## Approach

`_exec` keeps its macro and `Nil` arms. Every other operand is a RunError, and the node inspection
goes with them. The string arm moves to a new opcode `Eval` (`_eval TEXT NAME`, arity 2), which
calls today's `exec_text`. NAME is resolved like a `_read` path (`resolve_path`): the stream is
labelled `<resolved>` and driven from its dirname. So `_eval (_read P) P` reproduces today's import,
label and relative-path base included (ADR 0061, 0099), without a side table. `_read` loses its
target operand and yields the text. `Build.origin` and `exec_named` go, and `set_mem`/`del_mem`
lose their second duty.

`_parse` stops catching anything. On a lexical rule, a pattern that does not cover all of S raises
a `ParseError`. A match yields the action's value as it is, and the text when there is no action
or the action yields `Nil`. On a grammar, the `ParseError` from `Parse.parse_text` propagates. Both
become a throw to `ERROR` in the innermost frame (ADR 0166). So do errors thrown from inside an
action that runs during the parse, which already arrive as `Thrown` since `T-082`. That gives one
failure path.

`_setnth`, its opcode and its word go. `_nth` dereferences its operand, so `_store (_nth X I) V`
works only on a place from a rule slot (ADR 0128). `regex.prs` builds `RX_ON` in append order, and
corpus cases write through a local `put` rule (`T-087`).
`NIL_KEY` leaves the dict defaults. `_len` yields 1 for a `Val` and the length for a `VSeq`, and is
a RunError for anything else.

## Behaviour delta

Against the sprint's Behaviour context, §6.5 and §1.4:

- **`_exec M`** activates a macro and yields its result. `Nil` is a no-op that yields `Nil`. Any
  other value, a string included, is a RunError `_exec: expected a macro, got a <sort>`.
- **`_eval TEXT NAME`** tokenizes TEXT and drives it as a nested top level (unchanged semantics:
  no frame body, no capture, no namespaces, and dict and grammar are shared). It yields the stream's
  result register. NAME must be a string and is resolved like a `_read` path. The stream's tokens
  carry the source `<resolved NAME>`, and relative paths inside it resolve against the dirname of
  the resolved NAME. TEXT that is not a string is a RunError.
- **`_read P`** yields the file's text as a string and writes nothing. Nothing remembers where a
  string came from.
- **`_parse L S`** (lexical rule): when L's pattern matches all of S, it yields the action's value,
  or S when there is no action or the action yields `Nil`. An action that yields its own text is a
  match. When the pattern does not match all of S, it throws `["ParseError", "_parse: no match for
  \"S\"", WHERE]` to `ERROR`.
- **`_parse G S`** (grammar): it yields the evaluated units. A parse failure throws the parser's
  `ParseError` to `ERROR`. Errors from actions run during the parse throw as they are.
- **`_setnth`** is no word. `_store (_nth P I) V` replaces element I where P is a place a rule slot
  hands over. Core has no element write without a rule (`T-087`), so `regex.prs` builds its `RX_ON`
  table in append order.
- **`NIL_KEY`** is no dict default.
- **`_len X`** is 1 for a number or a char, and the length for a string or a list. For `NIL`, a
  key that holds `NIL`, a macro, a rule, a pattern or an NT, it is a RunError `_len: expected a
  sequence or a scalar, got a <sort>`.
- **ProScript:** `import P` is `_eval (_read P) P`. `readfile P` is `_read P`. `run X` activates a
  macro only. The generated compound-assignment rules are driven with `_eval`. `NUMBER_PARSE_M`
  (behind `toint`/`tofloat`) falls back to the trimmed text only on a `ParseError`, and rethrows
  every other error.

## Components

- `lib/types.ml` — opcode `Eval` added, `Setnth` removed.
- `lib/parse.ml` — word table: `("_eval", Eval, 2)`, `_read` arity 1, `_setnth` removed.
- `lib/oracle.ml`, `test/helpers.ml` — op names follow the opcode set.
- `lib/build.ml` — `origin` goes. `set_mem`/`del_mem`/`reset` only touch `mem`.
- `lib/eval.ml` — `exec` (macro/Nil only), a new `eval_text` arm (on `exec_text`), `Read`,
  `Parse` and `parse_lexical`, `seq_op` (`Len`, no `Setnth`), the dict defaults (no `NIL_KEY`).
  Every exhaustive match on the opcode type follows.
- `examples/*.prs` — the six program heads, `proscript.prs` (EBNF/REGEX loading, `import`,
  `readfile`, the import comment), `numbers.prs` (`NUMBER_PARSE_M`), `regex.prs` (`_setnth`).
- `corpus/` — 116 `_read PRS … / _exec PRS` heads and the other `_read`/`_exec`-on-a-string users,
  the three `_parse` cases, 14 `_setnth` cases, two `NIL_KEY` users, `_len` users, and every
  `out.dict` that lists `NIL_KEY`.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `test/test_eval.ml` covers `_exec` (macro, Nil, string → error), `_eval` (label,
  dir, result), `_read` (yields text, no write), `_parse` (lexical match / action Nil / no-match
  throws, grammar failure throws, a caught failure can be inspected), and `_len` (scalar, seq, error
  arms). The `Build.origin` test goes. `test/test_lex.ml`'s `NIL_KEY` unit-count test uses another
  key. The corpus stays the acceptance guard: blessed per package, with every changed case reviewed.
- **Smoke script:** —
- **Delegation:** delegated
- **e2e test case:** —

## Implement packages

1. **`_exec` / `_eval` / `_read`** — the opcode and arity changes, `origin` and `exec_named` go,
   and every `.prs` and corpus user moves to `_eval (_read P) P` or `_read P` · ticket: `T-083` ·
   files: `lib/types.ml`, `lib/parse.ml`, `lib/oracle.ml`, `lib/build.ml`, `lib/eval.ml`
   (`exec`, `exec_text`, `Read`), `test/helpers.ml`, `test/test_eval.ml`, `examples/*.prs`,
   `corpus/*/in.src`
   - [x] `_exec` on a string is a RunError and `_eval` drives text under the label and dir its
     resolved NAME gives. `Build.origin`, `exec_named` and the node inspection are gone.
   - [x] `examples/bubblesort.prs` and the other program heads run via `dune exec bin/main.exe`.
     An error inside an imported file still names that file, and a nested relative import still
     resolves against the importing file.
   - [x] Corpus rewritten mechanically (a script, never by hand per file), blessed, with `git diff
     corpus/` reviewed: only the `in.src` rewrites and the message changes this delta names.
     Unit tests for the new arms are added. `dune test` is green.
2. **`_parse` throws** — `Parse` and `parse_lexical` per the delta, with the callers in `.prs`
   files and the corpus · ticket: `T-083` · files: `lib/eval.ml` (`Parse`, `parse_lexical`),
   `examples/numbers.prs` (`NUMBER_PARSE_M`), `examples/proscript.prs` (`TOKENS_M`: check that it
   cannot fail), `corpus/parse-op`, `corpus/regex-anchors-till`, `corpus/regex-notation`,
   `test/test_eval.ml`
   - [x] A lexical no-match and a grammar failure both throw `ParseError` to `ERROR`. A match whose
     action yields its own text yields that text.
   - [x] `toint "abc"` and `tofloat "x"` behave as before. An error inside `NUM_LIT_M` is not
     swallowed.
   - [x] The changed `_parse` cases catch the throw where they used to test the decline, and are
     reviewed and blessed. `dune test` is green.
3. **`_setnth`, `NIL_KEY`, `_len`** — the drops and `_len`'s domain · ticket: `T-083` · files:
   `lib/types.ml`, `lib/parse.ml`, `lib/oracle.ml`, `test/helpers.ml`, `lib/eval.ml` (`seq_op`,
   dict defaults), `examples/regex.prs`, `corpus/*` (`_setnth`, `NIL_KEY`, and `_len` on a
   non-sequence), `test/test_eval.ml`, `test/test_lex.ml`
   - [x] `_setnth` is unknown to the parser. `regex.prs` needs no `_setnth`, and the
     ProScript programs run.
   - [x] `NIL_KEY` is absent from the dict dump. The two `in.src` users are rewritten.
   - [x] `_len` of `NIL` or a macro is a RunError. Cases that relied on rank 1 are rewritten,
     found by running the corpus rather than by grep.
   - [x] Blessed, with the `out.dict` diff checked to be exactly the `NIL_KEY` line plus the
     reviewed cases. `dune test` is green.

## Acceptance criteria

- [x] `_exec` takes a macro or `Nil` only. `_eval TEXT NAME` drives text under NAME's label and
  directory. `_read P` yields text, and no origin table exists.
- [x] `_parse` failure, lexical or grammar, is a throw to `ERROR` with KIND `ParseError` that
  `_catch ERROR` / `try` can catch and inspect.
- [x] `_setnth` and `NIL_KEY` do not exist. `_len` of a non-sequence non-scalar is a RunError.
- [x] Every example program runs. Unit tests and the 150-case corpus are green, and every changed
  corpus case was reviewed, blessed per package.

## Decisions

- [0168](sprint-decisions.md#0168--the-details-of-the-purpose-splits) — `_eval`'s NAME is a path;
  `_parse` throws on no-match only; `NUMBER_PARSE_M` rethrows non-ParseErrors
