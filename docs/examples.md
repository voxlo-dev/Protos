# ProScript, read top to bottom

<!-- CONTRACT (binding):
  - PURPOSE: a guided reading of `examples/proscript.prs` — every layer, in source order, with the
    reasoning that the source itself cannot carry. ProScript is the proof that the surface
    language is grown, not built in; this file is where that proof is explained.
  - ProScript is DERIVED FROM the concept, not a second source of truth. Semantics live in
    `konzept.md`, decisions in `decisions.md`. When they disagree, they win — fix this file.
  - Order is load-bearing. Sections here MUST follow the source order of `proscript.prs`, because
    the order IS the argument (capture-at-definition, §5.1).
  - Code blocks are quoted from the source. Keep them verbatim; do not "improve" them here.
-->

Protos starts as a dictionary and 22 core instructions. Everything you would call *syntax* —
assignment, arithmetic, comparison, `if`, `while`, `for`, list and string literals, even comments
— arrives from `examples/proscript.prs`, which is an ordinary Protos program. This document walks
that file in order and explains why each layer sits where it does.

Read it beside the source. Section headings match the source's own banner comments.

**Loading it is two lines of core** (ADR 0058/0059) — the interpreter has no switch for ProScript,
because the language can do it:

```
_read PRS _word examples/proscript.prs
_exec PRS
```

`_word <token>` is what makes that possible before any grammar exists: `"…"` is itself a rule
installed further down this very file, so the loader cannot use it to name its own path. Paths
resolve against the working directory, so examples run from the repo root
(`examples/helloworld.prs` is exactly the three lines above plus a `print`).

## The one rule that fixes the order

A macro **freezes the grammar as it was when the macro was defined** (§5.1, capture-at-definition).
A macro whose body uses surface syntax must therefore appear *after* the rule that installs that
syntax. This single constraint dictates the whole layout of the file:

```
comment rule → assignment → block literal → separator → constants → literals
             → arithmetic macros → arithmetic rules → increment
             → bool primitives → comparison macros → comparison rules
             → logic → conditionals → list literal → for → until
```

Each layer may only use what is already above it. `EQ_M` can write `ACC - OP` because the `-` rule
is already installed; `UNTIL_M` can write `while … do` because `while` is. Move a block upward and
it stops working — not with a syntax error, but by silently capturing a grammar that lacks the
rule it needs.

## Precedence map

Higher binds tighter. Bitwise sits **above** arithmetic on purpose — it avoids C's `a & 3 == 1`
wart.

| prec | rules |
| --- | --- |
| 100 | `if … then … else`, `while … do`, `for … in … do` |
| 95 | `" … "`, `/* … */`, `exec` |
| 92 | `a [ i ]` |
| 91 | `++x`, `--x`, `x++`, `x--` |
| 90 | `( … )`, `{ … }`, `[ … ]` |
| 85 | `lengthof` |
| 81 / 80 | `~`, unary `-`, `until` |
| 72 / 71 / 70 | `&`, `^`, `\|` |
| 61 / 60 | `*` `/` `%`, `+` `-` |
| 50 | `==` `!=` `<` `>` `<=` `>=` |
| 45 | `a ( i ) = v` |
| 40 | `print` |
| 32 / 31 / 30 | `not`, `and`, `or` |
| 10 | `=` |
| 0 | `;` |

The literal rules (95) are a special case: both are nud rules whose head is the leading terminal
and whose single slot is fenced by terminals on both sides. There is nothing for them to compete
with, so the number is **inert** — measured, not assumed. 95 is written anyway because it is the
convention for primary expressions, and it keeps the rule sorted should a literal ever appear on
the left of a led rule.

## Comments come first

```
_type CMT string
_rule 95 _pattern _quote _word /* _bind CMT _word */ _end _end _macro _end
```

`/*` and `*/` appear in no line of the interpreter. They are ordinary terminals that this rule
brings with it, and `_quote` (ADR 0044) hands the rule the raw span between them. The macro is
the empty `_macro _end` — it discards the slot and reduces to nil, which is what makes a comment
an expression that evaluates to nothing. It is written inline because a named `nop` would have to
be defined before this rule, i.e. before `=` exists — and, as it turned out, would then be the
file's only reader of it.

This is the payoff of ADR 0041/0044: **comment syntax with zero interpreter support.** The
tokenizer also strips `//` to end of line (ADR 0047) — that one *is* built in, and BACKLOG 8
tracks its removal.

The two forms are not interchangeable, and the split is deliberate:

- `//` is dropped at the chunking layer, before tokens exist. It is positionless — legal anywhere,
  including mid-block and after a core op.
- `/* … */` is an **expression**. It is legal only where an expression may stand, it is
  single-line, and its text *is tokenized* — so a chunk inside it that starts with a digit must
  still be a valid number (`(ADR 0044)` is a lex error, BACKLOG 12).

## Assignment

```
_type VAR key                       /* lvalue; bindet roh (§4.4) */
_type VAL nil                       /* rvalue-Default (Deref bei Key-Atomen) */
_store ASSIGN_M _macro _store _get VAR VAL VAL _end
_ruleright 10 _pattern _bind VAR _word = _bind VAL _end   ASSIGN_M
```

Written with `_store` rather than `=`, because `=` does not exist yet — this is the rule that
installs it. `VAR` is key-typed, so it binds the *identifier* rather than its value (§4.4); `VAL`
is `nil`, the "anything" slot with exactly one deref. The bare `VAL` at the end of the body is the
result, which is what makes assignment an expression and `a = b = 1` work.

prec 10, not 0: prec 0 belongs to the statement separator, which must bind looser than everything
(ADR 0021).

## Block literal `{ … }`

```
_type BLOCK_M macro
BLOCKLIT_M = _macro BLOCK_M _end
_rule 90   _pattern _word { _binddefer BLOCK_M _word } _end   BLOCKLIT_M
```

`{ e }` is sugar for `_macro e _end`: the `_binddefer` slot parses `e` normally and binds the slice
as a macro (ADR 0019), and the macro reduces to exactly that macro — the same move `IDENT_M` makes
for parentheses. So a block is storable and passable: `x = { a ++ }` puts a macro in `x`, and
`exec x` runs it.

Because the slot is followed by `}`, it parses at the loosest floor — assignments fit inside
(`{ a = 1 + 1 }`, ADR 0020).

It sits this early because the layers below use it: `SEQ_M`, `STR_M` and `LIST_M` are all written
as `{ SLOT }` instead of `_macro SLOT _end`.

**Limit:** exactly one expression. Core ops (`_print 100`) are units, not expressions, and
multi-line bodies fail on the purely lexical segmentation — `_macro … _end` remains the form for
those (ADR 0020).

## Statement separator `;`

```
_type STMT     nil
_type STMTREST nil
SEQ_M = { STMTREST }
_ruleright 0 _pattern _bind STMT _word ; _bind STMTREST _end   SEQ_M
```

`a ; b ; c` chains expressions inside one unit; the result is the last one, like C's comma. Right
associative, so `a ; b ; c` groups as `a ; (b ; c)` and the right slot parses at the loosest floor.

A separator is structurally **infix**, not postfix: a postfix rule (`_bind STMT _word ;`) ends after the
`;`, `led_loop` then sees a nud rule and stops — "trailing token". Which is also why it is a
separator and not a terminator: `a ; b ;` is a ParseError, deliberately (ADR 0021). EOL remains the
statement terminator; `;` extends it to places no newline can go, above all inside `{ … }`.

This used to be `:`, because `;` was the tokenizer's comment character. ADR 0047 freed it.

**Where it does not work:** after a core op. `_print 1 ; /* c */` is a ParseError, because a core
op ends its own unit by arity — the `; …` becomes a fresh unit with nothing to its left. Use `//`
for trailing comments.

## No constants block

There used to be one, holding `ZERO`, `TEMP`, `true`, `false`, `NEGONE` and `nop` before anything
used them. It is gone: `ZERO` and `nop` were never read by a single line of ProScript or by any
corpus case, and `TEMP` needed no initialisation at all — every use writes it before reading it
(`_store TEMP _get VAR`, `TEMP = ACC`), and a store creates the key. Pre-declaring it only put a
`TEMP : value = 0` in the dictionary of every program that never touched it.

What survived moved **next to its first use**, which is where you will meet it below:

- `NEGONE` opens the arithmetic layer, because `NEG_M` and `BNOT_M` are the only readers.
- `true`/`false` open the boolean primitives, because `ISZERO_M` is the first thing that needs them.

`NEGONE` is still built by subtraction rather than written down, because a negative literal does
not lex — a sign is a separate NEG rule, not part of the number (§1.3). `_sub` writes its result
back into its first operand (§6.1), so `NEGONE = 0` followed by `_sub NEGONE 1` is an in-place
decrement. `TEMP` remains a real scratch value, not a slot key; it simply needs no introduction.

## Literals and `exec`

```
_type STR string
STR_M = { STR }
_rule 95 _pattern _quote _word " _bind STR _word " _end _end   STR_M

_type RUNMACRO macro
RUN_M = _macro _exec RUNMACRO _end
_rule 95 _pattern _word exec _bind RUNMACRO _end   RUN_M
```

`"` is a terminal the rule brings, exactly like `/*`. String literals must be installed this early
so that later ProScript lines and every program can use them.

`exec` lifts a macro's result register into expression position — the same way `a + b` captures
`ADD_M`'s result (§9.2, ADR 0018). That is what makes a macro result storable: `x = exec inc`.

## Import

```
_type IMPPATH string
IMPORT_M = _macro _read IMPSRC IMPPATH   _exec IMPSRC   _del IMPSRC _end
_rule 95 _pattern _word import _quote _word " _bind IMPPATH _word " _end _end   IMPORT_M
```

`import "lib.prs"` loads and runs another Protos source. There is no core instruction for it and
no `_load` opcode — it is `_read` composed with `_exec` (ADR 0053), which is why `import` appears
in no line of OCaml. It sits here because the path literal needs the same `_quote` idiom `STR_M`
introduces just above.

**The path is a key, never a literal.** `_read IMPSRC IMPPATH` reads its operands as plain tokens:
core operands are scanned by `Parse.parse_core`, and the Pratt parser never runs there, so a `"…"`
in that position would be two tokens and a word, not a string. Writing `import "lib.prs"` works
because the *rule's pattern* owns the quote and hands the finished string to `IMPPATH`. This is
ADR 0041 being consistent rather than an awkward exception: the core does not know what a quote is.

**Why `_exec` on a string and not a macro body.** A macro body is segmented and parsed in full at
its first activation, under one frozen grammar (`ensure_body`, ADR 0031). An imported file that
installs a rule would therefore not see that rule in its own later units — import would only work
for files that grow no syntax, i.e. exactly the uninteresting ones. `_exec` on a string instead
drives it like a nested top level, unit by unit, so a file can use the syntax it just installed
(`corpus/import-grammar` is the case that pins this down).

**Three consequences worth knowing:**

- The grammar an imported file installs stays installed. Dict, grammar and body-id counter are
  shared, not stacked, so the rule applies to the importing stream's later units too.
- **No idempotence.** A file imported twice runs twice. A load-once register cannot sit on `_read`
  — that must be free to read a data file repeatedly — so the rule is: layer them linearly.
  This becomes a real question only once ProScript itself is split into layers.
- `IMPPATH` and `IMPSRC` are ordinary global keys, so a nested import overwrites them. Harmless:
  `_read` has finished before `_exec` runs, and `_exec` dereferences the value once before driving.
  The trailing `_del IMPSRC` is hygiene, not correctness — without it the full text of every
  imported file would sit in the dict forever, and in every `out.dict` that imports one.

Errors keep their position: a token carries its source name (ADR 0054), so a failure inside an
imported file names that file and its line, not the importer's.

## Arithmetic

```
_type ACC value
_type OP  value
IDENT_M   = _macro ACC _end
ADD_M     = _macro _add ACC OP _end
…
BNOT_M    = _macro _xor ACC NEGONE _end  /* x ^ -1 = ~x (Zweierkomplement) */
```

All eleven macros first, then all eleven rules. They have to be separate passes: the macros use
only core ops, the rules install the syntax the *next* layer will need.

`ACC` and `OP` are declared, not pre-seeded — a type is not program state (ADR 0040). They get a
value when a rule binds them.

### Increment and decrement

```
PRE_INC_M  = _macro _add _get VAR 1 _end
POST_INC_M = _macro
    _store TEMP _get VAR
    _add _get VAR 1
    TEMP
_end
```

Pre (`++x`): increment in place, the **new** value is the result. Post (`x++`): save the old value
in `TEMP`, increment in place, the **old** value is the result. Both bind `VAR`, so both are
lvalues.

Writes happen immediately during evaluation, left to right — not deferred. `a++ * a` reads the
second `a` already incremented (ADR 0016). That is a decision, not an accident.

## Boolean primitives

```
ISZERO_M = _macro
    RES = true                 /* Default; ACC == 0 (Schleife laeuft nicht an) */
    _whilenot0 ACC _macro        /* Trigger genau wenn ACC != 0 */
        ACC = 0                /* break */
        RES = false
    _end
    ACC = RES
_end
```

There is no branch instruction. `if` and every boolean are **one-iteration loops** (ADR 0025-0026):
the default value covers the "loop never starts" case, and the body — which immediately writes the
key to a non-triggering value, i.e. breaks — covers the "loop starts once" case.

`ISZERO_M` and `ISNEG_M` each match the natural test direction of their loop (`_whilenot0` triggers
on ≠ 0, `_whileneg` on < 0), so neither needs a helper NOT. `NOT_M = ISZERO_M` — logical NOT and
"is zero" are the same operation, and it canonicalises on the way.

## Comparison

```
GT_M = _macro
    TEMP = ACC  /* ACC darf nicht selbst in Expressions als OP auftauchen!! */
    ACC = OP - TEMP
    _exec ISNEG_M
_end
```

Float-safe without a ±1 trick, by swapping operands: `a < b` ⇔ `a-b < 0`, `a > b` ⇔ `b-a < 0`,
and `>=`/`<=` are the negations.

The `TEMP` dance in `GT_M`/`LE_M` is the **ACC/OP aliasing rule**: a slot key must not appear as a
bare operand in an expression that binds it. `ACC = OP - ACC` would bind `ACC` for the subtraction
while it is still the left operand. Rescue it through `TEMP` first.

## Logic, short-circuiting

```
AND_M = _macro
    RES = false                /* Default; links falsch -> Ergebnis false, OPD ungenutzt */
    _whilenot0 ACC _macro        /* Trigger genau wenn links wahr */
        ACC = exec OPD
        _exec NOT_M
        _exec NOT_M            /* kanonisieren; nonzero -> 1 , 0 -> 0 */
        RES = ACC
        ACC = 0                /* break (muss die letzte ACC-Schreibung sein) */
    _end
    ACC = RES
_end
```

The right operand arrives as a macro in `OPD` via `_binddefer` and runs **only** when the left one
leaves the answer open (ADR 0019). `ACC = exec OPD` reads the return value after activation, so
the fact that the activated code clobbers `ACC`/`OP`/`OPD` itself does not matter — this part is
nesting-safe.

`and` binds straight to `_whilenot0`'s natural direction ("if left is true, evaluate right"). `or` is
the opposite direction, so **only `OR_M`** needs one helper NOT to flip the trigger. That is the
flip side of `AND_M` not needing one.

`OPD`'s return value is arbitrary (nonzero = true), so two NOTs canonicalise it to 0/1 before it
reaches `RES`. The breaking write to `ACC` is therefore deliberately the **last** body line —
canonicalising after it would set the loop key nonzero again and the loop would run twice.

## Conditionals

```
IF_ELSE_M = _macro
    RUNELSE = true             /* Default; if-Zweig laeuft nicht -> else noetig */
    RUNIF = ACC                /* Bedingung festhalten, bevor der Rumpf ACC klobbert */
    _whilenot0 RUNIF _macro
        RUNIF = 0              /* break */
        RUNELSE = false
        _exec TRUE_M
    _end
    _whilenot0 RUNELSE _macro    /* else-Zweig; nur falls if-Zweig nicht lief */
        RUNELSE = 0
        _exec FALSE_M
    _end
_end
```

One rule covers both forms: the else branch is an `_opt` sub-pattern. When `else` is absent, `_opt`
binds `FALSE_M = Nil` and `_exec Nil` is a no-op (ADR 0015) — so the same macro is correct with and
without it.

`RUNIF` is the loop key, **not `ACC`** (ADR 0046). `_exec TRUE_M` necessarily comes after the break,
and any arithmetic in the then-branch clobbers `ACC` as scratch — the condition would read nonzero
again and the loop would never end. A macro that activates code it does not control needs its own
loop key.

```
WHILE_M = _macro
    ACC = exec EVAL_M
    _whilenot0 ACC _macro
        _exec TRUE_M
        ACC = exec EVAL_M
   _end
_end
```

The condition is an `_binddefer` slot: `while i < 10 do …` writes it bare, and the parser wraps the
consumed slice into `_macro … _end` (ADR 0019), so `WHILE_M` can re-run it each iteration.

## List literal

```
_type LIST listof value
LIST_M = { LIST }
_rule 90 _pattern
    _word [ _rep
        _bindcollect LIST _opt _word , _end
    _end _word ]
_end LIST_M
```

`_rep`/`_bindcollect` gather a variable number of values into a `listof value`. The comma is optional
separator sugar, so `[ a b c ]`, `[ a, b, c ]`, `[ a, b, c, ]` and `[ ]` are all valid.

The macro **reduces to `LIST`**, as `IDENT_M` does to `ACC`: a literal is an expression with a
value, not just a deposit (ADR 0045). Before the `sequences-types` sprint the body was empty,
because a sequence was inert (ADR 0013) and a result value would have been worthless; the idiom
was `[ 1 2 3 ]` followed by `_store S LIST`. Now that the sequence opcodes exist (ADR 0038),
`S = [ 1 2 3 ]` has to carry.

## List access — and why reading and writing use different brackets

```
LIST_LEN_M = _macro  _len LIST  _end
_rule 85 _pattern _word lengthof _bind LIST _end   LIST_LEN_M

LIST_GET_M = _macro  _nth LIST LIST_INDEX  _end
_rule 92 _pattern _bind LIST _word [ _bind LIST_INDEX _word ] _end   LIST_GET_M

LIST_SET_M = _macro  _setnth _get LIST_VAR LIST_INDEX LIST_VAL   LIST_VAL  _end
_rule 45 _pattern _bind LIST_VAR _word ( _bind LIST_INDEX _word ) _word = _bind LIST_VAL _end   LIST_SET_M
```

All three are surface rules over opcodes that already existed (ADR 0038) — no core grows here.

**No scratch key is needed**, even though `_len`/`_nth` follow the ACC/OP idiom and write into
their first operand. The first operand *is* the slot key, and a slot holds a **copy** of the
bound value (sequences are immutable persistent maps, ADR 0037) — so `_len LIST` overwrites
`LIST` with the length, leaves the caller's `a` untouched, and the instruction's own value makes
the macro reduce to the length. The slot key briefly holds an `int` although it is declared
`listof value`; that is invisible, because the next activation rebinds it.

Where the write-back is genuinely load-bearing is `FOR_M`: `ITREM = ITSEQ` then `_len ITREM`
turns the sequence into the countdown that `_whilenot0` tests. Making `_len`/`_nth` pure would
buy nothing here and cost that.

**The precedences are load-bearing.** An access is a primary expression and has to bind tighter
than every operator, which is what 92 and 85 buy. At 50 both were broken in ways that only show
up in real code:

- `lengthof a - 1` became `lengthof ( a - 1 )` — the slot is last in its pattern, so it parses at
  the rule's own precedence, and `-` (60) still folded into it.
- `a [ j ] > a [ j + 1 ]` died at the bind guard. `>` is also 50, so `GT_M`'s `OP` slot parsed at
  50 and `50 > 50` is false: `OP` bound the bare `a`, and the leftover `[ j + 1 ]` then folded
  over the *finished comparison* — a value expression in the getter's sequence slot, which was
  `listof value` at the time (BACKLOG 9). `corpus/nested-loop-slots` pins both.

**The sequence slot is `nil`, not `listof value`.** `LSEQ` deliberately does not coerce. `LIST`
still must, because `LIST_M` builds the literal through `_bindcollect` and that is where element
coercion belongs — but *reading* has no reason to demand a list of values. Making the read slot
`nil` bought three things at once: `lengthof " abc "` and `s [ 1 ]` work (ADR 0039 — a string is
the char flavour of a sequence, and nothing about reading should care), and `[ 10 20 30 ] [ 1 ]`
works, because a `nil` slot accepts a rule expression where a `TSeq` slot rejected it (BACKLOG 9
again). `corpus/sequence-access` pins all three.

Reading is `a [ i ]`, writing is `a ( i ) = v`. That asymmetry is **forced, not chosen**, and it
is worth understanding because it is a property of the whole grammar, not of lists:

- `Grammar.install` prepends a rule under its head token and `led_loop` takes `r :: _`. So **per
  token exactly one led rule is reachable** — the youngest. A setter on `[` would not extend the
  getter, it would delete it; afterwards a plain `a [ 1 ]` dies as `expected terminal "="`.
- `(` was still free on the led side, because `IDENT_M` is a **nud** rule and nud and led are
  separate maps. Grouping is therefore untouched: `( 2 + 3 ) * 4` still yields 20.
- The setter also needs an **lvalue**, since `_setnth` writes a *new* sequence back (ADR 0037).
  The head slot of a led rule comes from `left` and stays a raw key for exactly that reason —
  any slot that goes through `parse` would be swallowed by the getter and then rejected by the
  bind guard as a value expression (BACKLOG 9).

The one-rule version, `a [ i ]` with an optional `= v` tail, parses but cannot be implemented:
the macro would have to distinguish "the `_opt` was empty" from "the value was `0`", and there is
no nil predicate. BACKLOG 14 has the full account, including the two variants that look like they
should work and don't.

`LIST_VAR`/`LIST_VAL` are deliberately their own slots rather than `ASSIGN_M`'s `VAR`/`VAL`: the
rvalue may itself contain an `=`, which would otherwise clobber them mid-rule.

## Iteration

```
FOR_M = _macro
    ITID  = 0
    ITREM = lengthof ITSEQ         // Countdown; _whilenot0 testet einen KEY, keinen Ausdruck
    _whilenot0 ITREM _macro        // kein `while`: sonst waere jedes `while` im Rumpf verschachtelt
        ITCUR = ITSEQ [ ITID ]
        _store _get ITVAR ITCUR    // in den benannten Key schreiben, nicht in den Slot ITVAR
        _exec ITBODY
        ++ ITID
        -- ITREM
    _end
_end
```

No new opcode — the core stays at 21. `for` is the same move ADR 0026 made for `if`: a counting
loop out of `_whilenot0` plus the two access rules. `ITREM` counts the remaining length down *and*
is the loop key.

Two things in there look replaceable and are not:

- **`_whilenot0`, not `while … do`.** Written on top of `while` the macro is shorter and reads
  better, but `while`'s own slots (`EVAL_M`/`WBODY_M`) would then be occupied for the whole loop —
  so every `while` inside a `for` body would be a nested `while`, which is exactly the case the
  limits table below marks ❌. Measured: `examples/bubblesort.prs` breaks, and `corpus/seq-iteration`
  goes from `9` to `3`.
- **`_store _get ITVAR ITCUR`, not `ITVAR = …`.** `ITVAR` is `key`-typed and holds the *name* of
  the loop variable. An assignment would bind `ITVAR` itself as its lvalue and write the element
  into the slot instead of into `x`, leaving `x` undefined.

`ITSEQ` is `nil` for the same reason `LSEQ` is: a rule expression must be able to reach it, so
`for x in [ 1 2 3 ] do …` and `for c in " abc " do …` both work.

## `until`

```
_type FROM value
_type TO   value
_type USEQ listof value
UNTIL_M = _macro
    USEQ = [ ]
    UCUR = FROM
    while UCUR < TO do _macro
        _append USEQ UCUR
        ++ UCUR
    _end
    USEQ
_end
_rule 80 _pattern _bind FROM _word until _bind TO _end   UNTIL_M
```

`1 until 5` builds `[ 1 2 3 4 ]` — half-open, like Kotlin's. The bare `USEQ` at the end makes it an
expression with a value, so it composes: `for i in 0 until 10 do …`.

This is the newest layer and the one that best shows the point of the whole file. It is written in
*surface* Protos — `[ ]`, `while … do`, `<`, `++` — every piece of which was installed by a line
above it. Which is also why it must be last.

## Limits, named honestly

**Nesting.** A rule whose macro needs a slot key to survive across an activation of foreign code
does not nest. The keys are global, so the inner activation overwrites them:

| construct | nests? | why |
| --- | --- | --- |
| `if` in `if` | ✅ | needs nothing after `_exec TRUE_M`; `RUNIF`/`RUNELSE` are provably 0 after every `if` |
| `if` in `while` | ✅ | since `while` got its own `WBODY_M` — see below |
| `for` in `while` | ✅ | `for` touches `ITBODY`, not the `while`'s `EVAL_M`/`WBODY_M` |
| `while` in `for` | ✅ | mirror image of the above |
| `while` in `while` | ❌ | the inner one overwrites `EVAL_M`/`WBODY_M`, which the outer still needs each iteration |
| `for` in `for` | ❌ | `ITIDX`/`ITREM`/`ITCUR`/`ITSEQ` are global scratch |

This is why `FOR_M` uses `_whilenot0` and not `while … do`. Rewriting it on top of `while` is shorter
and reads better, but it would make every `for` inside a `while` a nested `while` — and
`corpus/seq-iteration` would go from `9` to `3`. Measured, not assumed.

The real fix is macro hygiene (konzept.md §11), i.e. frame-local slot keys. Until then the rule of
thumb is: one loop construct per nesting level, `for` and `while` may be mixed freely.

**Scalars have length 1.** `for x in 5 do …` runs exactly one iteration and then fails at `_nth`.
Documented, not caught — ADR 0038 leaves "scalar = rank 0" open.

**Body slots are macro-typed.** Inline `_macro … _end` works; a `{ … }` literal only through a key
(`B = { … }` … `for x in L do B`). BACKLOG 9, and it applies to `if`/`while` alike.

**`while` needs its own body slot.** It used to bind its body to `TRUE_M`, the same key `if` uses.
`WHILE_M` re-reads the body from the dictionary on every iteration, while an `if` in that body
rebinds `TRUE_M` on every activation — so from round two the loop ran the if-branch instead of its
own body, stopped incrementing, and hung. Not an error, a hang: no corpus case had ever noticed.
The body slot is `WBODY_M` now, and `corpus/nested-loop-slots` holds it there. The same trap
applies to any new construct that reuses an existing slot key — the real fix is macro hygiene
(konzept.md §11).

**One led rule per token.** The youngest rule installed under a head token shadows every older one
completely — there is no ordered choice and no backtracking. That is why the list setter had to
move to `( )`, and it is a trap for any future infix rule that wants to share a token. BACKLOG 14.

**Digit-initial chunks inside `/* … */`.** The comment's text is tokenized, so `(ADR 0044)` is a lex
error — a chunk starting with a digit must be a valid number. BACKLOG 12.
