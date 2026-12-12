# Behaviour — the prelude

`kernel/prelude.prs`, driven before every program: it turns the interpreter's one word into the
kernel language — the reading forms, every op as a rule, the pre-filled values. Index:
[`behaviour.md`](../behaviour.md).

## The interpreter's one word

```
__bootstrap__ WORD NATIVE      a nud rule WORD over the native's pattern, tightest precedence, the native as body
```

- WORD is taken as a raw token, NATIVE an atom yielding a native (a `_fix` expression too); the line
  activates the rule and yields it. A non-native is a RunError.
- Under `--bare` (or an empty grammar) nothing but `__bootstrap__` parses.
- The interpreter pre-fills the dict with `__NAME__` values: the constants `__NIL__`, `__EOL__`,
  `__BOL__`, `__EMPTY_STRING__`, `__EMPTY_LIST__`, `__ERROR__` and one native per op family. The
  `__NAME__` natives stay inside the prelude: each rule line puts its native in inline.

## Natives

- A native is a value that runs only as a rule body or through `_apply`. It carries a pattern, one slot per operand,
  normally a `_bindraw` atom each; the reading forms carry their own.
- `_fix N I V` derives from the native N one whose operand I is fixed to V: V bypasses coercion, slot
  and operand I drop out, nested `_fix`es stack. One native thus serves a family of words; the mode is an
  int behind a `_` key the prelude stores (`_ASSOC_RIGHT`, `_LEX_SKIP`, `_ARITH_ADD`, …).
- An error names the surface word its mode stands for (`_catching: …`, `_add: int and list`).

## The reading forms

```
_macro … _end                    macro literal, the raw body up to the balancing _end
_pattern … _end  _opt … _end     pattern blocks, elements as nud atoms
_rep … _end      _alt … _end
_word TOKEN                      a string literal of exactly one token
_bind NAME  _bindraw NAME  _binddefer NAME  _bindbody NAME
                                 a slot; NAME is the next token, raw, or `_get X`
_bindtype ID NAME                a slot typed by the `_typeof` id ID
_bindin GRAMMAR NAME             a slot under another grammar
_collect SLOT                    a collecting slot
_rule PREC PATTERN BODY          an inactive rule, left- or right-associative
_ruleright PREC PATTERN BODY
_activate RULE|LIST              install
_fix NATIVE I VALUE              a native with operand I fixed
```

- The reading forms are rules: a body read under `_bindin G` or `_parse G` sees `_macro`, `_bind`, … only
  when G holds them, and a program may shadow or `_deactivate` any of them like any other rule.
- A ParseError while reading a rule with a native body names its head (`_macro: expected terminal
  "_end"`); a stray `_end` in operand position is an error of its own.

## The ops

- Every op is a prelude rule `_name` over its native at `_OP_PREC`, the tightest precedence (`max_int`),
  so an operand stays one atom: `_add a b * c` takes only `b`, and no program rule binds tighter.
- A PLACE operand is evaluated and taken unread; every other operand is read through once.

```
dict and namespaces
_store PLACE ANY            write; a path writes through every level back to the key; yields the value
_del PLACE                  remove the key, yield the old value (nil when there was none)
_local PLACE ANY            declare in the innermost scope, with a value; yields it
_get ANY                    one dereference: the place the value names; on a string the key of that name
_scope MACRO                a copy of the macro that opens a fresh scope per run
_catching KEY MACRO         a copy that sets KEY to a fresh tag per run and catches it

arithmetic
_add _sub _mul _div _mod _and _or _xor _lshift _rshift A B
_int X   _char X   _float M E

sequences
_len SEQ                    the length; a number or a char counts 1, any other value is a RunError
_nth SEQ I                  element I; on a key or place its place, so `_store _nth X I V` writes it
_append SEQ ANY             a new sequence, one element longer
_cat SEQ SEQ                a new sequence: the second's elements after the first's, each coerced to its element type
_typeof ANY                 the type id

functions
_lambda NAMES MACRO         a new lambda: the parameter names, the body and the environment it captures
_apply F LIST               apply a lambda, macro or native to the arguments in LIST

control
_while KEY MACRO   _if VALUE MACRO MACRO|NIL   _sign NUMBER
_catch TAG MACRO   _throw TAG ANY

activation and text
_exec MACRO                 activate
_eval STRING PATH           drive the string as source, PATH as its name and directory

grammar
_deactivate RULE|LIST
_chars S   _notchars S   _notword W   _till PATTERN   _cap PLACE PATTERN
_lexrule PATTERN MACRO|NIL   _lexsplit PATTERN MACRO|NIL   _lexskip PATTERN
_match LEXRULE STRING   _parse RULE|LIST STRING

io and inspection
_emit ANY TARGET            send the value's text to TARGET; yields the value
_print ANY                  _emit ANY _SINK: stream the value's text, no line break
_write ANY PATH             the value's text into the file, whole; yields the value
_string ANY                 the value as the fallback printer renders it
_keys                       every dict key, sorted, as a list of strings
_input                      one line of stdin as a string; at the end of stdin a RunError
_read PATH                  the whole file as a string
```

- Calculators (`_add` … `_rshift`, `_len`, `_nth`, `_typeof`, `_append`, `_cat`, `_lambda`, `_scope`,
  `_string`) write nowhere: they compute and yield, every operand stays untouched. Effect ops (`_store`,
  `_local`, `_del`, `_emit`, `_write`, `_print`, `_read`, `_input`) act outward and also yield a value; none yields nil
  by design.
- An effect op's target must be a place: a bare key, `_get X`, a rule expression or an `_exec` that
  yields a place. `_store _add 1 2 v` is a RunError `expected a place, got a int`. A non-empty path is
  range- and sort-checked at every level.
- `_del`, `_local`, a `_bind* _get` slot name, a loop condition key and `_exec _get` need an empty path,
  else RunError `expected a bare key`.
- `_get` on a key yields its value's key; the second dereference in value position is the bind's.
- A MACRO operand is a key or an inline `_macro … _end`; it is built once and keeps its identity over
  every iteration.
- `_input` yields text, never a number: converting is Protos code, so it cannot fail on "no number".
- `_cat`'s second operand must be a sequence; an element its first operand's element type cannot take
  is a RunError.

### Output

- `_emit V T` sends the text the stream would print for V — a string its text, any other value its
  kernel form — and yields V. T `NIL` streams it to stdout; T a string appends it to the string held at
  the key T spells (a missing or non-string key is a RunError); any other T is a RunError.
- `_SINK` (pre-filled `NIL`) names where `_print` goes; a program or a test framework points it at a
  key to collect output.
- `_write V P` writes the same text as the whole file P.

### Lambdas

- `_lambda NAMES M` takes a list of names or one name (a string, or a place with an empty path that names
  its key) and a macro, and yields a new lambda on every evaluation. It captures M's call site when M has
  one, else the environment `_lambda` runs in. A duplicate name, a non-name or a non-macro is a RunError.
- `_apply F ARGS`, ARGS a list:
  - F a lambda: ARGS must match its parameters in number (`_apply: lambda takes 2 arguments, got 3`); a
    fresh namespace binds each parameter to its argument, and the body activates as a rule body in front
    of the captured environment. Two applications share nothing.
  - F a macro: ARGS must be empty; it activates as `_exec` does.
  - F a native: ARGS are its operands in order, met by its operand sorts; a variadic native or a wrong
    count is a RunError.
  - anything else: RunError `_apply: expected a lambda, macro or native, got a SORT`.

### Arithmetic

- All ten ops take every scalar form; float is contagious, otherwise the left operand decides:

  | left \ right | char | int | float |
  | --- | --- | --- | --- |
  | char | char | char | float |
  | int | int | int | float |
  | float | float | float | float |

- A char result outside the Unicode scalar range is a RunError, a bit op on a float too; arithmetic on a
  non-scalar names both sorts (`_add: string and int`). `_rshift` is arithmetic; a shift width outside
  0..62 is a RunError.
- `_int`, `_char`, `_float` build a value, read no text and write nowhere:
  - `_int X` truncates toward zero and turns a char into its code point.
  - `_char X` takes an int or (truncated) float in the scalar range, a char, or a one-element string.
  - `_float M E` yields the float nearest M·10^E for a number M and an int E; `_float X 0` is a cast; a
    non-int E is a RunError.
  - A string or sequence operand is a RunError for `_int`/`_float`, for `_char` every sequence but the
    one-element string.

### Paths

- PATH is a key holding a string or the operand `_word TOKEN` — never a `"…"` literal, which is grammar.
- A relative path resolves against the directory of the file whose stream is being driven, so a library
  loads its neighbours wherever it is started from. A program loads its language before any grammar
  exists, in one line: `_eval _read _word proscript.prs _word proscript.prs`.
- Files are whole strings: no handles, no streams.

## Pre-filled keys

- Six values under ordinary, overwritable names: `NIL` (nil); `ERROR`, the string `"ERROR"`, the tag the
  kernel throws its errors to; `EOL`, the string holding the line break — the newline terminal of a
  pattern and the line-end anchor of a lexical one; `BOL`, a one-char string of a reserved code point no
  source contains — the line-start anchor; `EMPTY_STRING` and `EMPTY_LIST`, the empty sequence of chars
  and of nil.
- A rule keeps its terminals frozen from its build: a later `EOL = …` changes only patterns written after.
- The mode and type keys, all writable values: `_OP_PREC`, `_ASSOC_*`, `_LEX_*`, `_PARSE_*`, `_PAT_*`,
  `_SLOT_*`, `_ARITH_*`, `_ELEM_*`, `_SEQ_*`, `_EMIT_*`, the sink `_SINK`, and the type ids `_T_NIL` 0, `_T_PLACE` 1, `_T_MACRO` 2, `_T_PATTERN`
  3, `_T_NT` 4, `_T_INT` 5, `_T_FLOAT` 6, `_T_CHAR` 7, `_T_RULE` 8, `_T_LAMBDA` 10, `_T_SEQ` 16, `_T_STRING` 23.
- A dump hides every `__` key and shows the rest.

## `_coreutils`

- The prelude reads `kernel/coreutils.prs` into `__COREUTILS__` and defines `_coreutils`: the first call
  drives that text and yields coreutils' handle, every later call yields the handle without loading again.
  After `_unload` of coreutils the next call loads it afresh.
