# Reference 1 — prelude

`kernel/prelude.prs`, the kernel language: the reading forms, every native as a `_name` word, and the
keys the prelude stores. [Product docs](../index.md) · previous: [0 — kernel natives](0-kernel-natives.md)
· next: [2 — coreutils](2-coreutils.md).

**Loading:** automatic — `protos FILE` drives the prelude before FILE. `--bare` skips it,
`--prelude PATH` drives another file instead.

## Conventions

- Every word is a nud rule at `_OP_PREC`, the tightest precedence, so **an operand is one atom**:
  `_add a b` takes the atoms `a` and `b` and nothing more. An expression of a led (infix) rule becomes one
  atom inside `_exec _macro … _end`.
- There are no literals but `digit+` numbers: a string is `_word TOKEN`, a list is built with `_append`.
- Each op's meaning is documented once, at its native on [page 0](0-kernel-natives.md); this page gives
  the form and an example. Operand names in the forms: PLACE taken unread, any other read through once.
- The kernel `_print` writes a value's text without a line break; the examples print `EOL` between
  values.

## Reading forms

| Form | Yields |
| --- | --- |
| `_macro BODY _end` | a macro of BODY's raw tokens; `_end`s nest |
| `_word TOKEN` | the next token's text, a string |
| `_pattern E … _end` | a pattern: the elements in sequence |
| `_opt E … _end` | an optional sub-pattern |
| `_rep E … _end` | a sub-pattern repeated zero or more times |
| `_alt E … _end` | one of at least two branches, one per element |
| `_bind NAME` | a slot taking any value, read through |
| `_bindtype ID NAME` | a slot taking only values of type id ID (`_T_INT`, `_T_PLACE`, …) |
| `_bindraw NAME` | a raw slot: the operand as evaluated, a key stays a place |
| `_binddefer NAME` | a deferred slot: the operand unevaluated, as a macro |
| `_bindbody NAME` | a body slot: the units up to the next terminal, as a macro |
| `_bindin G NAME` | a body slot read under the rule or rule list G only |
| `_collect SLOT` | the slot collecting every match into a list |
| `_rule PREC PATTERN BODY` | an inactive left-associative rule |
| `_ruleright PREC PATTERN BODY` | an inactive right-associative rule |
| `_activate R` | installs a rule or list of rules from the next unit on; yields R |
| `_fix NATIVE I V` | NATIVE with operand I fixed to V |

- A pattern element is a string (a terminal), a slot, a bare key (a `_bind` slot of that name), a
  pattern (spliced in) or a list of them. `EOL` as an element is the line end.
- A slot NAME is the next token, or `_get K` for the name K's value holds. NAME is a word, never a
  number.
- A pattern led by a slot makes a led (infix) rule, any other a nud rule. PREC is a non-negative int;
  higher binds tighter.
- A rule BODY is a macro, or a native (then the slots bind its operands in order).
- A body slot needs a terminal after it in the pattern; the terminal ends the body.

### `_macro … _end`

```protos
_store M _macro _add 40 2 _end
_print _exec M
```

```output
42
```

### `_word TOKEN`

```protos
_print _word hello
```

```output
hello
```

### `_pattern`, `_bind`, `_rule`, `_activate`

```protos
_activate _rule 50 _pattern _word twice _bind X _end _macro _add X X _end
_print twice 21
```

```output
42
```

### `_opt` and `_alt`

```protos
_activate _rule 50 _pattern _word hi _opt _word there _end _end _macro 1 _end
_activate _rule 50 _pattern _word pick _alt _word a _word b _end _end _macro 2 _end
_print hi
_print hi there
_print pick b
```

```output
112
```

### `_rep` and `_collect`

```protos
_activate _rule 50 _pattern _word all _rep _collect _bind X _end _end _macro X _end
_print all 1 2 3
```

```output
seq(nil) = [ 1 2 3 ]
```

### `_bindtype`

```protos
_activate _rule 50 _pattern _word isint _bindtype _T_INT X _end _macro 1 _end
_print isint 5
```

```output
1
```

### `_bindraw`

The slot holds the place `y`, not its value — `y` need not exist:

```protos
_activate _rule 50 _pattern _word kind _bindraw X _end _macro _typeof X _end
_print kind y
```

```output
1
```

### `_binddefer`

```protos
_activate _rule 50 _pattern _word twice _binddefer M _end _macro
    _exec M
    _exec M
_end
twice _print 7
```

```output
77
```

### `_bindbody`

```protos
_activate _rule 90 _pattern _word do _bindbody B _word done _end _macro _exec B _end
_print do _add 1 2 done
```

```output
3
```

### `_bindin`

```protos
_store G _append EMPTY_LIST _rule 5 _pattern _word one _end _macro 1 _end
_activate _rule 50 _pattern _word count _collect _bindin G X _word end _end _macro _len X _end
_print count one one one end
```

```output
3
```

### `_ruleright`

```protos
_activate _ruleright 50 _pattern _bind A _word ^ _bind B _end _macro _sub A B _end
_print _exec _macro 10 ^ 3 ^ 2 _end
```

```output
9
```

### `_fix`

```protos
_activate _rule _OP_PREC _pattern _word _inc _bindraw A _end _fix _fix __ARITH__ 0 _ARITH_ADD 0 1
_print _inc 41
```

```output
42
```

## Dict and scopes

| Form | Native | Yields |
| --- | --- | --- |
| `_store PLACE V` | `__STORE__` | V, written to PLACE |
| `_del PLACE` | `__DEL__` | the removed key's old value, nil if none |
| `_local PLACE V` | `__LOCAL__` | V, declared in the innermost scope |
| `_get V` | `__GET__` | the place V holds, or the key a string spells |
| `_scope M` | `__SCOPE__`, K fixed to nil | M opening a fresh scope per activation |
| `_catching K M` | `__SCOPE__` | M declaring K as a fresh throw tag per activation |

```protos
_store x 5
_print _del x
```

```output
5
```

```protos
_store x 1
_exec _scope _macro
    _local x 2
    _print x
_end
_print x
```

```output
21
```

```protos
_store name _word x
_store _get name 9
_print x
```

```output
9
```

```protos
_print _exec _catching R _macro
    _throw R 5
    _print 0
_end
```

```output
5
```

## Arithmetic

| Form | Native |
| --- | --- |
| `_add A B` `_sub A B` `_mul A B` `_div A B` `_mod A B` | `__ARITH__`, OP 0–4 |
| `_and A B` `_or A B` `_xor A B` `_lshift A B` `_rshift A B` | `__ARITH__`, OP 5–9 |
| `_sign N` | `__SIGN__` |
| `_int X` `_char X` | `__INT__`, `__CHAR__` |
| `_float M E` | `__FLOAT__` |

```protos
_print _add 7 2
_print EOL
_print _sub 7 2
_print EOL
_print _mul 7 2
_print EOL
_print _div 7 2
_print EOL
_print _mod 7 2
_print EOL
_print _and 6 3
_print EOL
_print _or 6 3
_print EOL
_print _xor 6 3
_print EOL
_print _lshift 1 4
_print EOL
_print _rshift _sub 0 16 2
```

```output
9
5
14
3
1
2
7
5
16
-4
```

```protos
_print _sign _sub 3 8
_print EOL
_print _int _float 99 _sub 0 1
_print EOL
_print _char 65
_print EOL
_print _float 314 _sub 0 2
```

```output
-1
9
A
3.14
```

## Control

| Form | Native | Yields |
| --- | --- | --- |
| `_exec M` | `__EXEC__` | M's result; nil for nil |
| `_if V T E` | `__IF__` | T's result when V ≠ 0, else E's; E may be `NIL` |
| `_while K M` | `__WHILE__` | nil; runs M while K holds a non-zero number |
| `_catch TAG M` | `__CATCH__` | M's result, or a value thrown to TAG |
| `_throw TAG V` | `__THROW__` | — unwinds to the matching `_catch` |

```protos
_print _exec _macro _add 40 2 _end
```

```output
42
```

```protos
_print _if 0 _macro 1 _end _macro 2 _end
```

```output
2
```

```protos
_store n 3
_while n _macro
    _print n
    _store n _sub n 1
_end
```

```output
321
```

```protos
_print _catch 7 _macro
    _throw 7 42
    _print 0
_end
```

```output
42
```

A kernel error is a throw to `ERROR`, so `_catch ERROR` catches it as `[KIND, MESSAGE, WHERE]`:

```protos
_print _nth _catch ERROR _macro _div 1 0 _end 0
```

```output
RunError
```

## Sequences and values

| Form | Native | Yields |
| --- | --- | --- |
| `_len S` | `__LEN__` | the length; a scalar counts 1 |
| `_nth S I` | `__NTH__` | element I; on a key, the element's place |
| `_append S V` | `__SEQ__` | a new sequence with V at the end |
| `_cat S T` | `__SEQ__` | a new sequence, T's elements after S's |
| `_typeof V` | `__TYPEOF__` | the type id |
| `_string V` | `__STRING__` | V as text |
| `_keys` | `__KEYS__` | every dict key, sorted, as strings |

```protos
_store L _append _append EMPTY_LIST 1 2
_store _nth L 0 9
_print L
_print EOL
_print _len L
_print EOL
_print _nth _word hello 1
_print EOL
_print _typeof _word hi
_print EOL
_print _len _string 12345
_print EOL
_print _cat _word ab _word cd
```

```output
seq(nil) = [ 9 2 ]
2
e
23
5
abcd
```

```protos
_store A 1
_print _nth _keys 0
```

```output
A
```

## Input, output and text

| Form | Native | Yields |
| --- | --- | --- |
| `_emit V T` | `__EMIT__` | V; its text streamed (T `NIL`) or appended to the string at the key T names |
| `_print V` | `__EMIT__` | V; its text sent to `_SINK`, with no line break |
| `_input` | `__READ__` | the next stdin line, a string |
| `_read PATH` | `__READ__` | the file's text |
| `_write V PATH` | `__EMIT__` | V; its text written as the whole file |
| `_eval TEXT NAME` | `__EVAL__` | the result of TEXT driven as source named NAME |

- PATH and NAME are strings — a key holding one or `_word TOKEN`; relative paths resolve against the
  directory of the file being driven.
- `_SINK` holds where `_print` goes: `NIL` streams to stdout, a string names a key whose string collects the
  text. A test framework points it at a buffer to capture output.

```protos
_store BUF EMPTY_STRING
_store _SINK _word BUF
_print 123
_store _SINK NIL
_print _len BUF
_print EOL
_print _input
_print EOL
_write _word hi _word out.txt
_print _read _word out.txt
_print EOL
_print _eval _word 42 _word inline
```

```output
3
hello
hi
42
```

The example runs with `hello` on stdin. A program loads a file of source in one line:
`_eval _read _word lib.prs _word lib.prs`.

## Functions

| Form | Native | Yields |
| --- | --- | --- |
| `_lambda NAMES M` | `__LAMBDA__` | a new lambda over the parameter names (a list or one name) with body M |
| `_apply F ARGS` | `__APPLY__` | F's result: a lambda, macro or native applied to the list ARGS |

- A lambda captures the environment it is made in and keeps it alive; each application binds its
  parameters in a fresh namespace in front of it. A macro takes no arguments; a native takes its operands.

```protos
_store ADD _lambda _append _append EMPTY_LIST _word A _word B _macro _add A B _end
_print _apply ADD _append _append EMPTY_LIST 40 2
```

```output
42
```

## Pattern elements, lexical rules, parsing

| Form | Native | Yields |
| --- | --- | --- |
| `_chars S` | `__ELEM__` 0 | a pattern: one char of the string S |
| `_notchars S` | `__ELEM__` 1 | a pattern: one char not in S |
| `_notword W` | `__ELEM__` 2 | a pattern: one token that is none of the string or strings W |
| `_till P` | `__ELEM__` 3 | a pattern: everything up to the first P |
| `_cap PLACE P` | `__CAP__` | a pattern binding the text P matched to PLACE |
| `_lexrule P M` | `__LEXRULE__` 0 | a lexical rule: text P matches becomes one token, M's value replacing it |
| `_lexsplit P M` | `__LEXRULE__` 1 | the same, and the token also cuts a word it occurs in |
| `_lexskip P` | `__LEXRULE__` 2 | a lexical rule: text P matches is trivia |
| `_match L TEXT` | `__PARSE__` 0 | the action's value of lexical rule L covering all of TEXT, else TEXT |
| `_parse G TEXT` | `__PARSE__` 1 | the values of TEXT's units under exactly the rule or list G |
| `_deactivate R` | `__DEACTIVATE__` | R, withdrawn from the grammar |

- M is a macro or `NIL` (keep the matched text). Lexical rules apply to source not yet read; the youngest
  matching rule wins. `BOL` and `EOL` anchor a lexical pattern at a line's start and end.

```protos
_print _match _lexrule _pattern _chars _word ab _rep _chars _word ab _end _end NIL _word abba
_print EOL
_print _match _lexrule _pattern _notchars _word ab _end NIL _word c
_print EOL
_print _match _lexrule _pattern _word < _cap T _till _word > _word > _end _macro T _end _word <ab>
```

```output
abba
c
ab
```

```protos
_activate _rule 50 _pattern _word say _cap W _notword _word end _end _macro W _end
_print say hi
```

```output
hi
```

```protos
_activate _lexrule _pattern _word yes _end _macro 1 _end
_activate _lexsplit _chars _word + NIL
_activate _rule 50 _pattern _bind A _word + _bind B _end _macro _add A B _end
_print _exec _macro yes+2 _end
```

```output
3
```

```protos
_activate _lexskip _pattern _word # _till EOL _end
_print 5 # a comment
```

```output
5
```

```protos
_store G _append EMPTY_LIST _rule 5 _pattern _word one _end _macro 1 _end
_print _parse G _word one
```

```output
seq(nil) = [ 1 ]
```

```protos
_store R _activate _rule 5 _pattern _word zz _end _macro 1 _end
_print zz
_deactivate R
_store zz 2
_print zz
```

```output
12
```

## Stored keys

Ordinary, overwritable dict keys:

| Key | Value |
| --- | --- |
| `NIL` | nil |
| `EOL` | the line break, a one-char string; the newline terminal of a pattern |
| `BOL` | the line-start anchor of a lexical pattern |
| `EMPTY_STRING`, `EMPTY_LIST` | the empty string and the empty list |
| `ERROR` | the string `ERROR`, the tag kernel errors are thrown to |
| `_OP_PREC` | the tightest precedence, `max_int` |
| `_ASSOC_LEFT` `_ASSOC_RIGHT` | 0, 1 — `__RULE__` modes |
| `_LEX_CHUNK` `_LEX_SPLIT` `_LEX_SKIP` | 0–2 — `__LEXRULE__` kinds |
| `_PARSE_LEX` `_PARSE_GRAMMAR` | 0, 1 — `__PARSE__` modes |
| `_PAT_PATTERN` `_PAT_OPT` `_PAT_REP` `_PAT_ALT` | 0–3 — `__PATTERN__` kinds |
| `_SLOT_TYPE` `_SLOT_RAW` `_SLOT_DEFER` `_SLOT_IN` | 0–3 — `__SLOT__` modes |
| `_ARITH_ADD` `_ARITH_SUB` `_ARITH_MUL` `_ARITH_DIV` `_ARITH_MOD` `_ARITH_AND` `_ARITH_OR` `_ARITH_XOR` `_ARITH_LSHIFT` `_ARITH_RSHIFT` | 0–9 — `__ARITH__` ops |
| `_ELEM_CHARS` `_ELEM_NOTCHARS` `_ELEM_NOTWORD` `_ELEM_TILL` | 0–3 — `__ELEM__` kinds |
| `_SEQ_ELEM` `_SEQ_ALL` | 0, 1 — `__SEQ__` modes |
| `_EMIT_OUT` `_EMIT_FILE` | 0, 1 — `__EMIT__` modes |
| `_SINK` | where `_print` sends text: `NIL` for stdout, or the name of a key holding a string |
| `_T_NIL` 0, `_T_PLACE` 1, `_T_MACRO` 2, `_T_PATTERN` 3, `_T_NT` 4, `_T_INT` 5, `_T_FLOAT` 6, `_T_CHAR` 7, `_T_RULE` 8, `_T_LAMBDA` 10, `_T_SEQ` 16, `_T_STRING` 23 | type ids |

```protos
_print _len EMPTY_LIST
_print EOL
_print ERROR
```

```output
0
ERROR
```

## `_coreutils`

```text
_coreutils
```

- Loads [coreutils](2-coreutils.md) on the first call and yields its handle, the string
  `coreutils.prs`; every later call yields the handle without loading again. After `_unload` of the
  handle the next call loads it afresh. The prelude reads coreutils' text once, into `__COREUTILS__`.

```protos
_print _coreutils
```

```output
coreutils.prs
```
