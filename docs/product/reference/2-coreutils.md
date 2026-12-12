# Reference 2 — coreutils

`kernel/coreutils.prs`, the language-neutral layer under every language: list and string utilities,
rulesets, modules, comments and token groups, printing and dumps. [Product docs](../index.md) ·
previous: [1 — prelude](1-prelude.md) · next: [3 — notation modules](3-modules.md).

**Loading:** one line, before anything that uses it:

```text
_coreutils
```

The prelude's `_coreutils` loads the layer once and yields its handle `coreutils.prs`
([page 1](1-prelude.md#_coreutils)). `_unload _coreutils` takes every coreutils rule back. After
loading, the current ruleset is `main`.

## Conventions

- Every word starts with `_`, so a language keeps the plain words. Every operand is a value: a word is
  still written `_word x`.
- The utilities bind at `_OP_PREC` like the prelude's ops — one atom per operand. `_set` binds at 5 and
  the ruleset, module and token words at 95, so their operand may be a whole expression.
- `_print` here formats its value and ends it with a line break, so the examples print one value per
  line.

## Utilities

`_append` and `_cat` are prelude words ([page 1](1-prelude.md#sequences-and-values)), usable with or
without coreutils.

| Form | Yields |
| --- | --- |
| `_list A B …` | a list of the operands, up to the end of the line |
| `_text C …` | a string of the code points C, up to the end of the line |
| `_each X L M` | nil; runs M once per element of L, the element stored in the key X |
| `_slice L FROM TO` | elements FROM to TO − 1; a string from a string, else a list |
| `_init L` | all but the last element |
| `_last L` | the last element |
| `_join L SEP` | the strings of L with the string SEP between them |
| `_not A` | 1 when A is 0, else 0 |
| `_eq A B` | 1 when A equals B, else 0 |
| `_prefix P S` | 1 when S starts with P, else 0 |
| `_contains S T` | 1 when T occurs in S, else 0 |

- `_list` and `_text` take every atom to the end of the line, so either is the last operand on its line.
- `_each` is a scope: a rule activated in M ends with that iteration. M runs at its own site, so it sees
  the keys where it was written. X cannot be one of the rule's own slot names `X`, `L`, `M`: a key named
  like a slot of the running rule is that slot.
- `_eq`: values of different type ids are unequal; sequences compare element by element, numbers and
  chars by value, everything else by its kernel form.

### `_list`

```protos
_print _list 1 2 3
```

```output
seq(nil) = [ 1 2 3 ]
```

### `_text`

```protos
_print _text 72 105
```

```output
Hi
```

### `_each`

```protos
_store L _list 1 2 3
_each E L _macro _print E _end
```

```output
1
2
3
```

### `_slice`, `_init`, `_last`

```protos
_print _slice _word hello 1 3
_print _init _word hello
_print _last _word hello
```

```output
el
hell
o
```

### `_join`

```protos
_store L _list _word a _word b _word c
_print _join L _word ,
```

```output
a,b,c
```

### `_not`

```protos
_print _not 0
```

```output
1
```

### `_eq`

```protos
_print _eq _word ab _word ab
_print _eq 1 _word 1
```

```output
1
0
```

### `_prefix`, `_contains`

```protos
_print _prefix _word he _word hello
_print _contains _word hello _word ll
```

```output
1
1
```

## Blanks

No word can hold a blank, so coreutils stores them by name:

| Key | Value |
| --- | --- |
| `_SPACE` | `" "` |
| `_TAB` | the tab |
| `_CR` | the carriage return |
| `_BLANKS` | all four: space, tab, `EOL`, carriage return |

```protos
_print _cat _cat _word a _SPACE _word b
_print _len _BLANKS
```

```output
a b
4
```

## Rulesets

A ruleset is a named list of rules; its handle is the name, a string. A ruleset is **on**, its rules
active, or **off**, its rules only a list — a grammar to read through, or to turn on later. One ruleset is
current at a time.

| Form | Prec | Yields |
| --- | --- | --- |
| `_set RULE` | 5 | RULE, filed in the current ruleset and activated when that ruleset is on |
| `_ruleset NAME` | 95 | the handle current before; makes NAME current, created on if missing, else it keeps its rules and state |
| `_rules NAME` | 95 | the rules of NAME, on or off, in filing order — a grammar value; NIL for a missing one |
| `_activate H` | `_OP_PREC` | turns the off ruleset H on, its rules active in the caller's scope |
| `_deactivate H` | `_OP_PREC` | turns the on ruleset H off; a missing H is created off |
| `_unload HANDLE` | 95 | deactivates what is active of that ruleset and drops it, on or off |

- `_comment`, `_tokengroup` and `_tokensingle` file like `_set`.
- Reopening a ruleset adds to it; since `_ruleset` yields the handle it leaves, a section switches back
  with `_ruleset` of that handle.
- `_activate` of an on or missing ruleset and `_deactivate` of an off one are RunErrors. A rule or a list
  goes to the prelude's `_activate`/`_deactivate` as before.
- A ruleset `_deactivate` creates belongs to the ruleset current then: unloading that one drops it too.
  Unloading a missing ruleset is a RunError.
- A ruleset an unload dropped is created again, on, by the next `_set` into it.
- `_set` inside a scope activates a rule that ends with that scope; it is not filed, so a function that
  defines a helper per call leaves its ruleset as it was.

```protos
_ruleset _word mine
_set _rule 50 _pattern _word one _end _macro 1 _end
_print one
_unload _word mine
_store one 2
_print one
```

```output
1
2
```

An off ruleset is a grammar: written with the normal `_set`, read through `_bindin` or `_parse`, and
turned on when wanted.

```protos
_deactivate _word digits
_store MAIN _ruleset _word digits
_set _rule 50 _pattern _word one _end _macro 1 _end
_ruleset MAIN
_print _len _rules _word digits
_activate _word digits
_print one
```

```output
1
1
```

## Modules

```text
_import PATH                (prec 95)
```

- Loads the file PATH once as a module and yields its handle, the file name without directories. PATH is
  a string and resolves like `_read`, against the importing file's directory; two files of one name are
  one module.
- While the module loads its own ruleset is current and on, and it sees only the prelude, coreutils and its own
  imports: the importer's rules are held back and come back afterwards. A module written in a language
  imports that language itself.
- Importing a module already loaded loads nothing; it turns the module on again if it was turned off and
  activates its rules again for the importer, and those of the modules it imported.
- `_unload` of the handle makes the module importable again. A module whose load fails is unloaded, the
  importer's rules come back, and the error passes on.

```protos
_print _import _word kernel/numbers.prs
_print 0xFF
```

```output
numbers.prs
255
```

## Comments and token groups

Each yields its lexical rule, activated and filed in the current ruleset; it applies to the source not
yet read.

| Form | Prec | Effect |
| --- | --- | --- |
| `_comment O C` | 95 | the text from the string O to the first C is trivia; `EOL` as C ends it at the line end |
| `_tokengroup S` | 95 | a run of chars from the string S is one token |
| `_tokensingle S` | 95 | each char of S is a token of its own |

```protos
_comment _word # EOL
_print 5 # a note
```

```output
5
```

```protos
_tokengroup _word +=
_set _rule 10 _pattern _bindtype _T_PLACE T _word += _bind V _end _macro _store _get T _add _get T V _end
_store a 1
a+=2
_print a
```

```output
3
```

```protos
_tokensingle _word ,
_set _rule 50 _pattern _bind A _word , _bind B _end _macro _list A B _end
_print _exec _macro 1,2 _end
```

```output
seq(nil) = [ 1 2 ]
```

## Printing and dumps

| Form | Yields |
| --- | --- |
| `_string V` | V as text: a string as itself, a list as `TYPE = [ E1 E2 … ]`, anything else in the kernel's form |
| `_print V` | V; sends `_string V` and a line break to `_SINK`, stdout by default |
| `_keys` | every key the program and the layers wrote, sorted, as strings — no `__` keys |
| `_dump` | the dict as text, one `KEY : VALUE` line per key of `_keys` |

- In a list's form the elements are bare: a string element is its text, a nested list `[ … ]`. TYPE
  names the element type: `seq(nil)`, `seq(int)`, `seq(seq(nil))`; a string is never shown as a list.
- `_dump` is a debug view; its exact text is not stable.

```protos
_print _cat _word n= _string 42
_print _list _word a _word b
```

```output
n=42
seq(nil) = [ a b ]
```

```protos
_store zz 1
_print _last _keys
_print _contains _dump _word zz
```

```output
zz
1
```
