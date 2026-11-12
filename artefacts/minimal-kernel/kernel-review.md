# Kernel review — inventory, purpose, refactoring potential (T-066)

Reviewed 2026-11-12 at commit `1f27fc5` by Fable 5.2: all of `lib/` and `bin/`, and the four
bootstrap sources (`proscript.prs`, `ebnf.prs`, `regex.prs`, `numbers.prs`) as the kernel's
largest client. Working material for `T-036`. The measure is ADR 0153: size is weighed against
usability and understandability, and each op has one purpose. Performance findings are in
`perf-diagnosis.md`.

## 1. Headline

- **The parser knows 60 words**, not ~35: 42 fixed-arity ops in `Parse.core_ops` and 18 special
  forms with a reading rule of their own. Behind them stand 50 opcodes (the three casts counted
  separately; `Mkslot` has no word). Konzept §1.4 still says 28.
- **The op set holds almost no policy.** One word is policy (`_whileneg`, already replaced by
  ADR 0155). Five are irreducible: `_macro` with its closer `_end`, the token quote `_word`, and
  `_store` and `_exec` under `T-036`'s own model. Of the other 54, 43 are pure builders and calculators, 9 change state and
  2 call back into the evaluator. The policy `T-036` wants to move up sits *around* the ops:
  value formatting, the REPL, the corpus runner, error decoration.
- **What makes the kernel large is that every builder is a parser word.** 24 of the 60 words
  only build pattern, slot and rule values.
- **A calling convention already exists.** A core op is a nud rule at the tightest precedence
  with sorted slots, written in OCaml. Six places where an op reads the *shape* of its operand
  node instead of a value are what stands between today's ops and dict-bound primitives (§5).

## 2. Inventory

Classes: **I** irreducible, the reader needs it while reading. **M** mechanism, could be a
dict-bound primitive: *pure* (values in, value out), *clock* (pure but stamps an identity),
*state* (dict, namespaces, grammar, files, stdout), *re-entrant* (activates a macro or drives the
parser). **P** policy, could be Protos code. Uses are token counts in the four bootstrap sources
and in `corpus/*/in.src`.

### Special forms

| word | reads | class | note |
| --- | --- | --- | --- |
| `_macro … _end` | raw tokens up to the balancing `_end` | I | the one quote: a token slice plus the grammar it was read under (`NBuild`) |
| `_end` | — | I | closes five openers in two reading modes, raw (`_macro`) and element list (`_pattern` `_opt` `_rep` `_alt`) |
| `_word T` | the next token, raw | I | one-token quote; the bootstrap names a path with it before any grammar exists |
| `_pattern` `_opt` `_rep` `_alt … _end` | elements as expressions up to `_end` | M pure | variadic only because core cannot write a list; `pel_of_value` already splices one, and `define` calls `_pattern ELEMENTS _end` with one |
| `_bind` `_bindplace` `_bindmacro` `_bindchar` `_binddefer` `_bindbody` `_bindraw` | the next token as the slot name, or `_get X` | M pure | seven words for sort and mode; `_bind* _get X` is the wordless opcode `Mkslot` |
| `_collect` | a following `_collect`, `_bind*` or `_bindin` | M pure | a prefix the parser folds, with a lookahead for `_bindin` |
| `_bindin G X` | one operand, then a name | M pure | a special nud and the opcode `Bindin` |
| `_rule` `_ruleright` | three operands | M clock | their nud arm does what a 3-ary entry in `core_ops` would |

### Fixed-arity ops

| op | arity | class | note | uses |
| --- | --- | --- | --- | --- |
| `_store` | 2 | I under `T-036`, state | target read off the node | 342 / 297 |
| `_del` | 1 | M state | target read off the node | 3 / 108 |
| `_get` | 1 | M pure | in target position matched structurally, never evaluated | 26 / 4 |
| `_local` | 2 | M state | target read off the node | 6 / 10 |
| `_scope` | 1 | M pure | | 2 / 9 |
| `_add` `_sub` `_mul` `_div` `_mod` `_and` `_or` `_xor` `_lshift` `_rshift` | 2 | M pure | `T-036`'s first cut | 68 / 32 |
| `_len` | 1 | M pure | any non-sequence has length 1 | 16 / 40 |
| `_nth` | 2 | M pure | the element of a value, the extended place of a place | 24 / 24 |
| `_setnth` | 3 | M state | first operand read as value and as target | 4 / 8 |
| `_append` | 2 | M pure | | 78 / 37 |
| `_typeof` | 1 | M pure | | 17 / 22 |
| `_int` `_char` | 1 | M pure | | 44 / 12 |
| `_float` | 2 | M pure | builds M·10^E; the cast is `_float X 0` | 2 / 5 |
| `_whilenot0` | 2 | M re-entrant | becomes `_while` (ADR 0155) | 52 / 2 |
| `_whileneg` | 2 | P | exists for `ISNEG_M`; replaced by `_sign` (ADR 0155) | 6 / 2 |
| `_exec` | 1 | I under `T-036`, re-entrant | three meanings; names its stream off the node | 41 / 144 |
| `_activate` `_deactivate` | 1 | M state | | 16 / 104 |
| `_parse` | 2 | M re-entrant | two meanings by operand sort | 3 / 22 |
| `_print` | 1 | M state | how a value prints is policy | 1 / 271 |
| `_input` | 0 | M state | | 1 / 0 |
| `_read` | 2 | M state | target read off the node; feeds the `origin` table | 5 / 119 |
| `_write` | 2 | M state | | 1 / 3 |
| `_chars` `_notchars` `_notword` `_till` | 1 | M pure | | 55 / 25 |
| `_glued` | 0 | M pure | no bootstrap source uses it | 0 / 6 |
| `_cap` | 2 | M pure | capture name read off the node | 24 / 9 |
| `_lexrule` `_lexsplit` | 2 | M clock | | 25 / 17 |
| `_lexskip` | 1 | M clock | | 5 / 1 |

### Kernel without a keyword

- **Lexer:** four whitespace characters, the newline as its own token, and `digit+` as the one
  literal form. `Lex.literal_end` is gone; the float and exponent knowledge `T-036` mentions left
  with `numbers.prs` (ADR 0123). `digit+` stays for the same reason `_word` does: `_rule 5 …`
  must be writable before any grammar exists.
- **Parser:** a unit is a maximal Pratt parse; the newline rules; an operand is one nud atom;
  the static `guard`; rule groups walked in lockstep; the FOLLOW checks at rule build.
- **Dict defaults:** `NIL`, `NIL_KEY`, `EOL`, `BOL`, `EMPTY_STRING`, `EMPTY_LIST`. ADR 0154 adds
  `ERROR`.
- **Policy written in OCaml:** `Oracle.trace_line` (what `_print` streams), the REPL, the corpus
  runner and `--bless`, `--trace` and `--parse-dump`, the value of `--max-depth`, and the error
  decoration in `Eval.drive_stream`.

## 3. Purpose findings

Each with a proposal and its cost to the word count. All are input for `T-036`; none is decided.

| # | finding | proposal | cost |
| --- | --- | --- | --- |
| F1 | `_exec` activates a macro, ignores `Nil`, and drives a string as a nested top level | `_exec M` keeps macro and `Nil`; `_eval TEXT NAME` drives text as the stream NAME | +1 |
| F2 | `_read K P` writes a key so that `_exec K` can find the file again | `_read P` yields the text, like `_input`; import is `_eval (_read P) P` | 0, one operand less |
| F3 | `_parse` matches a lexical rule or parses under a grammar, and reports failure by returning its input | `_match L S` and `_parse G S`; failure throws once ADR 0154 ships | +1 |
| F4 | `_setnth` overlaps `_store` on a path place since ADR 0128 | drop it once targets are evaluated places (R1), or keep it for readable core code | −1 or 0 |
| F5 | slots are built four ways: seven `_bind*` words, the `_collect` prefix, `_bindin`, `Mkslot` | `_collect` becomes an op on a slot value (R3) | 0 |
| F6 | `_float M E` is the decimal scaler and the cast | keep; a plain cast would be a second word for `_float X 0` | 0 |
| F7 | `_end` closes two reading modes | pattern blocks as unary builders over a list leave `_end` to `_macro` alone | 0, four forms become ops |
| F8 | `_rule`/`_ruleright` and `_lexrule`/`_lexsplit`/`_lexskip` each name a variant of one constructor | keep: every name is one purpose | 0 |
| F9 | `_len` of `Nil`, a macro or a rule is 1 | RunError outside scalars and sequences, or keep "rank 0" on purpose | 0 |
| F10 | `NIL_KEY` is used by two corpus cases and nothing else | drop the default | −1 default |
| F11 | `_glued` has no user outside the corpus, and threads through ~95 lines of `parse.ml`, `grammar.ml` and `build.ml` | ask whether ProScript should use it (`a[i]` against `[list]`); otherwise it is a candidate | 0 or −1 |
| F12 | `_activate` is global and permanent: a rule activated in a function body outlives the call | `T-070` | — |

- **F1 and F2 are one finding.** `_read` remembers `origin[K] = path` so that `_exec K` can name
  the stream after the file and resolve relative paths against it (ADR 0061, 0099). That couples
  two ops through a side table keyed by a *key name*. It is why `_read` must stay an effect op,
  why `import` cannot use a `local`, why `exec` inspects its operand node, and why every dict
  write goes through `Build.set_mem` to clear the entry. With the name passed as a value, the
  table, `exec_named`, the funnel's second duty and the node inspection all go.
- **F3:** both halves decline in-band, the lexical one even when an action returns its own text.
  A caller cannot tell "no match" from "matched and yielded the text". ADR 0154 gives failure a
  channel.
- **F4:** `arr[2] = a` already runs as `_nth` on a place plus `_store _get`. `_setnth` differs
  only in yielding the old element.
- **Loops:** `_whilenot0` as loop, conditional and `break`, and `_whileneg` as a sign test, are
  settled by ADR 0155. Their cost today is measured: an `if` is 19 activations, an `if … else` 36.
- **Word count:** 60 today. ADR 0154 and 0155 make it 63 (`_if`, `_catch`, `_throw`; `_while`
  and `_sign` replace two). F1 and F3 would make it 65, F4 64.

## 4. `T-036` against the present state

- **"~35 keywords"** is 60 words (§1).
- **The three extent modes** have changed. `_quote` left the kernel (ADR 0151). Today a slot's
  extent is found by precedence (`_bind*`, `_binddefer`) or by token balance up to the terminal
  behind it (`_bindbody`, `_bindin`, ADR 0110), and a literal's extent is a lexical rule's match
  (ADR 0143, 0144). `_bindin` additionally re-chunks its slice under another grammar.
- **`_raw` has one consumer.** Strings are lexical rules, and a pattern block reads *evaluated*
  elements, so neither is a builder over raw tokens. What remains is `_macro` and the two slot
  modes that already wrap a slice as one. A raw value form would add a value sort and a type id
  for that one builder, unless "code as a value a program computes on" is itself a v1.0 goal.
- **"Arguments pass through dict keys"** no longer holds. A rule's slots bind in the activation's
  own namespace (ADR 0101). `T-030` and `T-034`, named as prerequisites, shipped in
  `activation-scope` and `core-hygiene`.
- **The error row** is settled by ADR 0154: `_catch`/`_throw`, kernel errors as
  `[KIND, MESSAGE, WHERE]` thrown to `ERROR`, `try` as ProScript policy, unwinding in place of
  ADR 0032. `_fail` and `_try` are not ops.
- **Comments** are `_lexskip` rule values that ProScript activates and registers (ADR 0149), so
  the unload takes them, and `comment O C` makes one that stays. Which layer activates the default
  ones is `T-053`'s question, not the kernel's.
- **The lexer's number grammar** is `digit+` and nothing else. The bullet is done.

## 5. What blocks dict-bound primitives

A primitive bound in the dict receives values. Today six places read the operand *node*:

1. `target_of`: `_store`, `_del`, `_local`, `_read`, `_setnth` and `_cap` take their target from
   `NKey` or `NCore (Get, _)` structurally.
2. `exec`: derives the stream name from `NKey` or `_get`.
3. `Mkslot`: `_bind* _get X` matches a literal slot template.
4. `eval_unit`: a unit that is a bare key derefs.
5. `guard`: the static sort check judges literals and inline macros by node kind.
6. Each op picks per operand between `value_of` (deref) and `eval_node` plus `coerce T`.

Points 1 and 6 are the calling convention. A rule already states per slot whether it wants a
place or a value (`_bindplace` against `_bind`), and `coerce` already resolves both. `NKey`
evaluates to a `Place`, and so does `_get`, so "the target is whatever evaluates to a place" covers
every legal target of today and is what konzept §1.4 states as the rule. With that, a core op is a
nud rule at `Grammar.tightest` whose slots carry sorts and whose body is native. Point 2 goes with
F1/F2, point 3 with R3. Points 4 and 5 are the evaluator's and the parser's own and stay.

Two constraints from the measurements. A rule reduction that runs a body costs one activation
(~0.5–0.7 µs and two namespaces), so a native body must be applied without a frame, as `NCore`
is today. And reaching a primitive assembler-style (`_store` into argument keys, then `_exec`)
multiplies core ops per operation; the rule form does not.

## 6. Refactoring potential

Rated for gain and risk. None is applied in this sprint.

| # | what | gain | risk | ticket |
| --- | --- | --- | --- | --- |
| R1 | effect-op targets are evaluated places: `target_of` reads a value, not a node shape | high: unblocks primitives under either model, removes a second operand resolution | medium: error cases widen, evaluation order must hold | `T-072` |
| R2 | macro bodies are token arrays and `NBuild` holds the bare slice | medium: removes the synthetic `_macro … _end` wrapper that `defer_wrap`/`wrap_body` add and `make_macro` strips, and six list↔array conversions; is the code shape of `_raw` | low–medium: tests build macro records by hand | `T-073` |
| R3 | one path builds a slot: `_collect` as an op on a slot value | medium: `collects_before_bindin` and `read_collect` leave the parser, F5 | medium: slot literals stop being parse-time constants | `T-074` |
| R4 | opcode classes as types, one op table | medium: four "not an X opcode" arms and ~25 unreachable arity errors go, `_rule`/`_ruleright` fold into the table, a new op touches one place | low, compiler-checked. Pointless if `T-036` replaces the opcode type with primitive values | `T-075` |
| R5 | namespace lookup without rehashing | high: −27 to −30 % run time in the spike | low | `T-069` |
| R6 | `Eval.rechunk_rest` repeats `Parse.rechunk` | low | low | in passing with R2 |
| R7 | errors as structured values, not strings: `Located`, the `" (line "` substring scan in `has_line`, the appended "parsed here on first activation" note | medium | medium | lands with ADR 0154 in the kernel build |
| R8 | primitives out of `eval.ml` (1058 lines: evaluator, driver, every op, file I/O); the dict out of `build.ml` | medium: the pure 43 need nothing from the evaluator once they take values | a module-map change, so a decision | `T-036` |

- **R1 first.** It is valid under both layer models and is the smallest change that makes an op
  expressible as "sorted slots plus a native body". `target_of`'s cast arm (`_store _float A 0 5`
  writes `A`) has no user in the corpus, the examples or the tests; it dates from the write-back
  ADR 0072 removed.
- **R2** is the code shape of `_raw` and prepares F7, whichever way question 2 below goes.
- **R4** depends on the outcome of `T-036`, so its ticket does too.
- **Module seams noted, not ticketed:** `Lex.is_end_opener` is parser knowledge in the tokenizer;
  `Parse.literal_hook` is a forward reference into the evaluator; `Oracle.trace_line` formats
  every `_print` of a plain run from inside the corpus-conformance module; `bin/main.ml` repeats
  `read_file`/`write_file`. Each is a module-map question for R8.

## 7. Open questions for `T-036`

1. **Calling convention:** native bodies behind rules (§5), with R1 as its precondition, or
   another form?
2. **`_raw`:** a value form with one consumer, or `_macro` as syntax (§4)? This is most of the
   difference between `T-037` and `T-038`.
3. **Pattern blocks:** stay variadic `_end` forms, or become unary builders over a list (F7)? The
   second needs a way to write a list in core.
4. **F1–F4, F9–F11:** which splits and drops to take.
5. **Where `_if`, `_while`, `_sign`, `_catch`, `_throw` live** (kernel, primitive, `core.prs`), as
   ADR 0154 and 0155 leave open. `_while`, `_if` and `_catch` are re-entrant, so as primitives
   they need the evaluator; `_sign` and `_throw` do not.
6. **Rule lifetime** (`T-070`): if activations end with a scope, that is a kernel mechanism and
   changes `Frame.propagate`.
7. **Performance budget:** which figure of `perf-baseline.md` the build must hold, given that
   `T-069` and `T-071` move it independently of the model.
8. **Module map:** R8.

## 8. Drift found on the way

For whichever run next touches these files.

- Konzept §1.4: "28 Opcodes" and the op list (no `_get`, casts, pattern atoms, lexical rules).
- Comments that still describe rule building as installing (before ADR 0152): `eval_lexrule`'s
  header, `Grammar.current`'s, `build.ml`'s header and section title, and `rv`, `lv`, `macro`
  and `RuleV` in `types.ml`.
- `target_of`'s comment cites the cast write-back.
- `Frame.chain` has no caller outside the tests.
