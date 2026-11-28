# Behaviour — ProScript

`examples/proscript.prs`, the surface language: assignment, arithmetic, comparison, blocks, control,
functions, lists and literals, every form a rule over the kernel. It is no part of the interpreter: a
program loads it itself. Index: [`behaviour.md`](../behaviour.md).

## Loading

- A program loads ProScript with `_coreutils` and `_import _word proscript.prs` (the path relative to the
  program); the import yields the handle `"proscript.prs"`. `PROSCRIPT = _eval _read P P` loads it as a
  driven text and yields the same handle.
- ProScript loads ebnf, regex and numbers itself; they stay loaded.
- `_unload PROSCRIPT` (the handle) takes back every rule ProScript filed. Rules a program builds with
  `rule … run …` are filed in the program's current ruleset and functions built with `define` in none,
  so both stay.
- ProScript's own internal keys are UPPERCASE; a rule that writes a key its caller names keeps its own
  keys `_`-prefixed.

## Lexing

- Operator chars `+-*/=%&|<>!^~` run together into one token; punctuation `"'.()[]{},;:` stands alone.
  So `abc+d`, `f(x)`, `ARR[CUR] = 1` lex without blanks, and `+=` or `<=` is one token.
- `/* … */` (to the first `*/`) and `// …` (to the line end) are trivia, wherever a token may start.
- `"text"` is a string, `'c'` a char; both close on their own line, and a quote without a partner on its
  line starts no literal and chunks as a plain token.
- In `"…"` and `'…'` the escapes `\n \t \r \0 \\ \" \'` stand for line feed, tab, carriage return, NUL,
  backslash and the quotes; an escaped quote does not close the literal; an unknown escape is a RunError
  when the literal is read. Without an escape the text is taken exactly, blanks at its ends included.
- `"""text"""` is verbatim and may span lines; it closes at the next `"""`.
- Number literals are those of the [numbers](notations.md#numbers) module; a negative number is the
  unary `-` on a literal.

## Precedence

| Prec | Forms | Assoc |
| --- | --- | --- |
| 100 | `rule`, `define`, `if`, `while`, `for`, `switch`, `try` | — |
| 95 | `run`, `delete`, `import`, `input`, `break`, bare `return`, the `define` call `run PATTERN` | — |
| 92 | `S[I]` | — |
| 91 | `++X` `--X` `X++` `X--` | — |
| 90 | `{ … }`, `( X )`, `[ … ]` | — |
| 85 | `readfile`, `typeof`, `tochar`, `toint`, `tofloat`, `lengthof` | — |
| 81 | unary `~` | — |
| 80 | unary `-` | — |
| 73 | `<<` `>>` | left |
| 72 | `&` | left |
| 71 | `^` | left |
| 70 | `\|` | left |
| 61 | `*` `/` `%` | left |
| 60 | `+` `-` | left |
| 55 | `until`, `until … step` | left |
| 50 | `==` `!=` `<` `>=` `<=` `>` | left |
| 40 | `print`, `writefile … to`, `throw`, `return V` | — |
| 32 | `not` | — |
| 31 | `and` | left |
| 30 | `or` | left |
| 10 | `=`, `local`, `+= -= *= /= %= &= \|= ^=` | right |
| 0 | `;` | right |

- An assignment inside `print` needs brackets: `print (d[0] = 5)`.
- `until` sits below `+ -` and above the comparisons: `0 until n - 1` ends at `n - 1`, `i + 1 until n`
  starts at `i + 1`.

## Statements and values

- `{ … }` is a macro literal with its own scope, one statement per line; it runs where a form runs it
  (`run`, `if`, a loop, a function).
- `run M` runs the macro M, or the macro a key holds.
- `A ; B` runs A, then B, and yields B; a trailing `;` is allowed.
- `X = V` writes V through the place X and yields V; `a = b = 5` chains.
- `local X` and `local X = V` declare X in the caller's innermost scope, NIL without `=`; V is evaluated
  first, so `local X = X + 1` reads the outer X.
- `delete X` removes X and yields its old value.
- `import P` imports the module P into the caller's scope and yields its handle.
- `true` and `false` are the keys 1 and 0.

## Places

- Every writer — `=`, the compound assignments, `++`/`--`, `local`, `delete` and the loop variable of
  `for` — takes its target as a place; `S[I]` takes its sequence raw and yields the element's place.
- So `S[I] = V`, `m[i][j] = v`, `a[i] += v` and `a[i]++` write the element, with no setter of their own.
- `++X`/`--X` write back and yield the new value, `X++`/`X--` the old one.

## IO and conversion

- `print V` prints V as coreutils' `_print` does — its text and a line break — and yields V.
- `input` reads one line of stdin as a string; `readfile P` a file's text; `writefile T to P` writes T and
  yields it.
- `typeof V` is the type id; `tochar V` the char of a code or one-char string.
- `toint V` and `tofloat V` convert a number, or read a text with an optional sign and blanks at its ends
  (`toint "-42"`, `tofloat " 1.5 "`); a text that is no number, or for `toint` no int, is a RunError.

## Arithmetic and logic

- `+ - * / % | ^ & << >>`, unary `-` and `~` are the kernel's arithmetic, with its result-form rule.
- `S + V` appends V to the sequence S; `S + T` concatenates two sequences. `+=` keeps that dispatch.
- Comparisons yield 1 or 0. A char on the left compares by its code. `==` and `!=` compare two sequences
  element by element; a sequence against a scalar is unequal.
- `not V` is 1 when V is 0, else 0.
- `and` and `or` short-circuit — the right operand runs only when it decides — and yield 1 or 0.

## Control

- `if C then B` and `if C then B else B2` run B when C is non-zero, else B2; the branches are macros
  (`{ … }`); the taken branch's value is the result, NIL without `else`.
- `while C do B` evaluates C before every iteration and runs B while it is non-zero.
- `for X in S do B` runs B once per element of S, stored in X; yields S.
- `for I of S do B` runs B once per index `0 … lengthof S − 1`; yields S.
- `for I in N do B` with an int N counts I through `0 … N − 1`, nothing for N ≤ 0; yields N.
- The loop variable is declared in the caller's scope.
- `break` leaves the innermost `while` or `for`, which then yields 0; outside a loop it is a RunError.
- `switch V case A then B1 case C then B2 … else BE` evaluates the case values in order up to the first
  one `==` V and runs its body, which is the result; no match runs BE, or yields NIL without `else`. The
  cases chain on one line or on the closing `}` lines, like `} else {`; a list is a case value too.
- `A until B` is the list `A, A + 1, …` below B; `A until B step S` steps by S, counting down for a
  negative S; a step of 0 is a RunError.

## Errors

- `throw V` throws V to `ERROR`.
- `try B catch E H` runs B and yields its value; when B throws to `ERROR` — a kernel error is its
  `[KIND, MESSAGE, WHERE]` triple — E is set to the thrown value and H runs, its value the result. E is
  declared in the caller's scope.

## Lists

- `[a, b, …]` is a list, `[]` the empty one; lists nest.
- `lengthof S` is the length, `S[I]` element I.

## Rules and functions

- `rule PATTERN prec P run BODY` and `rule PATTERN prec P assoc right run BODY` build and activate a rule in
  the caller's scope, filed in the current ruleset.
- `define PATTERN = { BODY }` builds a function: a nud rule led by `run`, at 95, whose UPPERCASE-initial
  words are its parameters (slots) and whose other words are terminals. The pattern runs up to the first
  `=` and needs at least one terminal.
  The pattern is cut into tokens as a call is chunked, so `define X plus(Y) = …` and `define a<b = …` are
  callable; a parameter glued to punctuation becomes terminal, slot, terminal.
- `define` activates the rule in the caller's scope and yields it; it stores no key.
- A call is `run PATTERN-INSTANCE`, e.g. `run 3 max 7`.
- The body sees the grammar of the `define` line plus its own rule, so it may call itself. Mutual
  recursion goes through stored blocks (`A_M = { … run B_M … }`), since `run KEY` reads the key at the
  call.
- `return V` leaves the innermost function with V, bare `return` with NIL; outside a function it is a
  RunError. A block another function runs returns from its own.
- A `define` inside a function body is a local helper: the following lines of the body call it, it may
  recurse, and it ends with the activation that defined it. A recursive outer function shadows its helper
  on each level.
