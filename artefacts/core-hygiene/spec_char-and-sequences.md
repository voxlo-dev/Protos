# Spec — char as a value, sequence ergonomics, `+` on sequences

Date: 2026-10-07 · Status: done · Tickets: `T-020`, `T-015`, `T-019`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

A character is an int at runtime (ADR 0039), so a lone char prints as `72`, `_typeof` can never
answer 7, and any later display hook (`_str`, `T-036`) would get a bare number with the "this was
a char" information already gone. The sequence core has no spelling for an empty sequence and no
char cast, and `" a " + " b "` is a RunError.

The cut follows `T-036`'s split — mechanism down, policy up: the **representation** (a char knows
it is a char) goes into the kernel; **syntax and meaning** (char literal, what `+` does) stay
grammar; the **display hook** stays `T-036`'s.

## Scope

- **In:** char as a scalar value form; permissive kernel arithmetic with a fixed result-form
  rule; `_char` cast; `EMPTY_STRING`/`EMPTY_LIST` preset keys; a ProScript char literal; `+`
  concatenating two sequences in ProScript.
- **Out:** a `_str`/print hook (`T-036`); a native concatenation op (same O as a loop — ADR 0092);
  `list + element` appending (stays an error); a sequence representation with sub-linear concat.

## Approach

`num` gains a third form `Chr of int` beside `Int`/`Flt`, so a char rides through every
arithmetic path as a number and the exhaustive matches point at each site that must decide.
`coerce TChar` *converts* an int to a char instead of only checking it, so every existing
`_bindchar` slot and every `_append` onto a string keeps accepting codepoints. Strings decode
into `Chr` elements.

`+` is reinstalled in ProScript after `for` exists, with a dispatch: two sequences → append each
element of the right onto the left; anything else → `_add` as today. The concatenation loop is
core `_whilenot0` over `PL*`-keys only — an inner `for` would clobber the shared slots of a user
`for` the `+` runs inside (activation sharing, `T-030`). `Grammar.install` prepends,
so the new rule shadows the old one, and every macro installed earlier (`++`, `for`, `until`, …)
keeps the fast numeric `+` its captured grammar holds — the dispatch costs only in code written
after it.

## Behaviour delta

Against the sprint file's §1.4 / §2 slice:

- **char is a value form** (§2): `_nth " Hallo " 0` yields the char `H`; `_print` emits it as
  UTF-8 text; the dump shows `C : char = H`; `_typeof` on a char answers **7**. A string is still
  `listof char` and its elements are chars.
- **`coerce TChar`** accepts a char unchanged and converts an int in the Unicode scalar range
  (0…0x10FFFF, no surrogates) to a char; anything else is `type mismatch on bind`.
  `chars[ 72 97 … ]`, `_append T 33`, `_setnth R 0 74` keep working.
- **Arithmetic** (`_add _sub _mul _div _mod _and _or _xor`) accepts every scalar form. Result
  form: **float is contagious, otherwise the left operand decides.**

  | left \ right | char | int | float |
  | --- | --- | --- | --- |
  | char | char | char | float |
  | int | int | int | float |
  | float | float | float | float |

  A char result outside the scalar range is a RunError. Bitwise ops on a float keep failing as
  today. Arithmetic on a non-scalar names both sorts in its message (e.g. `_add: string and int`).
- **A sequence index may be a char** (its codepoint).
- **`_char <any>`** (Cast, beside `_int`/`_float`): int/float (truncated) → char, char → char, a
  one-element string → its char; anything else, or an out-of-range codepoint, is a RunError.
  `_int`/`_float` accept a char and yield its codepoint.
- **Preset keys** (§2): `EMPTY_STRING` (empty `listof char`) and `EMPTY_LIST` (empty
  `listof nil`) join `NIL`/`NIL_KEY`/`EOL` — ordinary, overwritable values. There is still no
  sequence-concatenation instruction; `_append` takes an element (§1.4 unchanged there).
- **ProScript:** `' x '` is a char literal (a one-char quote through `_char`). `a + b` with both
  operands sequences yields a new sequence: `a`'s elements followed by `b`'s, each coerced into
  `a`'s element tag — `" ab " + " cd "` → `abcd`, `" ab " + [ 33 ]` → `ab!`,
  `EMPTY_STRING + EMPTY_STRING` is still a string. Two scalars → `_add` with the table above
  (`' a ' + 1` → `b`). Sequence + scalar or scalar + sequence raises.

## Components

- **`lib/types.ml`** — `num = Int | Flt | Chr`; `seq_of_string` builds `Chr` elements;
  `string_of_seq` reads `Chr` (an int element in a `TChar` sequence can no longer occur).
- **`lib/eval.ml`** — `tag_ok`/`coerce` for `TChar` (convert, range-check); `type_id` 7 for `Chr`
  (and the stale comment on id 7 goes); `num_binop` and friends implement the result-form table;
  `as_num` message names the sorts; `as_index` accepts `Chr`; `Cast` gains `ToChar`, and
  `ToInt`/`ToFloat` accept `Chr`; preset keys stored beside `NIL_KEY`.
- **`lib/parse.ml`** — `_char` in the core-op table (`Cast ToChar`, arity 1); the literal guard's
  `TChar` comment ("coerce narrows") made true.
- **`lib/oracle.ml`** — dump/print/`_typeof` names for `Chr` (`char = H`), `_char` op name.
- **`examples/proscript.prs`** — char literal rule; `+` reinstalled after `for`; `T_CHAR` comment
  no longer says "reserved". `docs/proscript.md` follows at the docs step, not in a package.
- **Tests:** `test/test_protos.ml` (extend, no new file); `corpus/` cases.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `Eval` — coerce `TChar`, the arithmetic result-form table (every cell),
  `_char`/`_int`/`_float` on chars incl. range errors, `_typeof` 7, char index; `Oracle` — char
  dump/print. Corpus: `string-as-chars` and `string-iteration` re-blessed (chars print as text);
  new cases for the core spelling (empty-sequence keys + `_char`) and for `+` on sequences.
  Every dump gains the two preset keys — re-bless and review per package (`git status corpus/`).
- **Smoke script:** —
- **Delegation:** delegated
- **e2e test case:** —

## Implement packages

1. **char as a value** — `Chr` form, coerce, `_typeof`, display, arithmetic table, char index,
   sort-naming error · ticket: `T-020` · files: `lib/types.ml`, `lib/eval.ml`, `lib/oracle.ml`,
   `lib/parse.ml`, `test/test_protos.ml`, `corpus/string-as-chars`, `corpus/string-iteration`
   - [x] `_nth " Hallo " 0` prints `H`, dumps as `char = H`, `_typeof` answers 7
   - [x] `chars[ 72 97 108 108 111 ]`, `_append T 33`, `_setnth R 0 74` behave as before (now as chars)
   - [x] every cell of the result-form table has a unit test; an out-of-range char result raises
   - [x] `_add` on a string and an int raises naming both sorts
   - [x] `dune build` clean with no new wildcard catch-alls on `num`/`value`; re-blessed corpus diffs reviewed and limited to char display
2. **core spelling** — `_char` cast, `_int`/`_float` on chars, `EMPTY_STRING`/`EMPTY_LIST` ·
   ticket: `T-015` · files: `lib/eval.ml`, `lib/parse.ml`, `lib/oracle.ml`, `lib/types.ml`,
   `test/test_protos.ml`, `corpus/`
   - [x] `_char 33`, `_char 33.9`, `_char <one-char string>` yield `!`; a longer string, a negative or surrogate codepoint raise
   - [x] a core-only corpus case builds a string from `EMPTY_STRING` with `_append` + `_char` and a list from `EMPTY_LIST`, and shows an empty string ≠ empty list
   - [x] every corpus dump's only extra change is the two preset-key lines
3. **ProScript `+` and char literal** · ticket: `T-019` · files: `examples/proscript.prs`, `corpus/`
   - [x] `' ! '` is a char; `' a ' + 1` prints `b`
   - [x] `" a " + " b "` prints `ab`; `" ab " + [ 33 ]` prints `ab!`; `[ 1 , 2 ] + [ 3 ]` is `[1 2 3]`; `EMPTY_STRING + EMPTY_STRING` dumps as a string; `" a " + 1` raises
   - [x] `++`/`for`/`until` still use the numeric `+` (no dispatch in their bodies)
   - [x] bubblesort (or the heaviest loop corpus case) timed before/after with the same command; numbers in the report

## Acceptance criteria

- [x] A lone char is a char: printed as text, dumped as `char`, `_typeof` 7
- [x] Every existing codepoint-writing program still runs (coerce converts)
- [x] Kernel arithmetic follows the result-form table; ProScript comparisons with mixed int/float stay correct (`2 < 2.5` is true)
- [x] `_char` round-trips with `_int`; out-of-range codepoints raise
- [x] `EMPTY_STRING`/`EMPTY_LIST` exist and differ
- [x] `" a " + " b "` concatenates (sprint acceptance signal); mixed sequence/scalar `+` raises
- [x] `dune test` green
