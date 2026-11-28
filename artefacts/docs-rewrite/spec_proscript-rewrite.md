# Spec — ProScript rewrite on core ops

Date: 2026-11-28 · Status: done · Tickets: `T-071`, `T-049`, `T-101`, `T-102`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`.

## Goal / problem

`examples/proscript.prs` is the language every program loads, and it is slow: a numeric `+` runs
a type switch, comparisons go through helper rules, every rule body opens a scope, `until`
appends through `+=`, `define` splits its pattern char by char, and loading takes ≈0.34 s, of
which the notation modules are only ≈25 ms. Rewritten by hand on core ops it keeps its surface,
gains the missing loop forms and `switch` (`T-049`), and loses its two parse bugs (`T-101`,
`T-102`).

## Scope

- **In:** a new `examples/proscript.prs` on core ops, same surface; `for … of`, `for I in N`,
  `switch`; strings and chars that end at their line (`T-101`); the parser fix for `T-102`; the
  measurement against today's source.
- **Out:** native rule bodies for `+` (ADR 0189: every operator body is a raw macro); the demo
  (`T-107`); comments in other programs (`T-104`); `docs/proscript.md`, which explains today's
  source and retires in `T-107`.

## Approach

Every rule is written as `_set _rule P _pattern … _end _macro … _end` — no `rule ebnf … end` and no
`{ }` block in ProScript's own source, so a body opens a scope only where it needs locals of its
own. Comparisons and `not` inline the `_sign` formulas, `!=`/`>=`/`<=` negate with `_xor … 1`;
`_local`/`_exec`/`_if` are called directly. `until` appends in a `_while`, `+` on sequences uses
`_append`/`_cat`, `define` tokenises its pattern in one `_parse` under a grammar instead of a
char loop. ebnf, regex and numbers stay imported (cheap; `rule ebnf … end` and `regex … end` are
surface). The `T-102` fix is in the kernel parser (ADR 0187), the `T-101` fix in ProScript's
string rule (ADR 0188).

## Behaviour delta

Against the sprint's §9 context. **Kept** — the surface `T-105` writes into the ProScript
rulebook, precedences in brackets:

- Lexing: operator chars `+-*/=%&|<>!^~` run together, punctuation `"'.()[]{},;:` stands alone;
  `/* … */` and `// …` are trivia; `'c'` a char, `"text"` a string (exact text); number literals
  from `numbers.prs`; the notations `ebnf`, `regex`, `numbers` are loaded.
- Definitions: `rule PATTERN prec P run BODY` and `… prec P assoc right run BODY` (100), activated
  in the caller's scope; `define PATTERN = { BODY }` (100), UPPERCASE words parameters, the rest
  terminals, at least one terminal, the body sees its own rule, yields the rule; call
  `run PATTERN` (95); `return` / `return V` (95 / 40).
- Statements: `{ … }` block with its own scope (90); `run M` (95) on a macro or a key holding one;
  `A ; B` (0, right); `X = V` (10, right) yields V; `local X [= V]` (10, right) in the caller's
  scope; `delete X` (95) yields the old value; `import P` (95) into the caller's scope.
- IO and types: `print V` (40), `input` (95), `readfile P` (85), `writefile T to P` (40),
  `typeof V`, `tochar V`, `toint V`, `tofloat V` (85; text is parsed, a non-number text is a
  RunError).
- Arithmetic: `+ -` (60), `* / %` (61), `|` (70), `^` (71), `&` (72), `<< >>` (73), unary `-`
  (80), `~` (81), `( X )` (90), `++X --X X++ X--` (91); `seq + V` appends, `seq + seq`
  concatenates; `+= -= *= /= %= &= |= ^=` (10, right) write back.
- Logic: `true`/`false` are 1/0; `not` (32); `== != < >= <= >` (50) yield 1/0, a char on the left
  compares by code; `==`/`!=` on sequences elementwise, a sequence against a scalar unequal; `and`
  (31), `or` (30) short-circuit and yield 1/0.
- Control: `if C then B [else B]` (100); `while C do B` (100); `for X in S do B` (100) yields S;
  `break` (95) leaves the innermost loop; `throw V` (40), `try B catch E H` (100), E declared in
  the caller's scope.
- Lists: `[a, b, …]` (90), `lengthof S` (85), `S[I]` (92); `A until B` and `A until B step S`
  (55, see *Changed*), a step of 0 is an error.
- Loading: `PROSCRIPT = _eval _read P P` yields the handle, `_unload PROSCRIPT` takes every rule
  back; functions built with `define` stay.

**New** (`T-049`):

- `for I of S do B` (100): I runs over the indices `0 … lengthof S − 1`; yields S.
- `for I in N do B` (100) with N an int: I counts `0 … N − 1`, nothing for N ≤ 0; yields N.
- `switch V case A then B1 case C then B2 … [else BE]` (100): the cases chain on one line or on
  the closing `}` lines like `} else {`; the case values are evaluated in order until the first
  one `==` V, whose body runs and is the result; no match runs BE, or yields NIL without `else`.

**Changed:**

- `T-101`: a `"` or `'` with no partner on its own line starts no literal; it chunks as a plain
  token. A quote can no longer pair with one on a later line, so a stray `"` inside an unfinished
  construct (`regex … "c' … end`) leaves the following lines and `_unload PROSCRIPT` alone. Text
  spanning lines is written `"""…"""`, which closes at the next `"""` anywhere.
- Escapes (ADR 0191): `\n \t \r \0 \\ \" \'` in `"…"` and `'…'`, an escaped quote does not close the
  literal, an unknown escape is a RunError when the literal is read; `"""…"""` is verbatim.
- `until` binds at 55, below `+ -` and above the comparisons: `0 until n - 1` ends at `n - 1`,
  `i + 1 until n` starts at `i + 1`. At 80 the `T-102` reparse would read `0 until n - 1` as
  `(0 until n) - 1`.
- `numbers.prs` offers `_number TEXT`: the number TEXT spells by the literal rule, blanks at its
  ends and one sign allowed, else TEXT unchanged; ProScript's `toint`/`tofloat` read text with it.
- Loading reads the notations and the literal rules last, so ProScript's own lines lex under the
  token groups alone (every active lexical rule costs per token).
- `T-102` (kernel, ADR 0187): a slot whose anchor is optional — a terminal-led `_opt` behind it,
  or a group divergence in which one branch ends there — is reparsed at its rule's own
  precedence when none of the anchoring terminals follows it. `run K = 7` is an assignment to the
  place `run K` with or without a slot-led `define` beside it; `run 1 + 2 mxmax 4` still binds
  `1 + 2`.

## Components

- `examples/proscript.prs` — rewritten whole, in the section order of today's file; internal keys
  UPPERCASE, a body that writes a caller's key names its own with a `_` prefix. Helper rules a
  body needs only at load are deactivated afterwards (memory: activated rules shadow later lines).
- `lib/grammar.ml` / `lib/parse.ml` — the optional-anchor reparse; the module map is unchanged.
- Tests: `test/protos/proscript-control.prs` (for of, for in N, switch),
  `test/protos/notations.prs` (T-101: its `_char 34` and last-line workaround go),
  `test/protos/proscript-fn.prs` (T-102: `run rk_K = 7` after a slot-led `define`, its
  first-in-file workaround goes), `test/unit/` parse suite (the reparse).
- Measurement: `bench/bench.py` on today's source (`git show HEAD:examples/proscript.prs` into
  `.temp/`) and on the new one in one session; activations per bubblesort inner iteration and
  load time → `artefacts/docs-rewrite/perf-proscript.md`.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** every existing Protos test stays green unchanged except the two workarounds —
  they are the oracle for "same surface"; new Protos tests for each new form and both bugs; a
  parse unit test for the reparse, both anchor shapes.
- **Smoke script:** —
- **Delegation:** inline
- **e2e test case:** —

## Implement packages

1. **Optional-anchor reparse** — the `T-102` parser fix · ticket: `T-102` · files:
   `lib/grammar.ml` (`shared_anchor`, `slot_anchor`), `lib/parse.ml` (`PSlot` walk), the unit
   parse suite, `test/protos/proscript-fn.prs`
   - [x] `run rk_K = 7` after `define A mxmax B = { A }` assigns 7 to `rk_target`; the test sits
     after a slot-led define
   - [x] unit tests: divergence and terminal-led `_opt`, anchor present (loosest) and absent
     (rule precedence)
   - [x] `dune test` green
2. **ProScript on core ops** — the rewrite of today's surface plus the line-bound literals ·
   tickets: `T-071`, `T-101` · files: `examples/proscript.prs`, `test/protos/notations.prs`
   - [x] every Behaviour-delta *Kept* item holds: all `test/protos/*.prs` and `examples/*.prs`
     green against the new source
   - [x] no `rule ebnf`, `{ }` block, `_is0`/`_less0`, `PLUS_M`-style type switch or per-char
     loop in the source
   - [x] the regex `"c'` line runs in the middle of `notations.prs`, every later `"` written
     plainly
3. **Loop forms and switch** — `for … of`, `for I in N`, `switch` · ticket: `T-049` · files:
   `examples/proscript.prs`, `test/protos/proscript-control.prs`
   - [x] each *New* item has a Protos test: indices, an empty list, N = 0, `break` inside each
     for form, switch first-match, else, no match without else, a multi-line chain
   - [x] `dune test` green
4. **Measure** — old against new, one session · ticket: `T-071` · files: `bench/bench.py`,
   `artefacts/docs-rewrite/perf-proscript.md`
   - [x] bench table old/new (load, bubblesort, quicksort, matrix_mul, parse), activations per
     bubblesort inner iteration, the perf-diagnosis Factor 1 price list re-measured

## Acceptance criteria

- [x] `dune test` green: 611+ unit tests and every `test/protos/` file
- [x] the Kept surface unchanged (the existing tests pass without edits beyond the two
  workarounds)
- [x] `for I of S`, `for I in N`, `switch … case … then … else` behave as the New items say
- [x] an unpaired `"` or `'` pairs with nothing on a later line; text after `_unload PROSCRIPT`
  lexes without ProScript's rules
- [x] `run K = 7` parses as an assignment with a slot-led `define` in force
- [x] measured: load and bubblesort n=200 old vs new in one session, recorded
  (`perf-proscript.md`: load 0.36 → 0.21 s, bubblesort n=200 0.90 → 0.41 s, 60.7 → 14.1
  activations per inner iteration)
