# Backlog — Protos

Known, understood, deliberately deferred work. One entry per item: what it is, why it is not done,
and what it is entangled with. Not a wishlist — an entry earns its place by being *decided to wait*.

Distinct from the neighbouring docs: `docs/decisions.md` records what was decided, `AGENTS.md`
records the current sprint, `artefacts/{sprint}/` holds one sprint's working papers. This file is
the cross-sprint carry-over.

**Ordering note:** items 1–3 are one knot, not three independent tickets. ADR 0028 and 0023 both say
so explicitly ("should be decided together, not piecemeal"). Item 1 is the entry point; deciding it
alone and building it would prejudge 2 and 3. **Item 8 hangs off the same knot** — it is the last
step of the same programme (dissolve every pre-assigned character down to whitespace, AD-8), and it
is only safe once 1–2 have landed.

---

## 1 — Runtime block delimiters (`_delim { }`), multi-line `{ … }`

- **Effort:** M · **Blocked on:** a design decision, not on code
- **State:** the mechanism is ready. `Lex.cursor`/`next_unit` (ADR 0033) pull one unit at a time, so
  a delimiter registered by the prelude now arrives *before* later units are segmented — the exact
  circularity ADR 0020 named as its limit (iii). What is missing is only the table itself:
  `is_block_opener`/`is_end_opener`/`core_arity` are still hardcoded lists in `lib/lex.ml`.
- **Why deferred:** three viable mechanisms, none obviously right, and the choice writes new
  *language surface* into a core whose whole thesis is minimality (ADR 0026):
  - `_delim OPEN CLOSE` as a meta head — explicit, but grows the core and adds a third piece of
    global runtime state next to the dict and the grammar.
  - derive it from the grammar (any `_word { … _word }` rule is a block) — no new syntax, but ADR 0020
    already called this "too magic", and rules with an accidentally matching shape become blocks.
  - parser-driven continuation (pull the next line when a parse ends incomplete) — no new syntax at
    all, but segmentation becomes deeply grammar-dependent and every real syntax error swallows the
    rest of the file before it is reported.
- **Entangled with:** ADR 0020 (limit iii), ADR 0028, and — the reason it was parked rather than
  decided — the **future function syntax**. Whatever shape a function body takes will lean on block
  delimiters, so committing to a delimiter mechanism now would silently commit to a function shape
  later. Decide the two together.

## 2 — EOL loses its privileged status

- **Effort:** M–L · **Blocked on:** item 1, and a language decision
- **State:** ADR 0021 justified EOL-as-instruction-boundary with `Lbl` holding unit indices and
  `_brz`/`#jmp` setting the instruction pointer. That mechanism is gone (ADR 0027 says so in its own
  consequences). Nothing structural defends EOL any more; a grammar-aware segmenter would make "runs
  to end of line" a *default* rather than a law, allowing multi-line expressions and rule definitions.
- **Why deferred:** the open question is not how, but *what terminates a unit instead*. Answering it
  before item 1 fixes how blocks are recognised would be answering it twice.
- **Knock-on:** `tok`'s `TNL` pseudo-token (ADR 0005) exists only to keep line boundaries alive
  through raw macro bodies. If EOL stops being load-bearing, TNL can shrink or go.

## 3 — The rest of Quirk 3: core ops are units, expressions are expressions

- **Effort:** M · **Blocked on:** nothing technically — see the ordering note
- **State:** ADR 0023 (`proposed`) restated the residue after the statement separator shipped:
  `x = 1 : print 5` works, but `i = i - 1 : _print i` is still a ParseError, because `_print i` is
  dispatched by `Lex.core_arity` self-segmentation and never reaches the Pratt parser. Two routes:
  - **(a)** via item 1 — a `{ … }` block that may span lines can hold *units*, covering half the gap
    without touching the category split.
  - **(b)** tear the category boundary down: `nud` falls back to `parse_core` on a core-op head and
    `node` gains an `NCore` form. This one was **never blocked by the jumps** and is independently
    doable; it is held back only to avoid deciding the knot piecemeal.
- **Entangled with:** ADR 0023, ADR 0020, item 1.

## 4 — Macro bodies parse live (drop the body-parse freeze)

- **Effort:** L · **Blocked on:** an ADR; deliberately closed for now
- **State:** the top level parses live — unit *i* sees the grammar unit *i−1* installed. A macro body
  does not: `ensure_body` segments and parses the **whole** body at first activation under the
  macro's frozen `cap`, and caches it in `macro.parse` forever. Making bodies live means dropping
  both the freeze and the unconditional cache.
- **Why deferred:** it is not a refactor. Dropping the freeze without the cache gives *first
  activation* freeze — order-dependent and strictly worse. Doing it properly needs a gv-versioned
  per-macro cache, i.e. reinstating the invalidation machinery ADR 0030 just deleted, plus
  `--parse-dump` coverage for body parses (otherwise the new surface has no regression net).
- **Decided against, for now:** ADR 0031 kept the `cap` freeze precisely because it is what allows
  `macro.parse` to be one cache with no invalidation. Reopening this is a sprint, not a cleanup.

## 5 — Collapse the `body` record (housekeeping)

- **Effort:** XS · **Blocked on:** item 4
- `type body = { units : unit_parse array }` is a one-field record. Collapsing it to the bare array
  is trivial — and pointless to do now: if item 4 ever lands, `body` becomes a cursor with more
  fields and the collapse is undone. Listed so nobody "cleans it up" in isolation.

## 6 — `_unpack` / `_unpackmacro` (Token-Splicing)

- **Effort:** `_unpackmacro` S, `_unpack` L · **Blocked on:** the sequence/string type; `_unpack`
  additionally on an ADR of its own
- **`_pack` is gone — do not resurrect it.** The original sketch had three parts, the first being
  `_pack … _end` to collect quoted tokens into a string sequence. That is exactly what the `_quote`
  pattern element does (sprint `sequences-types`, AD-8), and it does it *better*: `_quote` takes its
  delimiters from the grammar, whereas `_pack` would have been a core head — i.e. one more
  pre-assigned mechanism in a language whose thesis is that none should be. `_unword` fell with it:
  it only existed to rebuild the number/word classification a tokenising collector would have thrown
  away. What remains of it is string→number, which `_read` needs anyway and which is not a meta
  feature.
- **State:** the remaining two are sketched, not designed. `_unpack <key>` feeds a token sequence
  back into the parser, `_unpackmacro <key>` turns one into a macro value. Together with `_quote`
  they close the loop between the sequence type and `macro` — a program could compute its own
  syntax, the self-extension thesis taken to its end.
- **Why deferred:** the two halves have very different costs and must not be taken as one item.
  - `_unpackmacro` is now **nearly free**: strings and the `_word` unification (item 7) both
    exist, and a macro already *is* a `tok list` — so this is a conversion, not a mechanism.
    One opcode. Nothing blocks it any more except deciding to spend the sprint.
  - `_unpack` re-enters the **parser** at runtime and is the risky half: which grammar version
    applies, and §1.2 forbids a unit from influencing its own parse. Own ADR, not a feature.
- **Not a replacement for `_binddefer`:** `_binddefer` works at *parse* time on a **precedence-delimited**
  slice — exactly what a raw token scan cannot do (konzept §3.4b: `a and b or c`). `_unpackmacro`
  works at run time on a finished sequence. Different problems.
- **Entangled with:** the `_t` → `_word` unification (item 7), the sequence type, and §7.2 (Wand) —
  computed syntax is precisely the observability the triviality result is about.

## 7 — ~~`_t` → `_word`: a terminal *is* a string~~ — done

Built in sprint `file-io-names` (ADR 0056, 0059, 0060). Kept as a stub because items 6, 9, 10 and
11 point here. **Split in two at build time:** the `Term` value constructor and the `TTerm` slot
type left the model, and `_word` gained a core-operand form plus a nud — but the **`PTerm` pattern
element stayed**. The half that does not work is a bare `"foo"` inside a pattern: pattern bodies
are read by `Build`'s meta cursor, which never runs the grammar, and `"…"` has been a grammar rule
since ADR 0041. What follows for item 6: `_unpackmacro` is now as cheap as predicted, since
token↔string is trivial.

## 8 — Drop `//` from the tokenizer; comments become grammar

- **Effort:** S (the deletion) · **Blocked on:** items 1–2, not on code
- **State:** `/* … */` **exists** — an ordinary prelude rule whose macro discards its slot, built
  on `_quote` (ADR 0044). The lexical comment is no longer the only way to write one. Deleting the
  case from `lib/lex.ml` is three lines. It moved `;` → `//` in ADR 0047 so that `;` is free for
  the grammar; that renamed the privilege without removing it, and this item is the removal.
- **Why deferred:** `//` is consumed at the *chunking* layer, before tokens exist, so it is the one
  privilege a grammar-aware segmenter cannot rescue — a `//` inside a quote is gone before `_quote`
  can see it. But a grammar comment is a *unit*, and until items 1–2 land, a unit ends at the
  newline: `/* … */` could not span lines and could not sit mid-expression the way `//` does today.
  Deleting it before that trades a working comment for a worse one.
- **Payoff:** after this, the tokenizer knows **only whitespace** — the one character AD-8 shows to
  be genuinely irreducible. That is the end state the "no pre-assigned character" principle names.
- **Entangled with:** items 1–2 (both), AD-8. The three together are one sprint, not three.

## 9 — The static bind guard predates typed data

- **Effort:** S · **Blocked on:** a decision about what diagnosis is worth
- **State:** `Parse.guard` (§4.2) says a *value expression* (`NLit`/`NRule`) binds only to a
  `value`/`nil`/`char` slot. That was exact while every expression result was a number. Since
  ADR 0036 a rule expression can produce a **sequence**, so `outer[ inner[ 1 ] ]` — a sequence
  literal nested directly in another — is a `ParseError` even though it is well-typed. The
  workaround is a key: bind the inner sequence first, then name it (covered by the
  `nested sequence` unit test).
- **Why deferred:** the fix is one line — treat `NRule` as statically unknown, like `NKey`, and
  let the runtime `coerce` decide. But that line also **removes a good error**: `1 + 1 = 5`
  currently fails at parse time because a rule expression cannot bind to the key-typed lvalue
  slot; afterwards it would fail at runtime instead.
- **The proposed compromise is dead — measured 2026-08-15.** This entry used to recommend
  narrowing the guard to "a rule may produce data (`value`/`char`/`seq`) but not a meta value
  (`key`/`macro`/`pattern`/`nt`)". That shape does not work: **`{ … }` legitimately produces a
  macro.** `BLOCKLIT_M` reduces to its `macro`-typed `BLOCK_M` slot, so the block literal is a
  rule whose result *is* a meta value — and the narrowing would keep it forbidden forever.
  Concretely, `if 1 > 0 then { 7 } else { 9 }` is a `ParseError` today in **both** branches,
  because `TRUE_M`/`FALSE_M` are `macro`-typed; the only way to write a branch is
  `_macro … _end`. ProScript's own block-literal rule is therefore unusable at the site it was
  built for.
- **What the one-line version actually buys (prototyped, then reverted):** `{ … }` binds in both
  branches; the suite stays green (45/45 corpus, 143 unit tests); `1 + 1 = 5` degrades to
  `RunError: expected a key (lvalue slot)`. Note that it does **not** fix this item's own
  motivating case — `[ 1 [ 2 3 ] ]` merely moves from a ParseError to
  `RunError: expected a value`, because the inner literal still meets a `value`-typed element
  slot. So the argument for the change is the block literal, not the nested sequence.
- **Decision 2026-08-15: not now.** Left as it is deliberately; the shape of the answer depends
  on where a slot's sort comes from at all, which is item 11's question. Decide the two together.
- **Entangled with:** ADR 0036 (which created the case), §4.2, item 7 (done — `term` has left the
  meta side of that line), and above all **item 11**: if the slot sort moves into the pattern,
  the guard's question changes shape entirely.

## 10 — Strict separated-list syntax (`[ (v (`,` v)*)? ]`)

- **Effort:** M · **Blocked on:** nothing technically; it is three pieces of new construction
- **State:** ADR 0016 was closed `accepted` in `sequences-types` — the comma stays **optional**
  separator sugar, so `[ a b ]`, `[ a, b ]` and `[ a, b, ]` are all valid and nothing rejects a
  malformed list. The strict grammar needs an **optional leading value**, gated by "a value
  follows" (FIRST/FOLLOW), which `_opt` cannot express: it is terminal-gated on purpose, for
  LL(1) (ADR 0014).
- **The three pieces**, itemised so the next attempt starts from a shape:
  - a FIRST-gated sub-pattern construct, `_end`-closed per project convention — a *fourth*
    pattern element next to `_opt`/`_rep`/`_quote`
  - concatenation of several `_bindcollect` slots sharing one `dst`; [eval.ml:227](lib/eval.ml:227)
    currently lets the last write win
  - an absent `_opt` binding an **empty sequence** rather than `Nil` for collect slots
- **Why deferred:** none of the three got cheaper from anything `sequences-types` built, and the
  sprint's meta-layer budget went to `_quote` and the token spans. Adding a fourth pattern element
  in the same sprint is the sprawl ADR 0022 warns about by name.
- **Entangled with:** ADR 0016, ADR 0014, and item 7 (`_t` → `_word`) — if a terminal becomes a
  string, the pattern language's element set is in motion anyway, and that is the moment to add a
  construct rather than before.

## 11 — The slot sort belongs in the pattern, not in a declaration (`_type` dissolves)

- **Effort:** M · **Blocked on:** nothing technically; it supersedes a mechanism that is two days old
- **State:** `_type <key> <sort>` (ADR 0040) declares a slot's sort once, globally, per key. But the
  sort is a property of *the rule*, not of the key — it works today only because every prelude slot
  key happens to have exactly one role. The design already contradicts itself here: `defer` and
  `typ` are both fields of `slot` ([types.ml:109](lib/types.ml:109)) and both are binding modes, yet
  `_binddefer` is spelled **at the use site** while key-ness is declared globally. `_binddefer` is the
  precedent; `_type` is the outlier.
- **The shape** — sort in the pattern, arity as an orthogonal prefix:
  - `_bind X` (one deref, the default) · `_bindkey X` (no deref) · `_binddefer X` (do not evaluate, re-wrap)
  - `_collect <elem-sort> _bind X` replaces `_bindcollect X`, and composes: `_collect … _bindkey X`
    — collecting a variable number of **keys** is not expressible today at all
  - `_type` disappears entirely, and with it the `types` registry and the declare-once BuildError
- **Three findings that constrain it**, established before it was parked:
  - **`_bind`'s default must be today's `TNil`, not today's `TValue`.** `coerce TValue` rejects
    sequences ([eval.ml:41](lib/eval.ml:41)) — that is why `ITSEQ`/`PVAR`/`SVAL`/`PRINT`/`VAL`/`STMT`
    are all `nil`, and why `print " hi "` failed until `PRINT` was widened. A `value` default
    rebuilds that bug. So `TValue` and `TNil` **merge**; what is lost ("must be a scalar") the core
    ops check anyway.
  - **Only three of the four forms are modes.** `_bind`/`_bindkey`/`_binddefer` are distinct *operations*;
    an `_ntmacro` would be `coerce`'s deref plus a tag check — a check in mode's clothing. Worth
    having as sugar (it keeps [parse.ml:236](lib/parse.ml:236)'s "literal into a macro slot" a parse
    error), but it belongs to the convenience layer, not the core set.
  - **The element sort must be spelled, not inferred.** `corpus/string-as-chars` collects codepoints
    into a *string*, and the deciding case is `chars[ ]` — **empty**, so there is no element to infer
    from, and an empty string must still be distinguishable from an empty list. Same reason ADR 0037
    puts the tag on the value. Hence `_collect char _bind CHARS`, not bare `_collect`.
- **Why deferred:** the payoff is coherence plus one new capability (collect on keys, and the
  separator syntax item 10 wants), not a missing ability — and it reopens ADR 0040 immediately after
  it landed. Note it would **supersede, not revert** 0040: that ADR's real win was killing the
  pre-seeding wart (`OPD = nop`, `LIST = 0`), and the wart stays dead, because the sort then comes
  from the pattern instead of the key's current dict value. Do it when the meta layer is opened
  anyway.
- **Entangled with:** ADR 0040 (superseded by this), item 7 (`_t` → `_word` moves the pattern
  element set anyway — same sprint), item 10 (its `_opt`-separated collect wants exactly this
  `_collect` split), item 9 (the guard's job shrinks once `TValue`/`TNil` merge).

## 12 — A digit-initial chunk should match a number *grammar*, not merely be attempted

- **Effort:** S · **Blocked on:** a decision about what diagnosis is worth
- **State:** `Lex.classify_chunk` classifies on the first character alone: digit ⇒ the chunk **must**
  parse as a number, and anything else is a `LexError` with line:col. So `0044)` — a perfectly
  ordinary thing to write inside a `/* … */` comment, whose text *is* tokenized (ADR 0047) — kills
  the load. The rule is total and decidable at character one, which is why §1.3 can state it in a
  sentence.
- **The change:** spell out the Protos number form and match the chunk against it in full. Matches
  ⇒ `TNum`, otherwise `TWord`. No fallback-by-exception: "try `int_of_string`, catch `Failure`"
  would define the number/word boundary as *whatever the OCaml runtime happens to accept* —
  `int_of_string "1_000"` = 1000 — which is neither ours nor specifiable. An explicit grammar is
  deterministic and closes that leak too.
- **Why deferred:** it buys ergonomics and costs diagnosis. Today `1O` (letter O), `1,5` and
  `0.5.2` are an immediate lexical error *with a position*; afterwards they are key names, caught
  later as `undefined key` without one — and under `_store` not caught at all, because a store
  creates the key. Worth doing when the annoyance is real; the number form has to be written down
  in `konzept.md` §1.3 either way, which is the actual work.
- **Entangled with:** item 8 (once comments are grammar their text is tokenized *too*, so this stops
  being a comment-only irritation and starts applying to every quoted span), ADR 0047.

## 13 — The corpus runner's wired ProScript path

- **Effort:** S (the change) · **Blocked on:** the planned corpus rework, deliberately
- **State:** ADR 0058 deleted `--prelude`, but the corpus runner still needs ProScript for its
  `+proscript` cases — so `bin/main.ml` holds `proscript_path = "examples/proscript.prs"` as a
  constant. That is **test infrastructure knowing where a fixture lives**, which is ordinary; what
  is not ordinary is that it is the last place where one program is privileged, and it was written
  as a stopgap, not as a design.
- **The change:** fold it into whatever the corpus rework decides — a per-case declaration, a
  runner config, or cases that load ProScript themselves the way `corpus/word-selfload` already
  does. Any of the three removes the constant; which one is a question for that rework, not for
  now.
- **Why deferred:** the user has larger corpus changes planned and this rides along with them.
  Deciding it separately would prejudge them for the sake of one string.
- **Entangled with:** ADR 0058, the `+proscript` marker (ADR 0008), and `corpus/word-selfload`,
  which is the existence proof that a case *can* bootstrap itself.

---

## 14 — The list setter writes with `( )` because `[` has room for only one rule

- **Effort:** S in ProScript (the syntax swap) · M–L in the interpreter (what actually unblocks it)
- **Blocked on:** ordered choice in the grammar, or item 11
- **State:** ProScript reads with `a [ i ]` but writes with `a ( i ) = v`. The asymmetry is not a
  taste decision, it is forced. `Grammar.install` prepends a rule under its head token and
  `led_loop` takes `r :: _`, so **one led rule per token wins and the rest are unreachable** — a
  setter on `[` does not extend `LIST_GET_M`, it deletes it. Measured: with such a rule installed,
  a plain `a [ 1 ]` dies as `ParseError: expected terminal "="`. `(` was free on the led side
  (`IDENT_M` is nud, and nud/led are separate maps), so the setter went there.
- **Why the obvious fixes don't work:**
  - *One rule with an `_opt` tail* (`a [ i ] _opt = v _end`) parses fine but cannot be
    implemented: the macro would have to tell "the `_opt` was absent" from "the value was `0`",
    and **there is no nil predicate**. `_whilenot0` on Nil is a `RunError`, not false; making Nil
    falsy does not help, because then `a [ i ] = 0` is indistinguishable from a read and silently
    writes nothing. `_len` is no test either (a scalar and Nil both answer 1), and an absent
    `_opt` binds Nil rather than an empty list, so the `_bindcollect` counting trick is out too.
  - *A postfix `a [ i ] set v`* runs, but its led head is `[` — same shadowing, getter gone.
  - *`a set i = v`* fails in the parser: the index slot sits before the terminal `=`, so
    `slot_prec` gives it `loosest`, where every led rule folds — `ASSIGN_M` eats `i = v` and the
    pattern's own `=` is gone. A separator with no led rule (`a set i to v`) works.
- **The change:** either give `find_led` real ordered choice with backtracking — which
  `grammar.ml` already anticipates in a comment ("to prepare PEG ordered choice") but which costs
  the LL(1) property documented all over `parse.ml` — or add a nil predicate (`_isnil`, arity 1,
  ACC/OP idiom) and merge the two rules into one. The second is much smaller and would make
  `_opt` slots testable in general, which today only macro-typed slots are (via `_exec` on Nil
  being a no-op, ADR 0015).
- **Why deferred:** the lvalue question here — *does this slot bind a key or a value?* — is
  exactly item 11's question, and answering it twice would mean answering it wrong once.
- **Entangled with:** item 11, item 9 (a value expression cannot reach a non-value slot, which is
  also why the *reading* rules had to take a `nil` slot instead of `listof value`), ADR 0037
  (writing means writing the new sequence
  back, so the setter needs an lvalue at all), and `corpus/list-set`, which pins the current form.

---

## Also open, tracked elsewhere

Not restated here — see the ADRs:

- **~~Lists & strings~~ — done.** The `sequences-types` sprint built the element-typed sequence
  (ADR 0036–0038), `string` as its char case (ADR 0039) and the literal syntax via `_quote`
  (ADR 0041). ADR 0022's open instruction set is closed. What remains of that cluster is item 10
  above (strict list syntax); item 7 (`_word`) is done.
- **Non-local exit** — `return`/`break` across frame boundaries went away with the labels and has no
  replacement; the one-shot-loop idiom covers it at the cost of readability in `IF_ELSE_M`
  (ADR 0027, ADR 0026). Revisit if the prelude's control-flow section becomes unmaintainable.
- **`:` separates, it does not terminate** — `a : b :` is a ParseError; fixing it needs a led rule to
  accept `_opt` after its lead slot, a real (small) engine change (ADR 0021). Guarded by
  `corpus/stmt-sequence-trailing`.

---

## 15 — The sequence core is unusable by hand

- **Effort:** S per piece · **Blocked on:** nothing technically; it is a decision about how much
  the core owes a human writing it directly
- **State:** everything works exactly as specified and the specification is hostile at the REPL.
  Three separate things compound:
  - **`_len` and `_nth` are destructive.** [eval.ml:131](lib/eval.ml#L131) — all four sequence ops
    write their result into the first operand's target (the ACC/OP idiom, §6.1). That is right for
    `_setnth`/`_append`, and for the two *readers* it means `_len s` replaces `s` with its length.
    The rest of a session then fails with `expected a sequence` and the cause is three lines back.
    ProScript never notices: `lengthof`/`[ ]` copy into a TEMP first, so the destruction is invisible
    from the surface and only a hand-written core program hits it.
  - **There is no way to make a sequence in the core.** `_word` and `_quote` produce one, and both
    are literal forms — an *empty* or *computed* sequence has no core spelling at all. `_append`
    needs a sequence to start from, so a program cannot build one up.
  - **`_append` takes an element, not a sequence.** Correct per ADR 0036/0038 (`coerce et`), but it
    means concatenation is a `_whilenot0` loop over `_nth`, and the two failures (`_append s <seq>`
    → `type mismatch on bind`, `_append <non-seq> x` → `expected a sequence`) read as if the same
    thing were wrong twice.
- **The pieces**, smallest first, none of them requiring the others:
  - **a sequence initialiser** — `_append Nil x` starting a fresh sequence is the cheapest form (no
    new opcode, and the element decides the tag), but it collides with the empty case: `chars[ ]`
    exists precisely because an empty string must be distinguishable from an empty list, and
    `_append Nil` never sees an element. So the initialiser probably has to name the element sort,
    which is **item 11's `_collect <sort>` question again**.
  - **`_append <seq> <seq>` as concatenation** — an overload on the second operand's tag: element
    if it coerces, splice if it is a same-tagged sequence. Cheap, and it removes the loop. The cost
    is that `_append` stops having one meaning, and a sequence *of* sequences (rank ≥ 2, kept open
    by AD-5) could then never be built by appending.
  - **`_char` as a cast** — next to `_int`/`_float` (ADR 0042), turning a 1-element string into its
    codepoint and back, so `_append hi 33` can be written `_append hi _char "!"`. Purely ergonomic.
  - **non-destructive readers** — the honest fix for `_len`/`_nth`, and the one that breaks the
    §6.1 rule that every core op writes into its first operand. Doing it for two ops only makes
    the rule a special case; doing it for all four contradicts ADR 0037's value semantics being
    written back at all.
- **Why deferred:** each piece is small and each one is a *language* decision that leaks into
  item 11 (where a slot's sort comes from) or into §6.1 (what a core op does with its result).
  Deciding them one at a time in a REPL session is how the core grows warts.
- **Entangled with:** ADR 0036–0038 (the element type and value semantics), ADR 0042 (`_int`/`_float`
  as operand casts — the shape `_char` would copy), item 11, and §6.1.