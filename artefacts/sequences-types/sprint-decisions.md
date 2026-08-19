# Decisions — sprint sequences-types

Real `int`/`float`/`string`, the element-typed sequence core, `_quote`, and token provenance.

These sections predate the current ADR shape: each carries a `**Status:**` line — status,
date, sprint and any supersede relation — where a section written today would carry
`**Ticket:**`. Content is unchanged from `docs/decisions.md`; only the order was flipped to
ascending so new sections append at the bottom. The one-line index over all decisions is
[`docs/decisions.md`](../../docs/decisions.md).

## 0034 — Real `int`/`float`/`string` in the interpreter

- **Status:** accepted · 2026-08-08 · sprint `sequences-types`
- **Decision:** the interpreter carries real `int`, `float` and `string`.
- **Consequences:**
  - **Rejected: "everything is a uint32", with types bootstrapped.** It kills the exhaustive ADT
    matching that `AGENTS.md` and §10 name as *the* reason for OCaml — `Macro`/`Pat`/`NT`/`Key` are
    the substance of the language and do not become machine words without an object table, and with
    one the uint32 is merely a worse tagged value. "Float gets bootstrapped" means soft arithmetic in
    prelude macros, inflating exactly the artifact that must stay small and readable.
  - **Rejected: strings as `Term`/token.** `Term` means a grammar terminal — a whitespace-delimited
    word, with no spaces and no empty form. Double-using it would be the first place where the ADT
    stops saying what a value *is*. (The converse unification, a terminal *being* a string, is a
    different and sound idea — BACKLOG 7.)
  - uint32 packing stays what §2 calls it: a representation question, not a type question.

## 0035 — Arithmetic loses its type dimension

- **Status:** accepted · 2026-08-08 · sprint `sequences-types`
- **Context:** `_add`/`_sub`/`_mul`/`_div` already promote on mixed int/float operands
  (`types.ml:38-40`); the `f` variants only *force* float.
- **Decision:** forcing a float is a coercion, not an operation. Drop `_addf`/`_subf`/`_mulf`/
  `_divf`; add `_float` and `_int` (`_int` is needed for indices anyway). `_divf a b` ≡
  `_div _float a b`.
- **Consequences:**
  - Net −2 opcodes, and arithmetic has no type dimension left at all.
  - `_addf` and friends become a `ParseError`; corpus cases using them migrate to the coercion form,
    and `compare-matrix` must stay green since promotion is unchanged.
  - Alongside 0038 this is why the sprint *grows* the language while the core grows by only +2.

## 0036 — An element-typed sequence, not pointers

- **Status:** accepted · 2026-08-08 · sprint `sequences-types` · supersedes the open half of 0022
- **Decision:** one element-typed sequence type. **Rejected: pointers + `_alloc`.**
- **Consequences:**
  - Pointers are nominally cheaper (~3 fewer opcodes) and really more expensive: the dict is a
    *namespace* today (`key → value`, a persistent map), and `_alloc` additionally makes it an
    *address space* — two disjoint memory models, plus a freelist, plus dangling/double-free/leak as
    new error classes. Metadata would still need `struct`.
  - Manual `free` in a language with no locals (§1.1) and no non-local exit (ADR 0027) means every
    `_alloc` needs a hand-written `_delete` in a macro that cannot even return early.
  - **Rejected: "everything is a vector"** — recorded with its mechanism argument as a documented
    alternative in konzept §2.1. What is kept from it: the unification (`string` = char case) and
    rank polymorphism as a prelude layer.

## 0037 — Value semantics with structure sharing; a reference is a key

- **Status:** accepted · 2026-08-08 · sprint `sequences-types`
- **Context:** `VList of value list` is an immutable OCaml list today, so value semantics is the
  status quo — but `_setnth` forces the question to be answered deliberately.
- **Decision:** `a = b` on a sequence shares **no mutable state**. Sequences stay immutable and gain
  structure sharing; `_setnth`/`_append` return a **new** sequence.
- **Consequences:**
  - §1.1 ("all *program* state lives in the dict") and §4.2 ("results flow as values") stay
    literally true.
  - **The deciding argument is an asymmetry in derivability.** Value core → a reference is just a
    key: Protos already has the `key` type with `_get` first-class (§1.4/§4.4), so a shared mutable
    sequence is a dict key holding one — two keys with the same key value alias, `_setnth` writes
    back through `_get`, every holder sees it. Zero core support, a pure prelude rule. Reference
    core → a value copy needs a hand-written deep copy, recursive with runtime type checks for
    nested sequences, and `a = b` could not be made copying without rebuilding `ASSIGN_M` itself.
  - Same movement as ADR 0026: the core supplies the composable primitive, the prelude the comfort.

## 0038 — The sequence core is four opcodes; iteration and allocation are derived

- **Status:** accepted · 2026-08-08 · sprint `sequences-types` · supersedes the open half of 0022
- **Decision:** `_len` · `_nth` · `_setnth` · `_append`. Deliberately **not** in the core:
  - **Iteration** — derivable as a prelude rule over `_whilenz` + `_nth` + `_len` (the ADR 0026
    pattern).
  - **`_list <n>`** — derivable as n applications of `_append`. The converse does not hold: without
    `_append` there is no growth at all, so `_append` is the more primitive construct and replaces
    `_list` in the core.
  - **`_head`/`_tail`** — dropped; derivable from `_nth` plus the length.
  - **Rank polymorphism** (elementwise `a + b`) — prelude, not core; otherwise length matching and
    broadcasting rules would be paid at *every* arithmetic opcode.
- **Consequences:**
  - `_len` on a scalar yields `1` rather than failing, keeping "scalar = rank 0" selectable later
    without rework.
  - All four are value-yielding like `_add`; core-op operands still do not compose (ADR 0018).
  - Representation is free to change behind them — the sprint ships `Map.Make(Int)` + a length,
    which is O(log n), persistent, and needs no hand-written tree; an RRB trie remains a drop-in.

## 0039 — `string` is the char case of the sequence; zero string instructions

- **Status:** accepted · 2026-08-08 · sprint `sequences-types`
- **Context:** strings are absent from the value model entirely (ADR 0022). The open question was
  whether they get their own instruction set.
- **Decision:** `string` ≡ a sequence over character codes. `_len`/`_nth`/`_setnth`/`_append` apply
  unchanged; `_nth` yields an **int codepoint**, so no `char` value type is needed.
- **Consequences:**
  - Zero string opcodes. Every string operation is a sequence operation.
  - The element type must sit on the **value** (`VSeq of ttag * seq`), not on the slot: without it
    `_print` cannot tell `"Hi"` from `[72, 105]`. This is konzept §2.1's argument again — an
    annotation that only rides on `_store` survives neither the result register nor a slot bind.
  - One representation in v1, no compact string alongside the sequence: two representations of the
    same value would be a normalisation bug surface, and §2 calls this a repr question for later.

## 0040 — `_type` comes before sequence consumption

- **Status:** accepted · 2026-08-08 · sprint `sequences-types`
- **Context:** `_nt <key>` takes the slot's expected type from the key's *current dict value*
  (§3.3, `build.ml:25-28`), which forces the prelude to pre-seed slot keys with dummies
  (`RUNMACRO = nop`, `OPD = nop`, `LIST = 0`).
- **Decision:** ship `_type <key> <typ>` (declare-once) **before** the sequence work, not as a
  separate item afterwards.
- **Consequences:**
  - With parametrised sequences the old mechanism becomes untenable, not merely ugly: `NIL_LIST`
    cannot answer "a list *of what*". Declare-once resolves the element type and the pre-seeding
    wart in one move.
  - Fixes the sprint order: `_type` → arithmetic → sequence → strings → prelude layer.
  - A second `_type` on the same key is a `BuildError`, even with an identical type. Last-write-wins
    on types is gone.

## 0041 — `_quote`: literal syntax is bootstrapped; no character is pre-assigned

- **Status:** accepted · 2026-08-08 · sprint `sequences-types`
- **Context:** string literals were first planned as a lexer change (`"` recognised in `tokenize`),
  on the grounds that konzept §1.3 calls the lexical layer "not bootstrappable, a hard boundary".
  That reading is too coarse. Protos' thesis is that *arbitrary* syntax can be bootstrapped, which
  means no character may be pre-assigned — and §1.3 conflates four separable layers.
- **Decision:** `"` never enters the lexer. `_quote` is a new `_end`-closed sub-pattern element
  (alongside `_opt`/`_rep`) whose delimiters come from the grammar; it binds **one string slot**, so
  the rule macro is the identity. Tokens carry their own raw text and preceding separator, letting
  `_quote` cut the exact source text — minus exactly one whitespace character at each end, which is
  the separator that makes the delimiters their own tokens.
- **Consequences:**
  - Only **whitespace** is genuinely irreducible: it is not one special character among others, it
    is the precondition for "chunk" to exist. `;` (chunking) and `\n` (segmentation) are legacy and
    are slated for removal — see BACKLOG 8 and 1–2.
  - **Rejected: generalising `_ntcollect` to tokenise.** Two independent reasons. It currently
    collects *parsed expressions*, which is why `[ a+1 b*2 ]` works (§3.4); tokenising would lose
    that and need an `_untoken` to rebuild it. And a token stream can never reconstruct source text
    at all, because whitespace is destroyed in `tokenize` before any grammar exists — `" a  b "` and
    `" a b "` would be permanently indistinguishable. Same shape of argument as konzept §2.1.
  - **Spans live in the token, not in a source table.** The prelude is concatenated into one source
    (`main.ml:57`), but the REPL tokenises per input (`main.ml:155`) and macro bodies are parsed at
    first activation (§5.2) — an offset would point into a discarded string.
  - **`_pack` is dropped from the backlog outright.** As a core head it would itself be a
    pre-assigned mechanism; `_quote` does the same job from the grammar. BACKLOG 6 shrinks to
    `_unpack`/`_unpackmacro`. `_unword` falls with it: what remains of it is string→number, which
    `_read` needs anyway and which is not a meta feature.
  - **Rejected: parsing unknown tokens as strings automatically.** Keys are created at runtime by
    `_store`, so whether `foo` is a key depends on *when* you look — a `_store foo 1` would silently
    invert the meaning of every later `foo`. Grammar changes in Protos are *declared*; this would be
    incidental. BACKLOG 7 (`_t` → `_word`) reaches the same goal statically.
  - Accepted limit for now: `_quote` reaches only as far as the segmenter hands it a unit — so
    single-line, no `;`, and no `_end`/`_macro`/`_pattern`/`_opt`/`_rep` in the text, because
    `consume_to_eol` counts the `_end` balance blindly. That is BACKLOG 1–2, not a `_quote` defect.
  - konzept §1.3 must be rewritten at the docs step: its blanket "not bootstrappable" is superseded
    by the four-layer split above.

## 0042 — `_float`/`_int` are operand keywords, not opcodes

- **Status:** accepted · 2026-08-08 · sprint `sequences-types`
- **Context:** ADR 0035 removes the four `f` arithmetic variants and replaces them with explicit
  coercion. `spec_types-sequences.md` sketched `_float`/`_int` as arity-1 **core ops** in
  `Lex.core_arity`, while its own acceptance criterion demands `_div _float a b` — a form that
  arity-1 core ops cannot produce, because a core op is a unit and units do not nest in operand
  position (Quirk 3, BACKLOG 3). The two halves of the spec contradicted each other.
- **Decision:** `_float`/`_int` join `_get`/`_nt`/`_t` in `Lex.is_operand_kw` and become a new `arg`
  form `ACast of numcast * arg`. They exist **only** in operand position; `_float A` alone on a line
  is not a unit. Like `_get`, a cast takes exactly one plain token (a name or a literal).
- **Consequences:**
  - `_div _float a b` is exactly the old `_divf a b`, including the write-back: `arg_target` sees
    **through** the cast, because `_float A` names the same cell and only changes how it is read.
    Without that, arithmetic's in-place rule (§6.1) would have had no target at all.
  - The coercion itself is **pure** — it produces a new value and does not write the operand back.
    Only the enclosing arithmetic op writes.
  - The core keeps its instruction count: two names enter the surface either way, but neither is an
    opcode, so `opcode` shrinks by four and gains nothing. That is ADR 0026's direction, not against it.
  - `_int` truncates **toward zero** (the open question in the spec), pinned by
    `corpus/numeric-coercion`: -3.5 → -3, not -4.
- **Supersedes:** the `core_arity` half of the spec's Components table; ADR 0004's `f`-variant rule
  is void with ADR 0035.

## 0043 — `tok` carries its source text, not an offset

- **Status:** accepted · 2026-08-10 · sprint `sequences-types` (plan AD-8)
- **Context:** `_quote` cuts original text, but a token stream cannot reconstruct it: `flush()` in
  `Lex.tokenize` destroyed whitespace before any grammar existed, so `" a  b "` and `" a b "` were
  forever indistinguishable. The same mechanical argument as konzept §2.1 — not a matter of taste.
- **Decision:** `tok` becomes `{ k : tkind; sep : string; raw : string }` over
  `tkind = TNum | TWord | TNL`. `raw` is the token's exact source (**not** redundant for numbers:
  `1.50` and `1.5` are the same `Flt`), `sep` the contiguous whitespace run immediately preceding
  it — a `;` comment's text is dropped and the run restarts after it, so `sep` is always
  whitespace and nothing else. Σ (`sep ^ raw`) reconstructs the source exactly.
  **Not an offset into a source table:** the prelude is concatenated into one source, but the REPL
  tokenises per input and macro bodies are parsed at first activation (§5.2) — an offset would
  point into a long-discarded string. On the token, the information survives every `Array.sub`
  into a macro body without bookkeeping, including the `_ntdefer` re-wrap.
- **Consequences:** a record rather than constructor payloads, because ~15 sites would otherwise
  carry a `_` for the span; matching stays exhaustive on `t.k`, so the AGENTS.md rule holds.
  `Build.bpeek`/`Parse.peek` return `tkind option` — anything needing the span indexes the array
  directly. Behaviour is unchanged, and that was the gate: the package produced **zero** corpus
  diff. Side benefit named by the plan: error positions survive `tokenize` again.

## 0044 — `_quote`: literal syntax is bootstrapped, no character is pre-assigned

- **Status:** accepted · 2026-08-10 · sprint `sequences-types` (plan AD-8)
- **Context:** konzept §1.3 called the lexical layer "not bootstrappable" wholesale. ADR 0041 broke
  that into four layers and showed only whitespace to be irreducible; `"` is not a member of that
  set. Making string literals a lexer feature would have been the first pre-assigned character in a
  language whose thesis is that none should be.
- **Decision:** `_quote` is an `_end`-closed **pattern element**, not an opcode — the meta layer
  grows by one, the core does not (still 21 instructions). Its type is
  `PQuote of string * slot * string`: a triple rather than a `pelem list`, so the gating (exactly
  one slot, terminal-led **and** terminal-followed) is structurally impossible to violate instead
  of being checked. The slot must be declared `string`. Content is the exact source between the
  delimiters minus **at most one** whitespace character per end — "at most", not "exactly", because
  in `" "` a single space serves both ends, and that is what makes the rule total (`" "` → the
  empty string). The result is an `NLit (VSeq (TChar, …))`, so the §4.1 purity invariant is
  untouched: a string literal is a literal, exactly like a number.
- **Consequences:** `"` appears in no line of `lib/lex.ml`. `_quote` joins `is_end_opener` (like
  `_opt`/`_rep`) so its own `_end` balances during segmentation. String literals and `/* … */`
  comments are ordinary prelude rules — the comment rule's macro simply discards its slot, which
  is the precondition for BACKLOG 8. Deliberately **no escaping**: the scan stops at the first
  closing delimiter (LL(1), no backtracking); a second delimiter set (`""" … """`) is a prelude
  line, so escaping is a grammar question. Known limit, corpus-pinned by `quote-reserved`:
  `_quote` reaches only as far as the segmenter gives the unit — single-line, no `;`, and no
  `_end`/`_macro`/`_pattern`/`_opt`/`_rep` in the text (BACKLOG 1–2, 8).

## 0045 — A list literal is an expression with a value

- **Status:** accepted · 2026-08-10 · sprint `sequences-types`
- **Context:** `LIST_M`, the macro behind the prelude's `[ … ]` rule, had an **empty body** and
  therefore reduced to `Nil`. The literal only deposited its sequence into the slot key `LIST`, so
  `S = [ 1 2 3 ]` bound nil and `for x in [ 1 2 3 ] do …` iterated over nil — the sprint's own
  goal. The empty body was correct when it was written: under ADR 0013 the sequence was
  build-and-collect only ("lists stay inert"), so a result value bought nothing and the idiom was
  `[ 1 2 3 ]` followed by `_store S LIST`. ADR 0038 made the sequence a full value; the rule never
  caught up. It survived because **no corpus case ever pinned down what the literal yields as an
  expression** — every case used the deposit idiom, so the whole corpus passed unchanged.
- **Decision:** `LIST_M = _macro LIST _end`, reducing to its slot exactly as `IDENT_M` reduces to
  `ACC`. A literal is an expression like any other.
- **Consequences:** one word in `prelude/prelude.txt`; **zero** corpus movement (nothing depended
  on the old behaviour), which is itself the finding. `corpus/seq-iteration` now asserts both
  `L = [ … ]` and `for w in [ … ] do …`, and a unit test pins the literal's value. General lesson,
  worth more than the fix: a rule macro's *result* is part of its contract, and an inert-era rule
  keeps its inert-era result until someone looks.

## 0046 — A macro that activates foreign code needs its own loop key

- **Status:** accepted · 2026-08-10 · sprint `sequences-types`
- **Context:** `IF_ELSE_M` used `ACC` as both the condition value and the `_whilenz` loop key.
  The break (`ACC = 0`) has to come *before* `_exec TRUE_M` — the branch body is the point of the
  construct — and any arithmetic in that body writes `ACC` as its scratch register. So the loop
  key was non-zero again when `_whilenz` re-tested, and `if 1 then _macro a = a + 1 _end` never
  terminated. The other one-iteration macros (`AND_M`/`OR_M`/`ISZERO_M`/`ISNEG_M`) escape this
  only because their `ACC = 0` genuinely is the last write in the body — a property `IF_ELSE_M`
  cannot have. Not the ACC/OP aliasing rule (that one is about *binding* order within one expr);
  this is about a key's lifetime across an activation.
- **Decision:** the condition is copied into a private key (`RUNIF = ACC`) which is what
  `_whilenz` tests. General rule: **a rule macro that activates code it does not control must not
  share its loop key with the expression scratch registers.**
- **Consequences:** three lines in `prelude/prelude.txt`; corpus movement is one added dict key in
  `cond-inline`. `corpus/cond-clobber` is the regression, and it covers nesting too — `RUNIF` and
  `RUNELSE` stay global scratch, which is safe only because both are provably 0 after *every*
  `if`, whichever branch ran. If a future rule breaks that invariant, nested `if` breaks with it.

## 0047 — The tokenizer's line comment moves from `;` to `//`

- **Status:** accepted · 2026-08-15 · sprint `sequences-types`
- **Context:** `;` carried two incompatible jobs. The tokenizer discards it and everything after it
  to end of line (chunking layer, before any token exists), while the prelude wants `;` as a
  statement separator and writes its prose comments with the `/* … */` rule from ADR 0044. The
  collision is not theoretical: a `;` anywhere inside a `/* … */` comment swallowed the closing
  `*/` and produced `unterminated quote`. Deleting the tokenizer's comment outright (BACKLOG 8) is
  the intended end state but is blocked on BACKLOG 1–2 — a grammar comment is a *unit*, so until
  EOL loses its privilege it can neither span lines nor sit mid-expression.
- **Decision:** the tokenizer's end-of-line comment is `//`. `;` becomes an ordinary chunk with no
  lexical meaning, free for the grammar. `/*` is unaffected — the branch requires a second `/`, so
  the quote-based comment rule still receives its tokens.
- **Consequences:** three lines in `lib/lex.ml`; 28 `corpus/*/in.src` files migrated `;` → `//`
  (mechanical — every `;` in the corpus was a comment). This is a *rename of the privilege, not its
  removal*: the tokenizer still knows one character beyond whitespace, so BACKLOG 8 stays open and
  now reads `//`. The two comment forms are not interchangeable and the split is deliberate:
  `//` is positionless and dropped before classification, so prose belongs there; `/* … */` is an
  expression and its text is tokenized, which means it stays subject to the number rule
  (a chunk starting with a digit must be a valid number — see BACKLOG 12).

## 0048 — Tokens carry their source line; the unit loop reports it

- **Status:** accepted · 2026-08-15 · sprint `sequences-types`
- **Context:** only `LexError` could name a position, because only the tokenizer still had one —
  `tok` was `{ k; sep; raw }`, so the line was computed for the error message and then dropped.
  Everything after classification (`ParseError`, `BuildError`, `RunError`) reported *what* went
  wrong with no *where*: `prelude failed to load: trailing tokens after expression unit` over a
  200-line prelude. ADR 0043 already established that a token is the right carrier for source
  information — the source string is gone by the time a macro body is parsed (§5.2), so an offset
  into a source table would dangle.
- **Decision:** `tok` gains `line : int` (0 = synthesised, no source), filled from the position the
  tokenizer already tracks. The report is appended in **one** place — `Eval.drive_frame0`, which
  already formats the §10 frame-chain context and is the only function that sees both the current
  unit and every error unwinding out of it. Its `with RunError` handler is widened to
  `ParseError`/`BuildError` and prefixes the frame chain with ` (line N)`.
- **Consequences:** ~15 lines. Cheap because `tok` had exactly **three** construction sites
  (`Lex` ×2, `Types.tw`), so the record change did not ripple — the ~97 match sites match on `t.k`,
  as ADR 0043 intended when it chose a record over a constructor argument. Two unit tests assert
  exact error strings and were updated; the corpus stores only the error *class* in `out.error`,
  so it needed no bless. **Limit:** the line is the *top-level unit's*, so an error inside a
  lazily-parsed macro body names the activation site, not the line in the body. The finer position
  is in the token and reachable — it would just mean touching every raise site instead of one.
  Worth it only if the coarse line proves insufficient in practice. *(It proved insufficient the
  same day — see 0049, which refines this without superseding it: the token line is now used
  wherever a token is at hand, and this unit line remains the fallback.)*

## 0049 — An error points at its token, and says when it was parsed lazily

- **Status:** accepted · 2026-08-15 · sprint `sequences-types` · refines 0048
- **Context:** 0048's unit-level line was measurably not enough. A prelude whose macro bodies used
  `; /* … */` comments reported `trailing tokens after expression unit (line 1)` for `1 until 10`
  — the real fault was a stray `;` on line 197, inside `IF_ELSE_M`'s body. Two things were missing
  and both were cheap, because 0048 had already put the line **on the token**: the *which* (the
  message named no token) and the *when* (a body is parsed on first activation, so its line looks
  like it contradicts the unit the caller sees). 0048 called the coarse line a limit worth living
  with; one real debugging session says otherwise.
- **Decision:** three additions. (1) `Types.describe_tok` formats a token as `"tok" (line N)`, used
  by both `trailing token …` sites (`Parse.parse_expr`, `Build.build_one`) — this line is *exact*
  inside a macro body, because the body's tokens are an `Array.sub` of the original stream.
  (2) `Eval.ensure_body` — the one place a body is lazily parsed — appends
  `— in a macro body, parsed here on first activation`. (3) `drive_frame0`'s unit line becomes a
  **fallback**: appended only when the message carries no position of its own, so a token-precise
  error never gains a second, coarser one.
- **Consequences:** `bin/main.ml` had to stop concatenating `prelude ^ "\n" ^ src` — every reported
  line was an offset into the combined text, so a case error read `line 430` for its line 3. The
  prelude now runs as its own token stream first, exactly as the REPL always did; dict, grammar and
  body-id counter persist across the two runs because that persistence lives in `Eval`, not in the
  token stream. Corpus stayed 35/35 and needed no bless, which is the evidence that the split is
  behaviour-preserving. The fallback's "does this message already have a position" probe is a
  substring test on our own format — the one inelegance, and the alternative (a structured payload
  on all four exception constructors) is a far larger change for the same output.

## 0050 — The frame chain names each macro's definition line

- **Status:** accepted · 2026-08-15 · sprint `sequences-types` · extends 0032
- **Context:** `in macro#44 <- macro#37 <- top-level` names runtime identities that appear nowhere
  in the source. A `body_id` is allocation order (ADR 0032 deliberately left it unasserted in
  tests for that reason), so the chain told you the *shape* of the failure but not one place to
  go and edit — which is the whole point of an error context. ADR 0048 had already made the
  answer available: the body's tokens still carry the line they were written on.
- **Decision:** `frame` gains `dline` — the line of its body's first token, taken at activation in
  `Eval.activate`. `Frame.context` renders `macro#44 (line 197) <- macro#37 (line 239)
  <- top-level`; a synthesised body (`defer_wrap`, no source) reports 0 and the line is omitted
  rather than faked.
- **Consequences:** two frame construction sites, one formatter, one test helper. `dline` is not
  control state — nothing reads it but the error formatter, which is why it sits on the frame
  rather than in a side table keyed by `body_id`. The ids stay in the message: they still
  distinguish two activations of bodies written on the same line, which the line alone cannot.
  `t_error_context_chain` now asserts the lines (stable) while still not asserting the ids
  (allocation order, a churn magnet).
