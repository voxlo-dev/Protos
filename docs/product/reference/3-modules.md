# Reference 3 — notation modules

`kernel/ebnf.prs`, `kernel/regex.prs`, `kernel/numbers.prs`: coreutils modules that write patterns and
number literals in a notation. [Product docs](../index.md) · previous: [2 — coreutils](2-coreutils.md) ·
next: [4 — ProScript](4-proscript.md).

**Loading:** coreutils, then the module by `_import`, the path relative to the program — the examples
are written for a program at the repository root:

```text
_coreutils
_import _word kernel/ebnf.prs
_import _word kernel/regex.prs
_import _word kernel/numbers.prs
```

Each import yields the module's handle (`ebnf.prs`, …); `_unload` of it takes the module's rules back.
A module needs nothing but coreutils; `numbers.prs` imports `regex.prs` itself. ProScript imports all
three.

<!-- module ebnf.prs -->

## ebnf

```text
ebnf ELEMENTS end          (prec 95)
```

- Yields a pattern, for `_rule`, `_set _rule` or anything else that takes one. It nests: `ebnf` may occur
  inside `ebnf … end`.
- The content is read under ebnf's own grammar only, the off ruleset `ebnf`: no host rule folds into it, and `"x"` means the same
  with or without a language loaded. `|` and the word `end` are reserved inside it, `cap` before a word and `not` before an element.

| Element | Means |
| --- | --- |
| `NAME` | a `_bind` slot: any value, read through |
| `"x"`, `'x'` | a terminal: the text between the quotes, without blanks at its ends |
| `eol` | the line end |
| `place X` `int X` `float X` `char X` `string X` `seq X` `macro X` | a slot taking only that sort; `place` takes the operand unread |
| `raw X` | a raw slot |
| `defer X` | a deferred slot: the operand unevaluated, as a macro |
| `body X` | a body slot: the units up to the next terminal, as a macro |
| `collect X` | a collecting slot: every match appended to the list X |
| `in G X` | a body slot read under the grammar held by the key G (`_bindin`), as a macro; G is read when the pattern is built |
| `collect in G X` | its collecting form |
| `cap X E` | binds X to the source text the element E matched (`_cap`) |
| `not "x"` | one token other than the terminal x (`_notword`) |
| `( … )` | a group |
| `[ … ]` | an option |
| `{ … }` | a repetition, zero or more |
| `A \| B` | alternatives; a sequence binds tighter than `\|` |

```protos
_set _rule 50 ebnf "add" A "to" B end _macro _add A B _end
_print add 1 to 2
```

```output
3
```

```protos
_set _rule 50 ebnf "go" [ "fast" ] ( "left" | "right" ) end _macro 1 _end
_print go left
_print go fast right
```

```output
1
1
```

```protos
_set _rule 50 ebnf "sum" { collect X } end _macro X _end
_print sum 1 2 3
```

```output
seq(nil) = [ 1 2 3 ]
```

```protos
_set _rule 50 ebnf "inc" place K end _macro _store _get K _add _get K 1 _end
_store n 4
inc n
_print n
```

```output
5
```

```protos
_set _rule 50 ebnf "kind" int N end _macro _word int _end
_set _rule 50 ebnf "kind" string S end _macro _word string _end
_print kind 5
_print kind _word x
```

```output
int
string
```

```protos
_set _rule 50 ebnf "twice" defer M end _macro
    _exec M
    _exec M
_end
twice _print 7
```

```output
7
7
```

```protos
_set _rule 90 ebnf "do" body B "done" end _macro _exec B _end
_print do _add 1 2 done
```

```output
3
```

```protos
_set _rule 50 ebnf "pair" X eol Y end _macro _list X Y _end
_print pair 1
2
```

```output
seq(nil) = [ 1 2 ]
```

### `_quote`

```text
_quote O C                 (prec 95)
```

- Yields the pattern of a delimiter pair for a lexical rule: the string O, the text up to the first C
  captured as `TEXT`, then C.

```protos
_set _lexrule _quote _word << _word >> _macro TEXT _end
_print <<hi there>>
```

```output
hi there
```

<!-- module regex.prs -->

An `in` slot reads a sub-language: its content parses under the grammar G alone, here an off ruleset
the host never sees.

```protos
_deactivate _word inner
_store MAIN _ruleset _word inner
_set _rule 50 _pattern _word two _end _macro 2 _end
_ruleset MAIN
_store G _rules _word inner
_set _rule 50 ebnf "inner" "(" in G X ")" end _macro _exec X _end
_print inner ( two )
```

```output
2
```

## regex

```text
regex EXPRESSION end       (prec 95)
```

- Yields a pattern for `_lexrule`, `_lexsplit`, `_lexskip` and `_match`. Each char is an element of its
  own: in a syntax rule a regex matches one-char tokens, and a class or `.` works only in a lexical
  rule.
- The content is read under regex's own grammar, the off ruleset `regex`; the word `end` cannot occur in it. Blanks and line ends
  between elements do not count.

| Syntax | Means |
| --- | --- |
| `c` | the char itself |
| `\c` | the char c, also for `\ ` (a space) and the punctuation of this table |
| `\n` `\t` `\r` | line feed, tab, carriage return |
| `\d` `\w` `\s` | a digit, a word char (letter, digit, `_`), a blank |
| `.` | any char but a space |
| `[abc]` `[a-z]` | one char of the class; ranges and escapes inside; a reversed range is an error |
| `[^…]` | one char not in the class |
| `X?` `X*` `X+` | X optional, zero or more, one or more; a quantifier with nothing before it is an error |
| `( … )` | a group; may span lines |
| `A\|B` | alternatives, tried in source order |
| `(?<NAME> …)` | a capture: the matched text bound to NAME |
| `{NAME}` | the pattern stored under the key NAME, spliced in |
| `(?~ P)` | everything up to the first P |
| `^` `$` | line start, line end; anchors that consume nothing. `\^` `\$` are the chars |

```protos
_store ID regex [a-zA-Z_] \w* end
_print _match _lexrule ID NIL _word foo_1
_print _match _lexrule regex {ID} = \d end NIL _word ab=1
```

```output
foo_1
ab=1
```

```protos
_print _match _lexrule regex (?<D> \d+) px end _macro D _end _word 12px
_print _match _lexrule regex a|b|c end NIL _word b
_print _match _lexrule regex x? y+ z* end NIL _word yyz
_print _match _lexrule regex [^0-9]+ end NIL _word abc
_print _match _lexrule regex \( . \) end NIL _word (q)
```

```output
12
b
yyz
abc
(q)
```

```protos
_print _match _lexrule regex /\* (?~ \*/) \*/ end NIL _word /*x*/
_print _match _lexrule regex a\ b end NIL _cat _cat _word a _SPACE _word b
```

```output
/*x*/
a b
```

```protos
_set _lexskip regex ^ \# (?~ $) end
# a whole-line note
_print 5
```

```output
5
```

<!-- module numbers.prs -->

## numbers

- On import, one lexical rule reads number literals in the source not yet read:

  | Literal | Value |
  | --- | --- |
  | `0xFF`, `0XFF` | hex int |
  | `0b1010`, `0B1010` | binary int |
  | `42`, `1_000` | decimal int |
  | `3.14`, `1e-5`, `10e6`, `2.5E+3` | float — a fraction or an exponent makes it one |

- `_` separates digits, and may follow a `0x`/`0b` prefix. A chunk that is no valid literal (`2nd`, `1O`)
  and an int that overflows stay words. A float mantissa is exact up to `max_int`; further digits are cut,
  not rounded. There is no negative literal: a language's unary minus makes one.
- Imported after a language's token groups, the rule is the younger one and wins a chunk they would cut,
  such as the `.` in `3.14`.

```protos
_print 0xFF
_print 0b1010
_print 1_000
_print 3.14
_print 10e6
_store 2nd 5
_print 2nd
```

```output
255
10
1000
3.14
10000000.0
5
```

### `_number`

```text
_number TEXT               (prec 95)
```

- Yields the number the string TEXT spells by the literal rule, with blanks at its ends and one sign
  allowed; any other text yields TEXT itself.

```protos
_print _number _word -12
_print _number _word 2.5
_print _number _word abc
```

```output
-12
2.5
abc
```
