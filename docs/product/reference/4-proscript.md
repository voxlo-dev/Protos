# Reference 4 — ProScript

`examples/proscript.prs`, the surface language: assignment, arithmetic, comparison, blocks, control,
functions, lists and literals, every form a rule over the layers below. It is a program, not part of the
interpreter. [Product docs](../index.md) · previous: [3 — notation modules](3-modules.md).

**Loading:** coreutils, then ProScript as a module, the path relative to the program — the examples are
written for a program at the repository root:

```text
_coreutils
_import _word examples/proscript.prs
```

- The import yields the handle `proscript.prs`. `_eval _read P P` with P the path loads it as driven text
  and yields the same handle.
- ProScript imports ebnf, regex and numbers ([page 3](3-modules.md)) itself; they stay loaded.
- `_unload "proscript.prs"` takes back every rule ProScript filed. Rules a program builds with `rule` and
  functions built with `define` are filed in the program's current ruleset, so both stay.
- Every word below the language starts with `_` and stays usable under ProScript: `_print`, `_list`,
  `_each`, …

```protos
_unload "proscript.prs"
_print _word unloaded
```

```output
unloaded
```

## Lexing

- Operator chars `+-*/=%&|<>!^~` run together into one token; punctuation `"'.()[]{},;:` stands alone.
  So `abc+d`, `f(x)` and `s[i]=1` need no blanks, and `+=` or `<=` is one token — `a=-1` is `a`, `=-`, `1`.
- `/* … */` (up to the first `*/`) and `// …` (to the line end) are comments.
- Number literals are those of the [numbers](3-modules.md#numbers) module; a negative number is unary `-`
  on a literal.

| Literal | Value |
| --- | --- |
| `"text"` | a string; closes on its own line |
| `'c'` | a char |
| `"""text"""` | a string taken verbatim, line breaks included |

- In `"…"` and `'…'` the escapes `\n` `\t` `\r` `\0` `\\` `\"` `\'` stand for line feed, tab, carriage
  return, NUL, backslash and the quotes; an unknown escape is a RunError when the literal is read. Without
  an escape the text is taken exactly, blanks at its ends included.
- A quote without a partner on its line starts no literal.

```protos
/* a block comment */ x = 1 // a line comment
print "tab:\tend"
print 'x'
print """two
lines"""
print lengthof "a\\b"
```

```output
tab:	end
x
two
lines
3
```

## Precedence

Higher binds tighter.

| Prec | Forms | Assoc |
| --- | --- | --- |
| 100 | `rule` (and `rule token`/`split`/`skip`), `ruleset … with`, `define`, `if`, `while`, `for`, `switch`, `try` | — |
| 96 | `F(…)`, `F(…) { … }`, `F { … }`, `fun (…) { … }`, `fun X { … }`, `( X )`, `S[I]` | left |
| 95 | `run`, `run … with (…)`, `delete`, `import`, `input`, `break`, `continue`, bare `return`, `activate`, `deactivate`, a `define` call | — |
| 91 | `++X` `--X` `X++` `X--` | — |
| 90 | `{ … }`, `[ … ]` | — |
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
| 10 | `=`, `local`, `+=` `-=` `*=` `/=` `%=` `&=` `\|=` `^=` | right |
| 0 | `;` | right |

- `print` binds tighter than `not`, `and`, `or` and `=`: these need brackets inside it, `print (a or b)`,
  `print (d = 5)`.
- A `define` call's operand binds at 95: `run fact (n - 1)`, not `run fact n - 1`.
- A call `F(…)` binds at 96, tighter than every keyword form: `run g to f(1)` takes the call into its
  last slot.

## Statements and values

| Form | Yields |
| --- | --- |
| `{ BODY }` | a macro with its own scope, one statement per line; it runs where a form runs it |
| `( X )` | X; brackets one expression, a bracketed place stays a place |
| `run M` | M's result: `M()`, M a block, a lambda or a native, or a key holding one; `run NIL` is a RunError |
| `A ; B` | B, after running A; a trailing `;` is allowed |
| `X = V` | V, written to the place X; `a = b = 5` chains |
| `local X`, `local X = V` | V (nil without `=`), declared in the caller's innermost scope; V is evaluated first |
| `delete X` | X's old value; X is removed |
| `import P` | the handle of module P, imported for the caller |
| `true`, `false` | the keys 1 and 0 |

```protos
m = { 40 + 2 }
print run m
a = b = 2
print a + b
y = (1 ; 2)
print y
local z = 3
print delete z
print true
print import "kernel/regex.prs"
```

```output
42
4
2
3
1
regex.prs
```

## Places

- Every writer — `=`, the compound assignments, `++`/`--`, `local`, `delete` and a `for` variable —
  takes its target as a place. `S[I]` yields the element's place, so `S[I] = V`, `m[i][j] = v`,
  `a[i] += v` and `a[i]++` write the element.
- `++X` and `--X` write back and yield the new value; `X++` and `X--` the old one.

```protos
s = [1, 2, 3]
s[0] = 9
s[1] += 5
print s
n = 1
print ++n
print n++
print n
```

```output
seq(nil) = [ 9 7 3 ]
2
2
3
```

## Arithmetic and logic

| Form | Yields |
| --- | --- |
| `A + B` `A - B` `A * B` `A / B` `A % B` | the kernel's arithmetic: float is contagious, else the left operand decides int or char |
| `A \| B` `A ^ B` `A & B` `A << B` `A >> B` | or, xor, and, shifts (`>>` arithmetic) |
| `-X`, `~X` | negation, bitwise not |
| `S + V`, `S + T` | V appended to the sequence S; two sequences concatenated |
| `( X )` | X |
| `A == B` `A != B` `A < B` `A >= B` `A <= B` `A > B` | 1 or 0; a char on the left compares by its code; `==` and `!=` compare sequences element by element, a sequence against a scalar is unequal |
| `not V` | 1 when V is 0, else 0 |
| `A and B`, `A or B` | 1 or 0; B runs only when it decides |
| `X += V` `-=` `*=` `/=` `%=` `&=` `\|=` `^=` | the new value of X; `+=` appends to a sequence like `+` |

```protos
print (1 + 2) * 3
print 7 % 3
print -16 >> 2
print 6 ^ 3
print ~0
print [1, 2] + 3
print "ab" + "cd"
print [1, 2] == [1, 2]
print 'a' < 'b'
print (1 + 2 * 3 == 7 and not 0)
print (0 or 1)
k = 10
k *= 2
print k
```

```output
9
1
-4
5
-1
seq(nil) = [ 1 2 3 ]
abcd
1
1
1
1
20
```

## Control

| Form | Yields |
| --- | --- |
| `if C then B` | B's result when C ≠ 0, else nil |
| `if C then B else B2` | B's or B2's result |
| `while C do B` | 1; evaluates C before every iteration, runs B while it is non-zero |
| `for X in S do B` | 1; B runs once per element of S, stored in X |
| `for I of S do B` | 1; B runs once per index `0 … lengthof S − 1` |
| `for I in N do B` | 1; I counts `0 … N − 1`, nothing for N ≤ 0 |
| `break` | leaves the innermost `while` or `for`, which then yields 0 instead of 1 |
| `continue` | ends the innermost loop's round and goes on with the next; `while` tests C again |
| `switch V case A then B … else BE` | the body of the first case whose value `==` V; else BE's result, nil without `else` |
| `A until B` | the list `A, A + 1, …` below B |
| `A until B step S` | the list from A by S, counting down for a negative S; S = 0 is a RunError |

- B, B2 and the case bodies are blocks `{ … }`. A loop variable is declared in the caller's scope.
- `break` and `continue` outside a loop are RunErrors.
- The `switch` cases chain on one line or across the closing `}` lines, as `} else {` does. A case value
  may be a list.

```protos
x = 1
print if x > 0 then { "pos" } else { "neg" }
i = 0
while i < 3 do { i = i + 1 }
print i
for e in [10, 20] do { print e }
for j of "ab" do { print j }
for c in 2 do { print c }
```

```output
pos
3
10
20
0
1
0
1
```

```protos
i = 0
print while true do {
    i++
    if i == 2 then { break }
}
print i
```

```output
0
2
```

```protos
switch 2 case 1 then { print "one" } case 2 then { print "two" } else { print "other" }
r = switch [1] case [1] then { "list" }
print r
print 0 until 3
print 10 until 0 step -3
```

```output
two
list
seq(nil) = [ 0 1 2 ]
seq(nil) = [ 10 7 4 1 ]
```

## Errors

| Form | Yields |
| --- | --- |
| `throw V` | — throws V to `ERROR` |
| `try B catch E H` | B's result; when B throws to `ERROR`, H's result, with E set to the thrown value |

- A kernel error arrives as its triple `[KIND, MESSAGE, WHERE]`. E is declared in the caller's scope.

```protos
print try { throw "boom" } catch err { "caught " + err }
print try { 1 / 0 } catch err { err[0] }
print try { 5 } catch err { 0 }
```

```output
caught boom
RunError
5
```

## Lists

| Form | Yields |
| --- | --- |
| `[A, B, …]`, `[]` | a list; lists nest; it may span lines and end in a comma, as may `F(…)` and `fun (…)` |
| `lengthof S` | the length of S |
| `S[I]` | element I, counting from 0 |

```protos
s = [1, [2, 3]]
print s
print lengthof s
print s[1][0]
print []
```

```output
seq(nil) = [ 1 [ 2 3 ] ]
2
2
seq(nil) = [  ]
```

## IO and conversion

| Form | Yields |
| --- | --- |
| `print V` | V; prints its text and a line break; a lambda prints as `lambda(A, B)` |
| `input` | the next line of stdin, a string |
| `readfile P` | the text of the file P |
| `writefile T to P` | T, written as the whole file P |
| `typeof V` | the type id ([page 0](0-kernel-natives.md#__typeof__--type-id)) |
| `tochar V` | the char of a code or of a one-char string |
| `toint V` | V as an int: a number truncated, or a text with an optional sign and blanks at its ends |
| `tofloat V` | V as a float, from a number or a text |

- A text that is no number, or for `toint` no int, is a RunError. The example runs with `hello` on stdin.

```protos
writefile "hi" to "out.txt"
print readfile "out.txt"
print input
print typeof "hi"
print tochar 65
print toint "-42"
print toint 3.9
print tofloat " 1.5 "
```

```output
hi
hello
23
A
-42
3
1.5
```

## Lambdas and calls

| Form | Yields |
| --- | --- |
| `fun (A, B) { BODY }` | a lambda over the parameters A, B, …; `fun () { … }` takes none |
| `fun X { BODY }` | a lambda over the one parameter X |
| `F(A, B)`, `F()` | F applied to the arguments: F a lambda, a block or a native |
| `F(A) { … }`, `F { … }` | the block passed as one more, last argument |
| `run F with (A, B)` | `F(A, B)`, the call spelt in words |

- Parameters are bare names. BODY runs in its own scope, and `return V` leaves the lambda. `fun` is a
  reserved word.
- A lambda captures the environment it is made in: it reads and writes the locals and parameters around
  it, also after the function that made them has returned.
- A block is a function without parameters: `M()` runs it. Calls chain: `F(1)(2)`.
- A lambda held in a variable is a function: `add = fun (a, b) { a + b }`. It fits a `define` slot, so a
  `define` can take code: `define each S do F = { for E in S do { F(E) } }`.
- `typeof` of a lambda is 10.

```protos
add = fun (a, b) { a + b }
print add(40, 2)
define make adder N = { fun x { x + N } }
inc = run make adder 1
print inc(41)
print run add with (1, 2)
define each S do F = { for E in S do { F(E) } }
run each [1, 2] do fun x { print x * 10 }
twice = fun (f) { f(); f() }
twice { print "hi" }
```

```output
42
42
3
10
20
hi
hi
```

## Rules and functions

| Form | Yields |
| --- | --- |
| `rule PATTERN prec P run BODY` | the rule, built and filed in the current ruleset, active in the caller's scope when that ruleset is on |
| `rule PATTERN prec P assoc right run BODY` | the same, right-associative |
| `rule token P`, `rule token P run { … }` | a token rule: text P matches is one token; the block, if any, turns its text into a value |
| `rule split P`, `rule split P run { … }` | a token rule that also cuts every run of text where P matches |
| `rule skip P` | trivia: text P matches is dropped, like a comment |
| `ruleset NAME with { … }` | the rules of NAME, a grammar value; the block runs with NAME as the current ruleset, created off if missing |
| `activate H`, `deactivate H` | turns the ruleset H on or off |
| `define SHAPE = { BODY }` | the function's rule, activated in the caller's scope |
| `run SHAPE-INSTANCE` | the function's result |
| `return V`, `return` | — leaves the innermost function with V, or nil |

- PATTERN is a pattern value, usually `ebnf … end`; BODY a block, whose slots are the pattern's names.
- The lexical forms take a lexical pattern, usually `regex … end`, and file like `rule`. `token`, `split`
  and `skip` are words of their own only right after `rule`.
- `ruleset NAME with { … }` collects rules without activating them when NAME is new: a grammar for an
  `in G X` slot ([page 3](3-modules.md#ebnf)), or a language to turn on later with `activate`.
- A SHAPE is words up to the first `=`: those starting with an uppercase letter are parameters, the rest
  terminals, and it needs at least one terminal. It is cut into tokens like source, so `X plus(Y)` and
  `a<b` are shapes; a parameter glued to punctuation becomes terminal, slot, terminal.
- A function is a nud rule led by `run`, at 95; `define` stores no key. Its body sees its own rule, so it
  may recurse. Mutual recursion goes through stored blocks (`A_M = { … run B_M … }`).
- A `define` inside a function body is a local helper that ends with that activation.
- `return` outside a function is a RunError; a block that another function runs returns from its own.

```protos
define A max B = {
    if A > B then { return A }
    B
}
print run 3 max 7
define fact N = {
    if N < 2 then { return 1 }
    N * run fact (N - 1)
}
print run fact 5
```

```output
7
120
```

```protos
rule ebnf "twice" X end prec 50 run { X * 2 }
print twice 21
rule ebnf A "minus" B end prec 60 assoc right run { A - B }
print 10 minus 3 minus 2
```

```output
42
9
```

```protos
rule token regex \# (?<N>[0-9]+) end run { toint N }
print #12 + 1
G = ruleset "shout" with {
    rule ebnf "loud" X end prec 50 run { X * 100 }
}
print lengthof G
activate "shout"
print loud 3
```

```output
13
1
300
```
