# Decisions — sprint kernel-build

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0165 — `_glued` leaves the kernel for the build

- **Ticket:** `T-078`, settled in the sprint planning; amends 0131, 0145, settles 0158's open point provisionally

`_glued` has no user in the bootstrap sources, six corpus uses, and ~95 lines in `parse.ml`,
`grammar.ml` and `build.ml` (kernel review F11). Against that stands a real surface need: telling
indexing `a[i]` from a list argument `f [list]` by spacing, which ProScript has both of (a led
rule on `[` and a list literal) and today resolves without it.

Decided: remove it for the kernel build, without a verdict on the need. The removal is one commit
with nothing else in it, so a `git revert` restores it onto whatever kernel stands then; a stash
was rejected as unversioned and easily lost. Whether it returns, as a kernel word or through the
lexical layer, is `T-085` after `T-038`.

Removal commit: `17219ec` (`refactor: remove _glued`).

## 0166 — The details of the throw channel

- **Ticket:** `T-082`, settled in its spec (`spec_catch-throw.md`); refines 0154, supersedes 0032

ADR 0154 fixed the mechanism and left the details open. Four of them are settled here.

- **Tag equality is structural, with identity for code.** The kernel has no equality op of its
  own, so `_catch` defines one. Numbers, chars, strings, lists, `NIL` and keys compare by value; a
  macro by its body id; a rule, a pattern and an NT by identity. Comparing by value lets ProScript
  draw fresh tags from a plain counter. Comparing code by identity means two equal-looking blocks
  are never the same target.
- **`ERROR` is the string `"ERROR"`.** It is a dict default and overridable like `NIL`. It stays
  readable in a dump, and a user may throw to it by name.
- **A kernel error is converted once, in the innermost running frame.** The ~130 raise sites keep
  raising the four OCaml exceptions. The innermost frame's handler turns them into a throw while
  the stack is intact, so WHERE is formatted at the throw (0154), and `Located` / `has_line` (kernel
  review R7) go. Frames pop on unwind; 0032's "no pop on the error path" is superseded.
- **The fallback printer sits in `drive_frame0`.** An uncaught `[K, M, W]` leaves as the OCaml
  exception of K, so the CLI, the REPL, the tests and the corpus classes see what they saw before.
  Any other uncaught value is a RunError naming the value.

## 0167 — ProScript `return` waits for the kernel build; `break` and `try` ship now

- **Ticket:** `T-082`, settled after its package 4 spike; refines 0154, opens `T-086`

ADR 0154 puts `return`, `break` and `try` in ProScript over fresh per-activation tags. The spike
found that `break` and `try` work on today's ops. A loop rule's raw body declares the loop's tag
in the caller's innermost scope, which is where the loop body runs (0104). `try` binds its error
variable the same way and needs only the fixed tag `ERROR`.

`return` does not work on today's ops. `define` would have to wrap the body in a `_catch`, and
both routes fail. A wrapper macro as the rule body breaks recursion, because the user's body parses
under its own capture from the `define` line, before the rule exists (0113). Capturing the body's
text so the wrapper can re-read it is a BuildError, because `_bindbody` may not sit inside a
`_cap`. A kernel route (a native macro that runs a rule body under a catch, or a capturable body
slot) belongs in `T-038`'s restructure, where rule bodies change shape anyway. Building it now on
the opcode structure would be done twice. `return` is therefore `T-086`, after `T-038`.

The cost of `break` is one raw rule frame, one activation and one `_catch` per loop. Bubblesort
n=200 measured +2 % (1.147 s against 1.122 s).

## 0168 — The details of the purpose splits

- **Ticket:** `T-083`; refines 0158

- **`_eval TEXT NAME` takes NAME as a path.** NAME resolves like a `_read` path. The stream is
  labelled `<resolved NAME>` and driven from its dirname. So `_eval (_read P) P` is today's import,
  with its error label (0061) and relative-path base (0099), without the `origin` table. A
  label-only NAME would break nested imports from another directory. For a name that is no file,
  the dirname is the current base, which is harmless.
- **`_parse` throws on no-match only.** A lexical rule's pattern that does not cover the text
  raises `ParseError`. A match yields the action's value, and the text for no action or a `Nil`
  action. An action that yields its own text is a match, which is the distinction 0158 asks for,
  even though the lexer reads the same value as a decline. `_parse` catches nothing. A grammar
  failure and an error from an action run during the parse take the one throw path of 0166.
- **`NUMBER_PARSE_M` rethrows what is not a `ParseError`.** Only "not a number" falls back to the
  text, so a fault in `NUM_LIT_M` still surfaces.
- **`_setnth` goes without its replacement in core.** 0158 assumed `_store (_nth X I) V` replaces
  it. In core it does not, because `_nth` dereferences its operand, so only a rule slot hands it a
  place. `regex.prs` builds `RX_ON` in append order instead, and corpus cases write through a local
  `put` rule. How core addresses an element is `T-087`, settled with `T-038`.

## 0169 — Native macros as prim records; `_macro` as a rule needs a wider body balance

- **Ticket:** `T-084`; refines 0157, 0159, 0161

- **The `opcode` type goes.** An op is a `prim` record: parser word, dict name, operand sorts
  (value, place, raw) and `run : value list -> value`. `NCore` holds the record and a
  native-bodied rule calls the same `run`, so an op's semantics live once, in `native.ml`. Keeping
  `opcode` would have kept a 45-arm variant, a forward reference from `eval.ml` into the δ-set,
  and `T-075`'s reason to exist. Exhaustiveness is lost only where nothing could be missed, since
  each op is one table entry. `T-075` closes.
- **A native body receives values,** each slot value coerced once more by the prim's operand sort.
  `_while K M` reads M once and `_if` evaluates both branches. Both were node readers before. The
  corpus measures the change.
- **The dict defaults move to `defaults.ml`,** which pre-fills one `__NAME__` native per δ-op.
  The dict dump hides them.
- **Spike: `_macro` as a rule keeps build-once and its parse cache** (the slot's `NBuild` is
  memoised in the cached `NRule`), **but a body slot balances only its own head.** A rule closing
  on `_end` is cut by a nested `_pattern … _end`. `T-038` either widens the balance to every opener
  closing on the same terminal or keeps `__macro__` visible.
- **`__KEYS__` and `__STR__` move to `T-053`,** their only consumer.
- **Settled while building:** operands resolve strictly left to right, so `_store`/`_local`
  evaluate the target before the value; `_nth`'s first operand derefs (a value, not raw);
  `_while K M` with a literal K is a RunError (`expected a place`). The eager `_while`/`_if`
  operands shift macro ids in the dump and nothing else. A native-bodied rule costs ~2.5 % over
  `NCore` on bubblesort; the build is still below its pre-`T-084` figure.

## 0170 — The reader forms keep `_` names; the binary loads `kernel/prelude.prs`

- **Ticket:** `T-038`; amends 0100, 0161

- **The reader forms keep their `_` spelling.** `_macro … _end`, the pattern blocks, `_word`, the
  `_bind*` literals, `_bindin` and `_collect` stay parser words as they are written today. Only
  `__rule__`, `__ruleright__` and `__activate__` are `__name__` syntax, used by the prelude alone.
  Making the reader forms prelude rules would need a body slot that balances every opener closing
  on the same terminal (ADR 0169's spike), new natives for a pattern from a list and for slot
  building, and slot names read through a rule — the largest risk in the build for no behaviour
  gain. Renaming them to visible `__macro__` would rewrite every `.prs` file and corpus input.
  `T-079` revisits them as natives carrying their pattern.
- **The prelude is a file beside the binary, `kernel/prelude.prs`.** Once `_eval` is a rule, no
  program can load the file that defines it, so the binary drives it before every program, the
  REPL and every corpus case (`--prelude PATH` overrides, `--bare` skips). A file rather than an
  embedded string keeps it editable without a rebuild. "Prelude" was chosen over `core` (close to
  "core op") and `bootstrap` (taken by `T-079` and by ProScript as the bootstrap program). ADR
  0058 stands: ProScript is still loaded by the program.
- **The budget was already missed before `T-038`:** bubblesort n=200, August shape, measured
  2026-11-23 in one session: August `efc1938` 0.475 s (load 0.031 s), `f19e321` 0.764 s (load
  0.222 s). Two thirds of the gap is the ProScript load. The spec records it so the close
  measures against a known start.
- **Settled while building:** a prelude rule's slots are `_bindraw`, since the native coerces each
  value by its own operand sort and a `_bind` slot would deref twice. A native-bodied rule over
  plain raw slots takes a fast path in `eval_node`; the generic `NRule` path cost ~40 % on
  bubblesort. `_OP_PREC` is `max_int`. `_get` and `_collect` stay parser-built where the reader
  needs them (`_bind _get X`, the collect slot). At the close the budget is missed by 1.56x
  (0.775 s against August's 0.495 s), so `T-077` is scheduled.

## 0171 — `_nth` on a key yields the element's place

- **Ticket:** `T-087`; refines 0128, 0168

- **`_nth`'s first operand is resolved raw.** On a key or place holding a sequence it yields the
  element's place `X [I]`, so `_store _nth X I V` writes one element without a rule, which is what
  0158 assumed when it dropped `_setnth`. The index is checked at once, so `_nth A 3` past the end
  is still an error where it stands, not where the place is read. On a sequence value, such as a
  call's result, it yields the element as before.
- **Aliases keep their meaning.** A key holding a place (`_store U _get _word S`, a raw-bound
  getter lead) extends that place unread, as 0128 has it. An element that is itself a place, as in
  a `_bindraw`-collected list, is yielded as that place, so reading it still reads the key it
  names. Without that, `regex.prs` saw raw keys where it expected their values.
- **Rejected:** an explicit place constructor (a second spelling for what `_get` already yields)
  and leaving element writes to rules (every core program needing an element write would carry the
  `put` rule). Also measured and rejected: `_nth` without the alias and raw-key cases, which broke
  105 of 150 corpus cases.
- **Follow-ups done here:** `regex.prs` fills `RX_ON` with 24 defaults and writes slots 2, 3, 5, 23
  by index again; `sequence-core`, `string-as-chars` and `string-iteration` write with
  `_store _nth` instead of a local `put` rule. Cost: bubblesort and matrix_mul 3–6 % slower in one
  session, at the edge of the noise band.

## 0172 — ProScript `return` over `_catching K M`

- **Ticket:** `T-086`; refines 0154, 0167

- **The obstacle is reach, not the catch.** A rule body runs in `Act :: caller env`, and `_rule`
  drops the body's site, so a wrapper that `define` builds cannot reach its function's body at run
  time. A body it did reach would still lack self-sight (0113), which covers the rule's own body
  only.
- **`_catching K M` puts the catch on the body itself.** Like `_scope M`, it yields a flagged copy:
  every activation opens a scope, declares K with a fresh tag and catches throws to it. The flag
  survives `build_rule`'s self-sight copy, so `define` passes `_catching RETURN_TAG BODY` and
  recursion keeps working. `macro.scoped` becomes `Unscoped | Scoped | Catching of key`.
- **Tags are kernel strings `"catch#N"`.** An int from a kernel counter would equal one of
  ProScript's `NEXT_TAG` ints, and a `break` inside a function inside a loop would then be caught
  as that function's `return`.
- **Rejected: lexical rule bodies** (`_rule` keeps the site, a rule body runs in `Act :: site`).
  Measured: corpus 54/150. ProScript's raw-body rules (`for`, `while`, `try`, `define`, `rule`)
  declare their variables, tags and activations in the caller's scope on purpose (0104, 0163), and
  the 25 compound-assignment rules built in a `for` loop withdrew with its scope. Recursion would
  still need a recapture op. **Rejected: a recapture op** with per-`define` global body keys and a
  wrapper built from source: two mechanisms for one job.
- **`break` stays as it is.** Its tag belongs to the caller's scope, where the loop body runs, not
  to an activation of its own.
