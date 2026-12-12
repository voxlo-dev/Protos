# Tutorial — Build a ProScript

Protos has no syntax of its own beyond a handful of `_` words. Every language you write in it is a
program that adds rules, one at a time, each usable the moment it exists. This tutorial builds such a
language: a small ProScript, step by step, in the REPL. Each step adds one piece, shows it running and
names the layer it stands on.

The steps together are [`examples/proscript-demo.prs`](../../../examples/proscript-demo.prs), in the same
order. The ProScript programs load, [`examples/proscript.prs`](../../../examples/proscript.prs), is the
full and faster version of the same idea; [Reference 4](../reference/4-proscript.md) documents it.
[Product docs](../index.md)

## 0 — The REPL and the kernel

Start the REPL from the repository root:

```text
dune exec bin/main.exe -- kernel/repl.prs
```

It runs on the prelude and coreutils ([Reference 1](../reference/1-prelude.md),
[Reference 2](../reference/2-coreutils.md)): every word starts with `_`, and each input echoes its value
after `=>`. A word is a key in one global dictionary:

```text
protos> _store greeting _word hello
=> hello
protos> _print greeting
hello
```

### Rules

A rule teaches the parser a new form. Everything in this tutorial is one, so this is the part worth
reading slowly:

```text
_set _rule PREC PATTERN MACRO
```

- **PATTERN** — what the form looks like: `_pattern ELEMENTS _end`. `_word x` is a terminal, the text
  `x` that must stand there; `_bind A` is a slot, an operand stored in the key `A` while the rule runs.
- **MACRO** — what the form does: `_macro … _end`, a body of tokens run when the form is read. It sees
  the slots as ordinary keys, and its last value is the form's value.
- **PREC** — how tightly the form holds its operands, an int: higher binds tighter.
- `_rule` builds the rule; `_set` activates it at once and files it in the current ruleset. From the
  next line on, the form parses.

```text
protos> _set _rule 60 _pattern _bind A _word plus _bind B _end _macro _add A B _end
=> rule@v197 led "plus"
protos> 1 plus 2
=> 3
```

The echo says `led`: a pattern that starts with a slot is an infix form, taking what stands left of
it. A pattern that starts with a terminal is a prefix form, a `nud`. Precedence decides who gets an
operand between two forms:

```text
protos> _set _rule 61 _pattern _bind A _word times _bind B _end _macro _mul A B _end
protos> 1 plus 2 times 3
=> 7
protos> _set _rule 50 _pattern _word twice _bind X _end _macro _add X X _end
protos> twice 1 plus 2
=> 6
```

`times` at 61 takes the `2` before `plus` at 60 can; `twice` at 50 holds the whole `1 plus 2`, which
binds tighter.

### Slots

`_bind` reads its operand through: the slot gets the operand's value. Other slots take something else,
and the language needs most of them:

| Slot | Gets | In ebnf (step 3) | Used for |
| --- | --- | --- | --- |
| `_bind A` | the operand's value | `A` | operands |
| `_bindtype _T_PLACE A` | the key itself, unread | `place A` | assignment, `++`, `for` |
| `_bindtype _T_MACRO A` | a value only if it is a macro | `macro A` | the bodies of `if`, `while` |
| `_binddefer A` | the operand unevaluated, as a macro | `defer A` | short-circuit `and`, loop conditions |
| `_bindbody A` | every unit up to the next terminal, as a macro | `body A` | `{ … }` blocks |
| `_bindraw A` | the operand evaluated, but a key stays a key | `raw A` | indexing `s[i]` |

```text
protos> _set _rule 50 _pattern _word inc _bindtype _T_PLACE K _end _macro _store _get K _add _get K 1 _end
protos> _store n 1
=> 1
protos> inc n
=> 2
protos> _set _rule 50 _pattern _word maybe _binddefer M _end _macro 0 _end
protos> maybe undefined_key
=> 0
```

`inc` gets the key `n` itself, so it can write it: `_get K` is the key K holds. `maybe` never runs its
operand, so the undefined key is no error.

The rules of this step are tries. From step 1 on, every rule typed is a line of the demo, in the
demo's order. The transcripts leave out the REPL's echo of a rule where it says nothing new.
[`_rule` and patterns](../reference/1-prelude.md#reading-forms) ·
[`_set`](../reference/2-coreutils.md#rulesets)

## 1 — Comments

`_comment OPEN CLOSE` makes the text from OPEN to CLOSE trivia: skipped wherever a token may start.
`EOL` as CLOSE ends it at the line end.

```text
protos> _comment _word /* _word */
protos> _comment _word // EOL
protos> _store x 4 /* the answer, roughly */
=> 4
protos> x // a line comment
=> 4
```

From here on the demo file can explain itself. [`_comment`](../reference/2-coreutils.md#comments-and-token-groups)

## 2 — Token groups

The kernel cuts tokens at blanks only, so `1+2` is one word. Two lexical rules change that: a run of
operator chars becomes one token, each punctuation char a token of its own. Under them a path like
`../kernel/ebnf.prs` would fall apart into tokens, so the paths the next step needs are stored first:

```text
protos> _store EBNF_PATH _word ebnf.prs
=> ebnf.prs
protos> _store NUMBERS_PATH _word numbers.prs
=> numbers.prs
protos> 1+2
! RunError: 1+2: undefined key (line 1 in <kernel\repl>)
protos> _tokengroup _word +-*/=<>!
protos> _tokensingle _word "()[]{},
protos> 1+2
! ParseError: trailing token "+" after expression unit (line 1 in <kernel\repl>)
```

Before the groups `1+2` is one word, a key that does not exist. After them it is three tokens, `1`,
`+` and `2` — the parser just has no rule for `+` yet; step 7 brings it.

A path is relative to the file that reads it: in the REPL that is `kernel/repl.prs`, in the demo
`examples/proscript-demo.prs`, which stores `_word ../kernel/ebnf.prs`.
[`_tokengroup`, `_tokensingle`](../reference/2-coreutils.md#comments-and-token-groups)

## 3 — Notations: EBNF and numbers

Two modules on coreutils do the heavy lifting here. Both are ordinary Protos files, loaded with
`_import`:

```text
protos> _import EBNF_PATH
=> ebnf.prs
protos> _import NUMBERS_PATH
=> numbers.prs
```

**ebnf** — EBNF (Extended Backus–Naur Form) is the usual notation for grammars: a sequence of terminals
and names, with `[ … ]` for an optional part, `{ … }` for a repetition and `|` for a choice. The module
adds one form, `ebnf … end`, that reads such a notation and yields the same pattern `_pattern … _end`
would build. A name is a `_bind` slot, `"x"` a terminal, and the other slots get a keyword in front,
as the slot table in step 0 shows. Each pair below is the same pattern, the one `inc` used in step 0
among them:

```text
_pattern _bind A _word * _bind B _end                ebnf A "*" B end
_pattern _word inc _bindtype _T_PLACE K _end         ebnf "inc" place K end
_pattern _word maybe _binddefer M _end               ebnf "maybe" defer M end
```

```text
protos> ebnf "inc" place K end
=> pattern = [ _word inc _bindtype 1 place@K ]
```

**numbers** — the kernel reads only `digit+` as a number. The module adds one lexical rule for the
other literals: hex `0xFF`, binary `0b1010`, `1_000`, and floats such as `3.14` or `1e-5`. It is imported
after the token groups, so its rule is the younger one and keeps the `.` of `3.14` from being cut off:

```text
protos> 1.5
=> 1.5
protos> 0xFF
=> 255
```

[ebnf](../reference/3-modules.md#ebnf) · [numbers](../reference/3-modules.md#numbers) ·
[`_import`](../reference/2-coreutils.md#modules)

## 4 — Strings

A lexical rule turns source text into a value before the parser sees it. ebnf's `_quote` builds one
that takes the text between two delimiters; the macro gets it as `TEXT`:

```text
protos> _set _lexrule _quote _word " _word " _macro TEXT _end
protos> _print "hello, world"
hello, world
```

The text is taken exactly, blanks included, and has no escapes.
[`_quote`](../reference/3-modules.md#_quote) ·
[lexical rules](../reference/1-prelude.md#pattern-elements-lexical-rules-parsing)

## 5 — `rule`: the language's own rule form

The first rule of the language is a rule for writing rules. It is still written in core, since
nothing else exists yet; the slots are ebnf names:

```text
protos> _set _rule 100 ebnf "rule" PATTERN "prec" PRECEDENCE "run" BODY end _macro
   ...>     _set _rule PRECEDENCE PATTERN BODY
   ...> _end
```

Every rule from here on is written with it, starting with the next one. [`rule`](../reference/4-proscript.md#rules-and-functions)

## 6 — Blocks and `run`

`{ … }` is a macro literal with its own scope: `body` takes every unit up to the `}`, `_scope` makes
locals declared inside end with the block. The rule's own body is still a raw `_macro`, since `{ }`
is what it defines. `run` executes a macro.

```text
protos> rule ebnf "{" body BODY "}" end prec 90 run _macro _scope BODY _end
protos> rule ebnf "run" MACRO end prec 95 run { _exec MACRO }
protos> run { _add 1 2 }
=> 3
```

## 7 — Arithmetic

Each operator is one led rule over its kernel op; `*` and `/` at 61 bind tighter than `+` and `-` at
60. `( … )` groups.

```text
protos> rule ebnf A "+" B end prec 60 run { _add A B }
protos> rule ebnf A "-" B end prec 60 run { _sub A B }
protos> rule ebnf A "*" B end prec 61 run { _mul A B }
protos> rule ebnf A "/" B end prec 61 run { _div A B }
protos> rule ebnf "(" X ")" end prec 90 run { X }
protos> (1 + 2) * 3 - 4 / 2
=> 7
protos> 1.5*2
=> 3.0
```

[arithmetic natives](../reference/1-prelude.md#arithmetic)

## 8 — Assignment, `local`, `++`, `print`

`=` takes its target as a `place`, the key itself, and writes it. Its slots start with `_`: a rule
that writes a caller's key must not have a slot of the same name. `local` declares a key in the
caller's scope, so its body is a raw `_macro` — a block would take the local with it when it ends.
`x++` is `inc` from step 0 in the language: it writes `x + 1` back and yields it.

```text
protos> rule ebnf place _TARGET "=" _VALUE end prec 10 run { _store _get _TARGET _VALUE }
protos> rule ebnf "local" place _NAME "=" _VALUE end prec 10 run _macro _local _get _NAME _VALUE _end
protos> rule ebnf place _NAME "++" end prec 91 run { _store _get _NAME (_get _NAME + 1) }
protos> rule ebnf "print" VALUE end prec 40 run { _print VALUE }
protos> x = 6
=> 6
protos> run {
   ...>     local y = 2
   ...>     print x * y
   ...> }
12
protos> y
! RunError: y: undefined key (line 1 in <kernel\repl>)
protos> x++
=> 7
```

## 9 — Truth, comparison, `if`

Truth is an int: 1 or 0. coreutils has `_eq` and `_not`; the kernel's `_sign` is -1, 0 or 1, which
is enough for the order. `if` takes its branches as `macro` slots — blocks — and leaves the choice to
`_if`.

```text
protos> true = 1
=> 1
protos> false = 0
=> 0
protos> rule ebnf A "==" B end prec 50 run { _eq A B }
protos> rule ebnf A "!=" B end prec 50 run { _not _eq A B }
protos> rule ebnf A "<" B end prec 50 run { _eq (_sign (B - A)) 1 }
protos> rule ebnf A ">" B end prec 50 run { _eq (_sign (A - B)) 1 }
protos> rule ebnf A "<=" B end prec 50 run { _not (A > B) }
protos> rule ebnf A ">=" B end prec 50 run { _not (A < B) }
protos> rule ebnf "if" COND "then" macro THEN end prec 100 run { _if COND THEN NIL }
protos> rule ebnf "if" COND "then" macro THEN "else" macro ELSE end prec 100 run { _if COND THEN ELSE }
protos> if x > 5 then { print "big" } else { print "small" }
big
```

`==` compares anything `_eq` does, lists and strings included.
[`_eq`, `_not`](../reference/2-coreutils.md#utilities) · [`_if`](../reference/1-prelude.md#control)

## 10 — `not`, `and`, `or`

`and` and `or` take their right operand as `defer`: it runs only when it decides the result. `not not`
turns any value into 1 or 0.

```text
protos> rule ebnf "not" VALUE end prec 32 run { _not VALUE }
protos> rule ebnf A "and" defer B end prec 31 run { if A then { not not run B } else { false } }
protos> rule ebnf A "or" defer B end prec 30 run { if A then { true } else { not not run B } }
protos> print 1 < 2 or undefined_key
1
```

## 11 — `while`

The condition is deferred, so it runs again before each turn; the kernel's `_while` loops while a key
is not 0.

```text
protos> rule ebnf "while" defer COND "do" macro BODY end prec 100 run {
   ...>     local GO = run COND
   ...>     _while GO {
   ...>         run BODY
   ...>         GO = run COND
   ...>     }
   ...> }
protos> n = 3
=> 3
protos> while n > 0 do {
   ...>     print n
   ...>     n = n - 1
   ...> }
3
2
1
```

[`_while`](../reference/1-prelude.md#control)

## 12 — Lists

`collect` appends every match to a list: the items of `[a, b, c]`. Indexing takes its sequence as
`raw`, so it binds the key before it rather than the whole expression.

```text
protos> rule ebnf "[" [ collect ITEMS { "," collect ITEMS } ] "]" end prec 90 run { ITEMS }
protos> rule ebnf raw SEQ "[" INDEX "]" end prec 92 run { _nth SEQ INDEX }
protos> rule ebnf "lengthof" SEQ end prec 85 run { _len SEQ }
protos> xs = [1, 2, 3]
=> seq(nil) = [ 1 2 3 ]
protos> xs[1]
=> 2
protos> lengthof xs
=> 3
```

[sequence natives](../reference/1-prelude.md#sequences-and-values)

## 13 — `for … in`

`for` is written in the language itself now: a `while` over the indices, storing each element in the
caller's key before the body runs.

```text
protos> rule ebnf "for" place _NAME "in" _SEQ "do" macro _BODY end prec 100 run {
   ...>     local _INDEX = 0
   ...>     while _INDEX < lengthof _SEQ do {
   ...>         _store _get _NAME (_SEQ[_INDEX])
   ...>         run _BODY
   ...>         _INDEX++
   ...>     }
   ...>     _SEQ
   ...> }
protos> for v in xs do { print v * 10 }
10
20
30
=> seq(nil) = [ 1 2 3 ]
```

## 14 — `until`

A range is a list, built by a `while`. At 55 it binds looser than arithmetic, so `0 until n - 1` ends
before `n - 1`.

```text
protos> rule ebnf START "until" LIMIT end prec 55 run {
   ...>     local RANGE = []
   ...>     local AT = START
   ...>     while AT < LIMIT do {
   ...>         RANGE = _append RANGE AT
   ...>         AT++
   ...>     }
   ...>     RANGE
   ...> }
protos> 0 until 4
=> seq(nil) = [ 0 1 2 3 ]
```

## 15 — Functions: `define` and `run`

`define double N = { … }` builds a rule from the text before `=`: an UPPERCASE word is a slot, any
other a terminal, and the rule is led by `run`, so a call reads `run double 21`. In ebnf, `cap SHAPE`
captures the text its element matched and `{ not "=" }` takes every token up to the `=`; the body is a
raw `_macro`, so `_set` installs the call rule where `define` is written. The work is ProScript, written
with everything above.

```text
protos> SPACE = _SPACE[0]
=>  
protos> CODE_A = _int ("A"[0])
=> 65
protos> CODE_Z = _int ("Z"[0])
=> 90
protos> DEFINE_M = {
   ...>     local ELEMENTS = ["run"]
   ...>     local WORD = EMPTY_STRING
   ...>     for CHAR in _cat SHAPE _SPACE do {
   ...>         if CHAR != SPACE then {
   ...>             WORD = _append WORD CHAR
   ...>         } else {
   ...>             if lengthof WORD > 0 then {
   ...>                 local CODE = _int (WORD[0])
   ...>                 if CODE >= CODE_A and CODE <= CODE_Z then {
   ...>                     ELEMENTS = _append ELEMENTS (_bind _get WORD)
   ...>                 } else {
   ...>                     ELEMENTS = _append ELEMENTS WORD
   ...>                 }
   ...>                 WORD = EMPTY_STRING
   ...>             }
   ...>         }
   ...>     }
   ...>     _rule 95 _pattern ELEMENTS _end BODY
   ...> }
=> macro#439 cap=v396
protos> rule ebnf "define" cap SHAPE { not "=" } "=" "{" body BODY "}" end prec 100 run _macro
   ...>     _set _exec DEFINE_M
   ...> _end
protos> define double N = { N * 2 }
protos> run double 21
=> 42
protos> define fact N = {
   ...>     if N < 2 then { 1 } else { N * run fact (N - 1) }
   ...> }
protos> run fact 5
=> 120
```

A function's body sees its own rule, so it may recurse. An argument with an operator needs parentheses:
the call is a prefix form at 95, tighter than `-`.
[`define`](../reference/4-proscript.md#rules-and-functions) ·
[`cap`, `not`](../reference/3-modules.md#ebnf)

## 16 — The whole demo

That is all of [`examples/proscript-demo.prs`](../../../examples/proscript-demo.prs). A program loads it
the way it loads the full ProScript — coreutils first, then the file as a module, the path relative
to the program (here one in a folder next to `examples/`):

```text
_coreutils
_import _word ../examples/proscript-demo.prs

define A max B = {
    if A > B then { A } else { B }
}
total = 0
for i in 1 until 5 do {
    total = total + run i max 3
}
print total
```

```text
13
```

In a fresh REPL the same line loads it: `_import _word ../examples/proscript-demo.prs`.

**What the demo leaves out.** The full [`examples/proscript.prs`](../../../examples/proscript.prs) adds,
among others: `;` between statements, `break` and `return`, `try`/`catch`, `+=` and the other compound
assignments, `switch`, `for … of` and counting `for`, `until … step`, char literals and escapes, and `+` on
sequences. It is also written for speed: most of its
rules are single core expressions rather than ProScript. And the demo has limits it does not hide: the
key `for` writes stays after the loop, and `define` cuts its shape at blanks only, so `A max B` works
but `A max(B)` does not. [Reference 4 — ProScript](../reference/4-proscript.md) documents the full
language.
