# Spec — Functions as mixfix rules

Date: 2026-10-17 · Status: done · Tickets: `T-032`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`.

## Goal / problem

ProScript has no functions. A recursive computation needs a hand-written rule plus a stored body
macro (the trampoline in `corpus/recursion`). ADR 0103 makes a function a rule, and ADR 0106 fixes
the surface: `define <mixfix pattern> = { <body> }`, called through `run`. The body has to be
parsed after its rule is installed, so it can call itself. ADR 0107 lets `_quote` take in a raw
`{ … }` body with blocks inside it.

## Scope

- **In:** nesting `_quote` (core), `define` and `declare` in `examples/proscript.prs`, getters
  (a pattern without parameters), mutual recursion through `declare`, `examples/fakultaet.prs`
  on functions, corpus cases.
- **Out:** lambdas and functions as values (`T-050`), early return (`T-017`), definitions without a
  keyword (ADR 0106), lazy body parsing (`T-004`/`T-051`). Docs (`docs/proscript.md` functions
  section, konzept §3.4a, §5.4) go to `close-sprint`'s batch, like the rest of this sprint's docs.

## Approach

**Core: `_quote` nests (ADR 0107).** `Parse.quote_literal` keeps a depth counter when
`opening <> closing` and `closing` is not the line end. Every inner token equal to `opening`
raises the depth, and a `closing` at depth > 0 lowers it and stays in the text. The scan ends at
a `closing` at depth 0. Equal delimiters and line-end closers keep today's first-close scan.
Content reconstruction (Σ sep ^ raw, `trim_one`) is unchanged. No new op, no new pattern
element, no `Oracle` change.

**ProScript: `define`.** One rule, two quotes:

```
rule ebnf quote " define " DPAT " = " quote " { " DBODY " } " end
prec 100 run DEFINE_M
```

`DEFINE_M` builds source text and drives it with `_exec`, the way `ebnf.prs` builds its scope:

```
_register _rule 95 ebnf " run " " fac " N end _macro _exec FN_fac_N _end
FN_fac_N = { <DBODY> }
```

1. Split `DPAT` on whitespace and skip empty words.
2. A word whose first character is `A`–`Z` is a parameter and goes in as a bare slot name. Any
   other word is a terminal and goes in quoted (`" fac "`).
3. The body key is `FN_` plus all words joined by `_` (`FN_A_max_B`).
4. The rule line is driven first and the `FN_…` line second, so the body parses under a grammar
   that already has the function's rule. That is what makes recursion work.

A driven string runs as a nested top level (env `[]`), so the `FN_…` key always lands in the
dict, wherever `define` is called. The trampoline `_exec FN_…` runs the stored body dynamically
(ADR 0104), so it sees the rule activation's slots innermost-out. `{ }` makes the body a scope
(ADR 0102), so `local` works in it.

**`declare <pattern>`** drives only the rule line. A later `define` of the same pattern installs
a new rule of the same shape, which shadows the declared one (ADR 0093), and sets the same `FN_…`
key. A body parsed against the declared rule calls through that key, so it reaches the real body.
That gives mutual recursion. `declare` is its own head: a second `quote " define " …` with a
different closer would collide in the rule group.

**Where it sits.** At the end of `proscript.prs`, before `UNLOAD_PROSCRIPT`: `DEFINE_M` uses `+` on
strings, `for` and comparisons, and generated rules go through `_register`, so unloading removes
them.

The Approach was prototyped by hand with driven text (`fac`, `max`, two calls, isolation of an
outer `N`). Two quotes in one pattern were checked too.

## Behaviour delta

Against the sprint's Behaviour context:

- **`_quote` nests** when its delimiters differ and the closer is not the line end. `/* … */`
  comments nest. A lone `/*` inside a block comment needs its own `*/`.
- **`define <pattern> = { <body> }`** installs a function. Words starting with `A`–`Z` are
  parameters, all others are terminals. `=` cannot be a terminal of a function pattern.
- **`run <pattern instance>`** calls it. Every function is a nud in `run`'s rule group (prec 95),
  next to `run M`. A function name is a terminal only after `run`, so it stays usable as a key.
- **A pattern needs at least one terminal.** `define A B = { … }` fails with an error and does
  not install anything: two slot-led rests would shadow `run M`.
- **A getter** is a pattern without parameters: `define answer = { 42 }`, called with
  `run answer`.
- **The body is parsed at `define` time**, after the function's own rule exists. It can call
  itself and any function defined or declared before it. A call to a function that was neither
  defined nor declared is a ParseError at `define`.
- **`declare <pattern>`** installs the call syntax without a body. Calling it before the
  matching `define` is a RunError (undefined `FN_…` key).
- **The last slot of a call parses at `loosest`.** An operand that is a call therefore needs
  parentheses: `( run fib ( N - 1 ) ) + ( run fib ( N - 2 ) )`. A slot-led call cannot take a
  call as its first argument without parentheses (ADR 0106).
- **A terminal that is also a led is swallowed by the slot before it** (`T-048`): `define clamp X
  between LO and HI` reads `LO and HI` as one argument. A function pattern uses terminals that are
  not operators (`from … to`).
- **A body that fails to parse** is a ParseError located in the driven text (`<_exec FN_TEXT>`),
  not at the `define` line. The call syntax is installed by then, so a later call is a RunError
  on the missing `FN_…` key.
- **Body scope is dynamic** (ADR 0101/0102). A body reads its caller's locals, and an undeclared
  write goes outward. A body keeps its own state in `local`.

## Components

- **`lib/parse.ml` `quote_literal`**: the nesting scan above. Signature unchanged.
- **`examples/proscript.prs`**:
  - `DEFINE_M` with its helpers (word split, uppercase test, text assembly);
  - the `define` rule;
  - the `declare` rule with its macro, sharing the rule-line builder with `DEFINE_M` (one helper,
    not two copies).

  The uppercase test compares `_int` codepoints, because char subtraction below zero is a
  RunError (ADR 0091).
- **`examples/fakultaet.prs`**: the postfix `!` as a recursive function, `define N ! = { … }`,
  called as `run 5 !`.
- **Corpus**: new cases below. `word-selfload` and `quote-proscript` echo the prelude and need a
  bless.

## Strategy

- **Testing:** light-tdd · **e2e:** no
- **Test scope:**
  - `quote_literal`'s nesting in the existing `test/test_quote.ml`: nested pair, equal
    delimiters unchanged, line-end closer unchanged with an inner opener, an unterminated nested
    quote is a ParseError.
  - `define`/`declare` as corpus cases, each `in.src` loading ProScript and with a hand-written
    `out.trace`:
    - `fn-factorial`: 0, 1, 5 → 1 1 120
    - `fn-fibonacci`: fib 10 → 55, double self-call in parentheses
    - `fn-two-calls`: `( run f 2 ) + ( run f 3 )`
    - `fn-mixfix`: `max` slot-led beside a prefix function, `clamp X between LO and HI`,
      `run ( run fac 3 ) max 5`, `run M` still works, a function name used as a key
    - `fn-getter`
    - `fn-declare`: mutual `iseven`/`isodd`
    - `fn-local`: an outer `N` and a body `local` stay apart
    - `fn-no-terminal`: negative case, `out.error`
    - `quote-nested-comment`: a nested `/* … */` and code after it running
- **Smoke script:** —
- **Delegation:** inline

## Implement packages

1. **Contract & tests**: the tests above, no implementation · ticket: `T-032` · files:
   `test/test_quote.ml`, `corpus/fn-*/`, `corpus/quote-nested-comment/`
   - [x] New `test_quote.ml` cases compile and fail only on nesting (first-close scan). The
     equal-delimiter and line-end cases pass already.
   - [x] Every new corpus case has `in.src`, a hand-written `out.trace` (or `out.error`), and a
     `notes` line. They fail on missing `define`/nesting, not on a typo. `out.dict` is left for
     the bless in package 3.
   - [x] The 86 existing corpus cases and the 248 unit tests are still green.
2. **Nesting `_quote`**: ADR 0107 in `quote_literal` · ticket: `T-032` · files: `lib/parse.ml`
   - [x] The new `test_quote.ml` cases are green. `quote-nested-comment` is green after a bless
     of its `out.dict`.
   - [x] All 86 existing corpus cases are green without a bless, so the quote change moves no
     existing output.
3. **`define` / `declare`** in ProScript, `fakultaet.prs` on functions · ticket: `T-032` · files:
   `examples/proscript.prs`, `examples/fakultaet.prs`, `corpus/`
   - [x] Every `fn-*` case is green. The `out.dict` bless passes both checks in `docs/dev.md`
     (no file changed class, `out.trace` moved only where the case is new).
   - [x] `examples/fakultaet.prs` prints the same results as before and uses `define`.
   - [x] `UNLOAD_PROSCRIPT` removes function rules (`proscript-unload` stays green).
   - [x] `brainfck.prs` and `bubblesort.prs` still run.

## Acceptance criteria

- [x] A recursive factorial and a recursive Fibonacci return the right values without a rescue
  key. The `FN_…` key holds code, not state.
- [x] `( run f 2 ) + ( run f 3 )` does not interfere.
- [x] A slot-led function (`run 3 max 7`) works beside a prefix one, and `run M` keeps working.
- [x] Mutual recursion works through `declare`. Calling a function defined later without a
  `declare` is a ParseError at `define` (the stated limit).
- [x] A getter works.
- [x] Nested block comments work, and every existing quote scans as before.
- [x] `dune test`: unit suite and corpus all green.
