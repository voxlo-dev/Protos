# Reference 0 — kernel natives

The interpreter itself: one word, `__bootstrap__`, and the values it pre-fills the dict with — the
natives every op runs on, and six constants. Everything else is Protos code over these.
[Product docs](../index.md) · next: [1 — prelude](1-prelude.md).

**Loading:** always there. Under `protos --bare FILE` this layer is all a program has: no rule but
`__bootstrap__` exists, so the program builds its own words from the natives below. A normal run has
the [prelude](1-prelude.md) on top, whose `_name` words are the usual way to reach the natives.

## Conventions

- A native is a value that runs only as the body of a rule or through `__APPLY__`. It reads its operands with a pattern of
  its own; unless an entry says otherwise, that pattern is one raw atom per operand, in operand order.
- Each operand has a sort, which says how its atom's value is taken before the native sees it:

  | Sort | Taken as |
  | --- | --- |
  | PLACE | a place, unread — a bare key, `_get X`, or anything yielding a place |
  | VALUE | read through once: a key gives its value, a place the value at its path |
  | RAW | as evaluated, not read through: a bare key stays a place |

- Errors are RunErrors unless stated; every kernel error is thrown to `ERROR` as
  `[KIND, MESSAGE, WHERE]` ([machine rules](../../behaviour/machine.md#errors-are-throws)).
- A mode operand (OP, KIND, MODE, ASSOC) is a small int. The prelude stores names for every mode
  (`_ARITH_ADD`, `_LEX_SKIP`, …); under `--bare` they are plain numbers.
- Examples run under `--bare`; every example on this page starts with this setup:

```protos setup
__bootstrap__ fix __FIX__
__bootstrap__ print fix fix __EMIT__ 0 0 1 __NIL__
```

## `__bootstrap__`

```text
__bootstrap__ WORD NATIVE
```

- WORD — a raw token; NATIVE — an atom yielding a native, a `fix …` expression included.
- Builds the nud rule `WORD` + NATIVE's pattern, at the tightest precedence, with NATIVE as its body;
  activates it and yields it. A non-native is a RunError. It is the one word the interpreter parses
  without a grammar.

```protos
__bootstrap__ add fix __ARITH__ 0 0
print add 2 3
```

```output
5
```

## Constants

| Key | Value |
| --- | --- |
| `__NIL__` | nil, the absent value |
| `__EOL__` | the one-char string holding the line break; the newline terminal of a pattern |
| `__BOL__` | a one-char string of a reserved code point no source contains; the line-start anchor of a lexical pattern |
| `__EMPTY_STRING__` | the empty string (a sequence of chars) |
| `__EMPTY_LIST__` | the empty list (a sequence of nil) |
| `__ERROR__` | the string `ERROR`, the tag every kernel error is thrown to |

```protos
__bootstrap__ len __LEN__
print len __EOL__
```

```output
1
```

## Storage

### `__STORE__` — write

- Operands: TARGET PLACE, V VALUE. Result: V.
- Writes V to TARGET; a place with a path writes through every level back to its key. A target that is
  no place is `expected a place, got a SORT`. Prelude word: `_store`.

```protos
__bootstrap__ store __STORE__
store x 5
print x
```

```output
5
```

### `__DEL__` — remove a key

- Operands: KEY PLACE, a bare key. Result: the old value, nil when there was none.
- Prelude word: `_del`.

```protos
__bootstrap__ store __STORE__
__bootstrap__ del __DEL__
store x 5
print del x
```

```output
5
```

### `__LOCAL__` — declare in the innermost scope

- Operands: KEY PLACE, a bare key; V VALUE. Result: V.
- Declares KEY with V in the innermost open scope, in the dict when none is open. Prelude word: `_local`.

```protos
__bootstrap__ local __LOCAL__
print local y 7
```

```output
7
```

### `__GET__` — one dereference

- Operands: V VALUE. Result: a place.
- A place V yields that place; a string yields the key it spells. Anything else is
  `_get: expected a key or a string`. Prelude word: `_get`.

```protos
__bootstrap__ store __STORE__
__bootstrap__ get __GET__
__bootstrap__ word __WORD__
store name word x
store get name 9
print x
```

```output
9
```

## Arithmetic

### `__ARITH__` — the ten binary ops

- Operands: OP VALUE, A VALUE, B VALUE. Result: a number or a char.
- OP selects the operation; the prelude fixes OP once per word:

  | OP | Word | OP | Word |
  | --- | --- | --- | --- |
  | 0 | `_add` | 5 | `_and` |
  | 1 | `_sub` | 6 | `_or` |
  | 2 | `_mul` | 7 | `_xor` |
  | 3 | `_div` | 8 | `_lshift` |
  | 4 | `_mod` | 9 | `_rshift` (arithmetic) |

- Float is contagious; otherwise the left operand decides between int and char (a char left operand
  yields a char). Errors: `division by zero`, `mod by zero`, `mod requires integers`, `bitwise op
  requires integers`, `shift count out of range` (outside 0..62), a char result outside the Unicode
  scalar range, and a non-number operand (`_add: int and string`).

```protos
__bootstrap__ mul fix __ARITH__ 0 2
__bootstrap__ shl fix __ARITH__ 0 8
print mul 6 7
print __EOL__
print shl 1 10
```

```output
42
1024
```

### `__SIGN__` — sign of a number

- Operands: N VALUE. Result: −1, 0 or 1. NaN and a non-number are RunErrors. Prelude word: `_sign`.

```protos
__bootstrap__ sign __SIGN__
__bootstrap__ sub fix __ARITH__ 0 1
print sign sub 3 8
```

```output
-1
```

### `__INT__`, `__CHAR__`, `__FLOAT__` — numeric conversion

- `__INT__` X VALUE → int: an int as is, a float truncated toward zero, a char its code point.
- `__CHAR__` X VALUE → char: a char as is, an int or (truncated) float in the Unicode scalar range, or a
  one-char string.
- `__FLOAT__` M VALUE, E VALUE → the float nearest M·10^E; E must be an int; `E = 0` is a plain cast.
- None of them reads text: a string operand is a RunError (for `__CHAR__`, every string but a one-char
  one). Prelude words: `_int`, `_char`, `_float`.

```protos
__bootstrap__ float __FLOAT__
__bootstrap__ int __INT__
__bootstrap__ char __CHAR__
__bootstrap__ sub fix __ARITH__ 0 1
print float 314 sub 0 2
print __EOL__
print int float 99 sub 0 1
print __EOL__
print char 65
```

```output
3.14
9
A
```

## Control

### `__EXEC__` — activate a macro

- Operands: M VALUE. Result: the macro's result.
- Pushes a frame, runs M's body unit by unit and yields the result register. Nil is a no-op (yields
  nil); any other value is `_exec: expected a macro, got a SORT`. Prelude word: `_exec`.

```protos
__bootstrap__ macro __MACRO__
__bootstrap__ exec __EXEC__
__bootstrap__ add fix __ARITH__ 0 0
print exec macro add 40 2 _end
```

```output
42
```

### `__IF__` — branch

- Operands: V VALUE, a number; T VALUE, E VALUE, each a macro or nil. Result: the branch's result.
- Activates T when V is non-zero, else E; a nil branch yields nil. A non-number V is
  `_if: the condition must be a number`. Prelude word: `_if`.

```protos
__bootstrap__ macro __MACRO__
__bootstrap__ if __IF__
print if 0 macro 1 _end macro 2 _end
```

```output
2
```

### `__WHILE__` — loop

- Operands: KEY PLACE, M VALUE. Result: nil.
- Reads KEY before every iteration and activates M while it holds a non-zero number; the body ends the
  loop by writing KEY. A non-number in KEY is `a loop condition must be a numeric key`. Prelude
  word: `_while`.

```protos
__bootstrap__ macro __MACRO__
__bootstrap__ while __WHILE__
__bootstrap__ store __STORE__
__bootstrap__ sub fix __ARITH__ 0 1
store n 3
while n macro
    print n
    store n sub n 1
_end
```

```output
321
```

### `__CATCH__` and `__THROW__` — non-local exit

- `__CATCH__` TAG VALUE, M VALUE → M's result, or the value of a throw to an equal TAG that unwinds to
  it. The innermost matching catch wins.
- `__THROW__` TAG VALUE, V VALUE → unwinds to the innermost `__CATCH__` with an equal tag. Without one
  it is `_throw: no matching _catch is running` — except for the tag `ERROR`, which the fallback
  printer always catches.
- Tag equality: numbers and chars by value, sequences element by element, a place by key and path, a
  macro, rule or lambda by identity. Prelude words: `_catch`, `_throw`.

```protos
__bootstrap__ macro __MACRO__
__bootstrap__ catch __CATCH__
__bootstrap__ throw __THROW__
print catch 7 macro
    throw 7 42
    print 0
_end
```

```output
42
```

### `__SCOPE__` — scoped and catching macros

- Operands: K PLACE, M VALUE, a macro. Result: a copy of M.
- K nil (only reachable through `fix`): a scoped macro — every activation opens a fresh scope for its
  `_local`s. K a bare key: a catching macro — every activation declares K in its own scope with a fresh
  tag (`catch#1`, …) and yields the value of a throw to that tag. Prelude words: `_scope` (K fixed to
  nil) and `_catching`.

```protos
__bootstrap__ macro __MACRO__
__bootstrap__ exec __EXEC__
__bootstrap__ throw __THROW__
__bootstrap__ catching __SCOPE__
print exec catching ret macro
    throw ret 5
    print 0
_end
```

```output
5
```

## Sequences and values

### `__LEN__` — length

- Operands: V VALUE. Result: an int — a sequence's length; a number or char counts 1. Any other value is
  a RunError. Prelude word: `_len`.

```protos
__bootstrap__ len __LEN__
__bootstrap__ word __WORD__
print len word hello
```

```output
5
```

### `__NTH__` — element

- Operands: SEQ RAW, I VALUE, an int. Result: element I, counting from 0.
- On a sequence value it yields the element. On a key or place it yields the element's place, so
  writing through it updates the sequence (`store nth L 0 V`). Out of range is a RunError. Prelude
  word: `_nth`.

```protos
__bootstrap__ nth __NTH__
__bootstrap__ word __WORD__
print nth word hello 1
```

```output
e
```

### `__SEQ__` — append and concatenate

- Operands: MODE, A VALUE, a sequence, B VALUE. Result: a new sequence; A itself is unchanged.
- MODE 0 (`_SEQ_ELEM`): B as one element after A's. MODE 1 (`_SEQ_ALL`): B's elements after A's; B must
  be a sequence. Every new element is coerced to A's element type (an int appended to a string becomes a
  char). Prelude words: `_append` (mode 0), `_cat` (mode 1).

```protos
__bootstrap__ append fix __SEQ__ 0 0
__bootstrap__ cat fix __SEQ__ 0 1
__bootstrap__ word __WORD__
print append word ab 99
print cat word ab word cd
```

```output
abcabcd
```

### `__TYPEOF__` — type id

- Operands: V VALUE. Result: the int type id:

  | Id | Form | Id | Form |
  | --- | --- | --- | --- |
  | 0 | nil | 6 | float |
  | 1 | place | 7 | char |
  | 2 | macro | 8 | rule |
  | 3 | pattern | 9 | native |
  | 4 | nonterminal (slot) | 10 | lambda |
  | 5 | int | 16 + e | sequence of element id e |
  |  |  | 23 | string (16 + char) |

- Prelude word: `_typeof`.

```protos
__bootstrap__ typeof __TYPEOF__
__bootstrap__ word __WORD__
print typeof word hi
```

```output
23
```

### `__STRING__` — render as text

- Operands: V VALUE. Result: V as the fallback printer renders it, a string. Prelude word: `_string`
  (coreutils shadows it with a formatter of its own).

```protos
__bootstrap__ string __STRING__
__bootstrap__ len __LEN__
print len string 12345
```

```output
5
```

### `__KEYS__` — the dict's keys

- No operands. Result: every key of the dict, sorted, as a list of strings, the pre-filled `__` keys
  included. Prelude word: `_keys`.

```protos
__bootstrap__ store __STORE__
__bootstrap__ keys __KEYS__
__bootstrap__ nth __NTH__
store A 1
print nth keys 0
```

```output
A
```

## Input, output and text

### `__EMIT__` — send a value's text

- Operands: MODE, V VALUE, T VALUE. Result: V.
- Sends V's text — a string as itself, any other value in its kernel form — with no line break added.
- MODE 0 (`_EMIT_OUT`): T nil streams it to stdout as it runs; T a string appends it to the string held
  at the key T spells (a missing or non-string key is a RunError). MODE 1 (`_EMIT_FILE`): T a path, the
  text written as the whole file. Any other T is a RunError.
- Prelude words: `_emit V T` (mode 0), `_write V PATH` (mode 1), and `_print V`, which emits to the key
  `_SINK` (nil: stdout). coreutils' `_print` formats and adds a line break.

```protos
__bootstrap__ emit fix __EMIT__ 0 0
__bootstrap__ store __STORE__
__bootstrap__ word __WORD__
store BUF word x
emit 42 word BUF
print BUF
```

```output
x42
```

### `__READ__` — read a line or a file

- Operands: SRC VALUE. Result: a string.
- SRC nil: the next line of stdin, without its line break; the end of stdin is `_input: no input`. SRC a
  path: the whole file. A relative path resolves against the directory of the file being driven; a
  failure is a RunError naming the path. It never yields a number. Prelude words: `_input` (SRC fixed to
  nil), `_read`.

```protos
__bootstrap__ write fix __EMIT__ 0 1
__bootstrap__ read __READ__
__bootstrap__ word __WORD__
write word hi word out.txt
print read word out.txt
```

```output
hi
```

### `__EVAL__` — drive text as source

- Operands: TEXT VALUE, a string; NAME VALUE, a string. Result: the result register of the driven text.
- Tokenizes TEXT and runs it unit by unit as a nested top level under the current grammar, seeing only
  the dict. NAME labels the stream in error messages and gives the directory its relative paths
  resolve against. Prelude word: `_eval`.

```protos
__bootstrap__ eval __EVAL__
__bootstrap__ word __WORD__
print eval word 42 word inline
```

```output
42
```

## Functions

### `__LAMBDA__` — make a lambda

- Operands: NAMES VALUE, a list of names or one name; M VALUE, a macro. Result: a new lambda, on every
  evaluation.
- A name is a string, or a place with an empty path, which names its key. The lambda captures M's call
  site when M has one, else the environment it is made in, and keeps those namespaces alive. A duplicate
  name, a non-name or a non-macro M is a RunError. Prelude word: `_lambda`.

### `__APPLY__` — apply a function

- Operands: F VALUE, ARGS VALUE, a list. Result: the function's result.
- F a lambda: ARGS must match its parameters in number (`_apply: lambda takes 2 arguments, got 3`); a
  fresh namespace binds each parameter, and the body runs in front of the captured environment. F a macro:
  ARGS must be empty; it runs as `__EXEC__` does. F a native: ARGS are its operands in order. Anything
  else is `_apply: expected a lambda, macro or native, got a SORT`. Prelude word: `_apply`.

```protos
__bootstrap__ macro __MACRO__
__bootstrap__ lambda __LAMBDA__
__bootstrap__ apply __APPLY__
__bootstrap__ store __STORE__
__bootstrap__ word __WORD__
__bootstrap__ append fix __SEQ__ 0 0
__bootstrap__ add fix __ARITH__ 0 0
store F lambda word X macro add X 1 _end
print apply F append __EMPTY_LIST__ 41
```

```output
42
```

## Patterns and rules

### `__ELEM__` — single pattern elements

- Operands: KIND VALUE, A VALUE. Result: a one-element pattern.

  | KIND | Word | A | Matches |
  | --- | --- | --- | --- |
  | 0 | `_chars` | a string | one char of the string |
  | 1 | `_notchars` | a string | one char not in it |
  | 2 | `_notword` | a string or list of strings | one token that is none of them |
  | 3 | `_till` | a pattern element | everything up to the first match of A |

- An empty char set or word list is a BuildError.

### `__CAP__` — capture

- Operands: NAME PLACE, a bare key; P VALUE, a pattern element. Result: a pattern that matches P and
  binds the matched text to NAME. Prelude word: `_cap`.

```protos
__bootstrap__ word __WORD__
__bootstrap__ macro __MACRO__
__bootstrap__ pattern fix __PATTERN__ 0 0
__bootstrap__ till fix __ELEM__ 0 3
__bootstrap__ cap __CAP__
__bootstrap__ lexrule fix __LEXRULE__ 0 0
__bootstrap__ match fix __PARSE__ 0 0
print match lexrule pattern word < cap T till word > word > _end macro T _end word <ab>
```

```output
ab
```

### `__PATTERN__` — pattern blocks

- Reads KIND as a raw atom, then element atoms up to the terminal `_end`. Result: a pattern.
- KIND 0 `_pattern` (the elements in sequence), 1 `_opt` (optional), 2 `_rep` (zero or more), 3 `_alt`
  (one of the elements, at least two). An element is a string (a terminal), a slot, a key (a plain
  slot of that name), a pattern (spliced in) or a list of them.

### `__SLOT__` — slots

- Reads MODE and A as raw atoms, then the slot name: the next token, or `_get KEY` for the name KEY's
  value holds. Result: a nonterminal (a slot).
- MODE 0 a typed slot (A a type id, 0 for any value), 1 raw, 2 deferred (a macro of the operand's
  tokens), 3 a body read under the grammar A names (nil for the current one). A number as name is a
  RunError. Prelude words: `_bind`, `_bindtype`, `_bindraw`, `_binddefer`, `_bindbody`, `_bindin`.

### `__COLLECT__` — collecting slot

- Operands: S RAW, a slot. Result: the slot, collecting: every match appends to a list instead of
  overwriting. Prelude word: `_collect`.

### `__RULE__` — build a rule

- Operands: ASSOC VALUE (0 left, 1 right), PREC VALUE (a non-negative int), PATTERN RAW, BODY RAW (a
  macro or a native). Result: an inactive rule. A pattern led by a slot is a led (infix) rule, any other
  a nud rule. Prelude words: `_rule`, `_ruleright`.

### `__ACTIVATE__` and `__DEACTIVATE__` — install and withdraw

- Operands: R VALUE, a rule or a list of rules. Result: R.
- `__ACTIVATE__` installs every rule in the current grammar from the next unit on; a rule already active
  is a RunError, checked for the whole list first. The innermost open scope owns the activation and
  withdraws it when it closes. `__DEACTIVATE__` withdraws each rule; one not in the grammar is a
  RunError. Prelude words: `_activate`, `_deactivate`.

The pattern and rule natives work together; this builds `twice X` from scratch:

```protos
__bootstrap__ macro __MACRO__
__bootstrap__ word __WORD__
__bootstrap__ pattern fix __PATTERN__ 0 0
__bootstrap__ bind fix fix __SLOT__ 0 0 0 0
__bootstrap__ rule fix __RULE__ 0 0
__bootstrap__ activate __ACTIVATE__
__bootstrap__ add fix __ARITH__ 0 0
activate rule 50 pattern word twice bind X _end macro add X X _end
print twice 21
```

```output
42
```

A collecting slot under `rep`, and the rule withdrawn again — `all` is a plain key afterwards:

```protos
__bootstrap__ macro __MACRO__
__bootstrap__ word __WORD__
__bootstrap__ store __STORE__
__bootstrap__ pattern fix __PATTERN__ 0 0
__bootstrap__ rep fix __PATTERN__ 0 2
__bootstrap__ bind fix fix __SLOT__ 0 0 0 0
__bootstrap__ collect __COLLECT__
__bootstrap__ rule fix __RULE__ 0 0
__bootstrap__ activate __ACTIVATE__
__bootstrap__ deactivate __DEACTIVATE__
store R activate rule 50 pattern word all rep collect bind X _end _end macro X _end
print all 1 2
deactivate R
store all 3
print all
```

```output
seq(nil) = [ 1 2 ]3
```

### `__LEXRULE__` — lexical rules

- Operands: KIND VALUE, P VALUE (a pattern), M VALUE (a macro or nil). Result: an inactive lexical rule.
- KIND 0 `_lexrule`: text P matches becomes one token, M's value replacing it (nil keeps the text);
  1 `_lexsplit`: likewise, and the token also ends a run of plain chars; 2 `_lexskip`: the text is
  trivia, M must be nil. `__ACTIVATE__` installs it for the source not yet read.

### `__PARSE__` — match and parse text

- Operands: MODE VALUE, R VALUE, T VALUE, a string.
- MODE 0 `_match`: R a lexical rule that must cover all of T; yields its action's value, or T when it has
  none or that yields nil; no match is a ParseError. MODE 1 `_parse`: R a syntax rule or a list of rules,
  the only grammar T is read under; yields the list of its units' values.

```protos
__bootstrap__ word __WORD__
__bootstrap__ pattern fix __PATTERN__ 0 0
__bootstrap__ rep fix __PATTERN__ 0 2
__bootstrap__ chars fix __ELEM__ 0 0
__bootstrap__ lexrule fix __LEXRULE__ 0 0
__bootstrap__ match fix __PARSE__ 0 0
print match lexrule pattern chars word ab rep chars word ab _end _end __NIL__ word abba
```

```output
abba
```

### `__FIX__` — fix an operand

- Operands: N VALUE, a native; I VALUE, an int; V VALUE. Result: a native whose operand I is always V.
- V reaches the native as it is, past coercion; operand I and its slot drop out of the pattern, so the
  remaining operands renumber. A native with a variable operand count or no operand I is a RunError.
  Prelude word: `_fix`.

```protos
__bootstrap__ inc fix fix __ARITH__ 0 0 0 1
print inc 41
```

```output
42
```

## Readers

The readers are natives with patterns of their own; the prelude installs them with `__bootstrap__`.

### `__MACRO__` — macro literal

- Reads a body up to the balancing terminal `_end`. Result: the macro — its raw, unevaluated tokens plus
  the grammar it captures. Prelude word: `_macro`.

### `__WORD__` — one token as a string

- Reads exactly the next token, on the same line. Result: its text as a string. Prelude word: `_word`.

```protos
__bootstrap__ word __WORD__
print word hello
```

```output
hello
```
