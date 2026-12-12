# Behaviour — the notation modules

`kernel/ebnf.prs`, `kernel/regex.prs`, `kernel/numbers.prs`: coreutils modules that write patterns and
number literals in a notation. Each loads with `_import`, runs on coreutils alone and yields its handle.
Index: [`behaviour.md`](../behaviour.md).

## ebnf

- `ebnf ELEMENTS end` yields a pattern. Its content is read under ebnf's own grammar only, the off
  ruleset `ebnf`: no host
  operator folds into it, `"x"` and `" x "` mean the same with or without a language loaded, and `ebnf`
  nests in itself.
- Elements:
  - a bare word is a `_bind` slot;
  - `"x"` or `'x'` a terminal — the text between the quotes without the blanks at its ends;
  - `eol` the line end;
  - `place X`, `raw X`, `macro X`, `char X`, `int X`, `float X`, `string X`, `seq X` a slot of that sort;
    `defer X` a deferred slot, `body X` a body slot, `collect X` a collecting slot;
  - `in G X` a slot read under the grammar held by the key G (`_bindin`), `collect in G X` its collecting
    form; G is read when the pattern is built;
  - `cap X E` binds X to the source text the element E matched (`_cap`), `not "x"` one token other
    than x (`_notword`); `cap` before a word and `not` before an element are reserved;
  - `( … )` a group, `[ … ]` an option, `{ … }` a repetition; they nest.
- `|` separates alternatives in a sequence, a group, an option or a repetition; a sequence binds tighter
  than `|`. An option with alternatives becomes an `_alt` with an empty branch.
- `|` and the word `end` are reserved inside `ebnf … end`.
- `_quote O C` yields the pattern of a delimiter pair for a `_lexrule`: O, the text up to the first C as
  the capture `TEXT`, C.

## regex

- `regex EXPRESSION end` yields a pattern for `_lexrule`/`_lexsplit`, and for `_rule` where no char
  element occurs. The content is read under regex's own grammar, the off ruleset `regex`; the word `end` cannot occur in it.
- Blanks, line ends included, do not count; a space is `\ ` or `\s`.
- `c` is the char itself, `\c` too, except `\n` `\t` `\r` (the control chars) and `\d` `\w` `\s` (digits,
  word chars, blanks).
- `[…]` is `_chars`, `[^…]` `_notchars`, with `a-z` ranges and escapes; a reversed range is an error.
  `.` is any non-whitespace char.
- `X?` `X*` `X+` quantify the element before; a quantifier without one is an error.
- `( … )` groups and may span lines; `A|B` is an `_alt` in source order.
- `(?<NAME> …)` is `_cap NAME …`; `{NAME}` splices the pattern stored under NAME.
- `(?~ P)` is `_till P`, everything up to the first P.
- `^` is `BOL`, `$` is `EOL` (anchors, they consume nothing); outside a class `\^` and `\$` are the chars.

## numbers

- One lexical rule reads number literals: hex `0x…`, binary `0b…` and decimal with an optional fraction
  and exponent, each with `_` separators between digits (and right after a `0x`/`0b` prefix). `3.14`,
  `1e-5`, `10e6`, `0xFF`, `0b1010` and `1_000` read as numbers.
- A decimal is an int unless a fraction or exponent makes it a float. A word that is no valid number
  (`2nd`, `1O`) and an int that overflows stay words. A float mantissa is exact up to `max_int`; further
  digits are cut, not rounded.
- Imported after a language's token groups, the rule is the younger and wins a word they would cut (the
  `.` in `3.14`).
- `_number TEXT` — the number TEXT spells by the literal rule, blanks at its ends and one sign allowed;
  else TEXT itself.
- `numbers.prs` imports `regex.prs`, the notation it is written in.
