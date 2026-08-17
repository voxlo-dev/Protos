# Decisions — Protos

<!-- CONTRACT (binding):
  - PURPOSE: the append-only decision log (ADR-lite). One home for every architecture,
    engineering, and product decision + its rationale. Agents read it to NOT re-litigate
    settled choices.
  - APPEND-ONLY: never rewrite or delete an entry. To change a decision, add a new one and
    set the old one's Status to `superseded by NNNN`.
  - ENTRY FORMAT is fixed (below); the document has no other structure — newest on top.
  - "Open decisions" = an entry with Status `proposed`. `sprint-cycle` seeds these during
    planning; they resolve to `accepted` or `superseded`.
  - SPLIT when long → one file per decision under `decisions/NNNN-slug.md`, keep this as the index.
-->

## 0064 — A rule expression is statically untyped; the guard stops judging it

- **Status:** accepted · 2026-08-17 · maintenance, no sprint · hotfix for BACKLOG 9, which stays open
- **Context:** `Parse.guard` (§4.2) treated `NLit` and `NRule` as one category, "a value
  expression", and let it bind only to a `value`/`nil`/`char` slot. That was exact while every
  expression result was a number. It stopped being exact at ADR 0036 (a rule may produce a
  **sequence**) and became actively wrong at the block literal: `BLOCKLIT_M` reduces to its
  `macro`-typed `BLOCK_M` slot, so `{ … }` *is* a rule expression that yields a meta value.
  Consequence, reported from the REPL: `if 1 < 2 then { … } else { … }` was a ParseError in
  **both** branches — ProScript's own block literal was unusable at the site it was built for,
  and every conditional had to be written `_macro … _end`.
- **Decision:** `NRule` joins `NKey` as statically unknown. The guard keeps judging what it can
  actually see — literals (`NLit`) and inline builds (`NBuild`, whose type the leading token
  fixes) — and defers a rule's result to the runtime `coerce`, which tag-checks it anyway (§6.2).
  One case split in [parse.ml:231](lib/parse.ml#L231).
- **Consequences:** `{ … }` binds directly in `if`/`while`/`for`, and a rule expression reaches a
  `listof value` slot (verified: a list literal now binds to one). The cost is **diagnosis, not
  safety**: `1 + 1 = 5` was a ParseError and is now `RunError: expected a key (lvalue slot)`.
  Nothing becomes unchecked — the runtime check was always there; it just reports later and
  without a parse position.
- **Why this is a hotfix and not the answer:** it does **not** fix BACKLOG 9's own motivating
  case. A sequence literal nested in another still fails, now at the element slot rather than at
  the guard, because that slot is `value`-typed and the coercion rejects a sequence. The real
  question — where a slot's sort comes from at all — is BACKLOG 11, and the guard's remaining job
  shrinks or changes shape depending on how 11 is answered. So 9 stays open, with its scope
  reduced to what this did not solve.

## 0063 — Reading a sequence does not coerce; building one does

- **Status:** accepted · 2026-08-15 · sprint `file-io-names`
- **Context:** ProScript's list rules all shared one slot, `LIST`, declared `listof value`
  because `LIST_M` builds the literal through `_rep`/`_bindcollect` and that is where element
  coercion happens. The reading rules (`lengthof`, `a [ i ]`) inherited that declaration without
  anyone asking whether it was right for them. It was not, and it cost two things that look
  unrelated but share one cause: a **string** could not be read (`type mismatch on bind`, even
  though 0039 makes a string the char flavour of the same sequence and `_len`/`_nth` handle it
  with no special case), and a **literal** could not be indexed — `[ 10 20 30 ] [ 1 ]` was a
  `type guard` error, because the static bind guard rejects every rule expression from a `TSeq`
  slot (BACKLOG 9), so one could only index through a key. The wart surfaced when `FOR_M` was
  rewritten to fetch its element through the getter instead of a bare `_nth`: `corpus/string-iteration`
  died immediately.
- **Decision:** split the slot by **direction**, not by type. The reading rules bind their
  sequence to `LSEQ`, declared `nil`, which coerces nothing. `LIST` keeps `listof value`, because
  the literal genuinely constructs a typed sequence. `ITSEQ` was already `nil` for the same
  reason and is now consistent rather than exceptional.
- **Consequences:** a declared type on a read slot was never buying safety — `_len` and `_nth`
  interrogate a sequence, they do not build one, and the runtime already rejects a non-sequence.
  It was only buying restrictions. Strings and literals both read now, and `corpus/sequence-access`
  pins all three cases. The general shape — *precision belongs where a value is constructed, not
  where it is consumed* — is worth remembering when BACKLOG 11 dissolves `_type` into the
  pattern, because that is the same question asked once for all slots.

## 0062 — One led rule per token; the youngest wins and the rest are unreachable

- **Status:** accepted · 2026-08-15 · sprint `file-io-names`
- **Context:** ProScript needed a writing list access next to the reading one. The obvious
  syntax, `a [ i ] = v`, cannot exist beside `a [ i ]`. `Grammar.install` **prepends** a rule
  under its head token and `led_loop` takes `r :: _` — so per token exactly one led rule is
  reachable. A setter on `[` does not extend the getter, it deletes it: measured, a plain
  `a [ 1 ]` then dies as `expected terminal "="`. Merging both into one rule with an `_opt` tail
  parses but cannot be implemented, because the macro would have to tell an absent `_opt` (Nil)
  from a written `0`, and there is **no nil predicate** — `_whilenot0` on Nil raises, `_len`
  answers 1 for both a scalar and Nil, and an absent `_opt` binds Nil rather than an empty list,
  so the `_bindcollect` counting trick is out as well.
- **Decision:** record the constraint and accept an asymmetric surface for now: reading is
  `a [ i ]`, writing is `a ( i ) = v`. `(` was free on the **led** side because `IDENT_M` is a
  nud rule and nud/led are separate maps, so grouping is untouched. This also gets the lvalue
  for free: the head slot of a led rule comes from `left` and therefore stays a raw key, which
  is what `_setnth` needs to write the new sequence back (0037).
- **Consequences:** `grammar.ml` already keeps a **list** per head "to prepare PEG ordered
  choice"; this entry is the first place that list would have paid off, and the first measured
  cost of not having it. Unblocking `a [ i ] = v` therefore means one of two things — ordered
  choice with backtracking, which costs the LL(1) property documented throughout `parse.ml`, or
  a nil predicate (`_isnil`), which is far smaller and would additionally make `_opt` slots
  testable in general (today only macro-typed ones are, via `_exec` on Nil being a no-op, 0015).
  BACKLOG 14 holds the full account including the variants that look workable and are not;
  `corpus/list-set` and `corpus/core-op-not-an-operand` pin the current state. The rule is not
  about lists at all — it is a trap for **any** future infix rule that wants to share a token.

## 0061 — A string read from a file remembers which file, for error messages only

- **Status:** accepted · 2026-08-15 · sprint `file-io-names` · completes 0054/0057
- **Context:** 0054 gave every source an identity so an error could name it, and 0057 put that
  identity on the token. The import path fell through the gap: `_exec` names the nested stream
  after the **key** holding the text (`<_exec IMPSRC>`), because by then the text is just a
  string and the path is gone. Since `import` always uses the same key, *every* imported file
  produced the same name — the one thing the message existed to distinguish. An error inside a
  library said nothing about which library.
- **Decision:** `_read` records `key → path` in a table beside the dict (`Build.origin`), and
  `_exec` consults it when naming the stream: `<lib.prs>` when known, `<_exec KEY>` otherwise.
  Every dict write goes through `Build.set_mem`, which **drops** the entry — so a key that is
  overwritten by anything but a `_read` loses its origin rather than keeping a stale one, and the
  message can never name a file the text did not come from.
- **Consequences:** this is a fourth piece of interpreter state, so it needs its own defence.
  It is **diagnostics, not program state**: no instruction can read it, no program can observe
  it, and losing an entry costs a good message and never a semantics — the standing `macro.dline`
  already has (0050, "not control state — nothing reads it but the error formatter"). It is
  **not** the handle table 0051 rejected: it holds no resource, has no lifecycle, and nothing
  must be closed. The correspondence is deliberately weak — it answers "where did this key's
  string come from", not "what is this string" — because a string is a value and values do not
  carry provenance. Two unit tests pin both halves: the name appears, and it disappears when the
  key is rewritten.

## 0060 — 0056's predicted dispatch adjustment was unnecessary

- **Status:** accepted · 2026-08-15 · sprint `file-io-names` · corrects a consequence of 0056
- **Context:** 0056 predicted that the `_word` nud "forces a dispatch adjustment: a `_word` in
  expression position must be exempt from `has_meta_block`'s `UMeta` routing, exactly as inline
  `_macro`/`_pattern` already are". Building it showed the premise was wrong.
- **Decision:** record that no exemption was needed, rather than leave a documented instruction
  nobody executed. `has_meta_block` ([parse.ml](../lib/parse.ml)) only ever tested for `_macro`
  and `_pattern` — never for `_t`/`_word`. The routing that *does* mention `_word` is
  `is_meta_head`, and it fires only on a unit's **first** token; `x = _word moin` starts with `x`
  and therefore reached `UExpr` all along. What was actually missing was the nud itself, plus a
  `parse_core` arm (0059).
- **Consequences:** none in the code — this entry exists so the next reader does not go looking
  for an exemption that is not there, and does not add one "for consistency". The lesson is
  narrower than it looks: 0056 reasoned from the *category* (`_word` is a meta head) instead of
  from the *predicate* (`has_meta_block` reads one specific token list).

## 0059 — `_word` is an operand keyword; core instructions stay unnestable

- **Status:** accepted · 2026-08-15 · sprint `file-io-names`
- **Context:** the bootstrap loader has to name a file path, and it runs **before** any grammar
  exists — so `"…"` is unavailable to it by construction (0041: a string literal is a grammar
  rule). `_t`/`_word` produced a string in *build* position since 0056, but `parse_core` had no
  arm for it at all: `_store X _t foo` parsed as two `AName`s and died on arity. The first attempt
  at a one-liner went the other way — nesting core ops, `_exec _read PRS _word <path>`.
- **Decision:** two halves. **`_word` joins the operand keywords** (`_get`/`_int`/`_float`/`_bind`)
  as `AWord`: keyword plus exactly one token, already counted `j + 2` by `Lex.consume_arg`, worth
  that token's own text (`raw`, so `_word 1.50` is `"1.50"` and not `"1.5"`). It also gets the nud
  from 0056, so a terminal reads the same in every position. **Core instructions stay unnestable**
  in operand position: the operand keywords are a *closed category*, not a general mechanism.
- **Consequences:** the whole bootstrap is two lines — `_read PRS _word <path>` then `_exec PRS` —
  with no grammar and no switch (0058). The rejected alternative is the interesting half: nesting
  would make the segmenter's arity count recursive, which is the one property konzept §1.3 buys
  with fixed arity, and it would buy exactly one saved line, since ACC/OP keeps the destination
  explicit anyway (`_read` writes into its first operand *and* returns the value). A corpus case
  `core-op-not-an-operand` pins the rejection, so it cannot drift back in unnoticed. The bind
  guard gained one arm: a string-valued `NLit` binds to a `string` or `nil` slot — previously
  unreachable, because the only string literal was a `_quote` match, which skips the guard (0044).

## 0058 — ProScript is a program, not part of the interpreter

- **Status:** accepted · 2026-08-15 · sprint `file-io-names`
- **Context:** the bootstrap was loaded by a `--prelude` switch, which made it the one program the
  interpreter had to know about. Since 0051/0053 a program can read a file and `_exec` its text —
  so the switch does something the *language* can now do, and the bootstrap's privileged status
  outlived its reason.
- **Decision:** the prelude becomes **ProScript** and moves to `examples/proscript.prs`, beside the
  other example programs; its guided reading moves to `docs/examples.md`. `--prelude` is deleted.
  A program loads its own language (`_read PRS _word examples/proscript.prs`, then `_exec PRS`) and
  paths resolve against cwd (0057), so examples run from the repo root. **The REPL starts bare** —
  core only. It gets no back door to a bootstrap the language just stopped needing one for.
- **Consequences:** the corpus runner still needs ProScript for its `+proscript` cases, and it is
  **test infrastructure, not a language feature** — so it holds a wired path (`proscript_path` in
  [main.ml](../bin/main.ml)) instead of a switch. That wiring is **temporary**, recorded as
  BACKLOG 13 so the planned corpus rework picks it up rather than inheriting it silently. The
  marker file is renamed `+prelude` → `+proscript` across all 30 opted-in cases. Nothing else about
  the mechanism changes: ProScript is still driven as its own token stream with its own `src` name
  (`<proscript>`), because concatenating it with the case source would make every reported line an
  offset into the pair (0048).

## 0057 — The source designation sits on the token, and paths resolve against cwd

- **Status:** accepted · 2026-08-15 · sprint `file-io-names` · settles the mechanism 0054 left open
- **Context:** 0054 decided *that* a source is named and left the *how* to the spec, noting the
  designation would sit "on the stream, not on the token". Building it showed the two halves of that
  entry pull apart: a stream-level name is wrong exactly where the decision exists for. A macro
  defined in `lib.prs` and activated from `main.prs` is parsed lazily at activation, so it would
  report the *caller's* stream. 0054 anticipated this in its own consequences without following it
  through. Separately, 0054 deferred path resolution to whatever mechanism won.
- **Decision:** `tok` gains `src` next to `line`, and `describe_tok` renders both. `frame` carries it
  too, so `Frame.context` distinguishes a nested top level (`top-level (lib.prs)`) from the outer
  one instead of showing two identical entries. **Paths resolve against the current working
  directory**, not against the importing file. The name of an `_exec`-driven stream is the *key* the
  string came from (`<_exec IMPSRC>`), because a string in the dict carries no provenance.
- **Consequences:** the token-level choice is the same argument ADR 0043 used for spans, and costs
  one word per token (OCaml shares the string); no match site breaks, since all ~97 match on `t.k`.
  cwd resolution keeps `_read` honest as a *data* op — it cannot know who called it — and needs no
  dynamically-scoped "current source", i.e. no second global state machine beside dict and grammar.
  The price: an imported prelude cannot find its neighbour by relative path. That is acceptable only
  while the prelude stays one file (out of scope this sprint) and is the natural moment to revisit,
  together with idempotence. Naming a stream after its key is the honest floor, not the ceiling:
  giving the *path* instead would mean provenance on the value, which ADR 0051 deliberately avoided.
- **Test note:** none of this is visible to the corpus — `out.error` stores only the error *class*,
  never the message text. Source identity is pinned by unit tests, and that gap is a property of the
  oracle, worth remembering before trusting the corpus as the net for any message-shaped change.

## 0056 — A terminal is a string; the pattern element stays, and gains a nud

- **Status:** accepted · 2026-08-15 · sprint `file-io-names` · resolves BACKLOG 7
- **Context:** `_t foo` produces a `Term` value — a meta constructor whose only content is a name.
  Since ADR 0039 a name *is* expressible: it is a string. BACKLOG 7 proposed dropping both `Term`
  and the `PTerm` pattern element, letting a bare `"foo"` inside a pattern mean "match this
  terminal". That half does not work: pattern bodies are read by `Build`'s meta cursor
  (`build.ml`), not by the Pratt parser, and `"…"` is a *grammar rule* since ADR 0041 — the meta
  cursor never runs the grammar. A bare `"foo"` in a pattern would require `"` back in the meta
  lexer, i.e. the exact privilege 0041 removed.
- **Decision:** split BACKLOG 7 along that line. The **value constructor** `Term` and the slot type
  `TTerm` go; the **pattern element** stays and is renamed `_t` → `_word` (0055). `_word foo`
  yields the string `"foo"`. "In any position" is realised by giving `_word` a **nud** that builds
  a string literal node via the existing `NBuild` mechanism (ADR 0010) — so `x = _word moin` binds
  `"moin"` where it is a `trailing token "moin"` ParseError today. `_word`, not `_str`: it quotes
  exactly one token, while `"…"` owns arbitrary text.
- **Consequences:** one meta value leaves the model; the bind guard (§4.2) has one category less to
  separate and the planned `_token` instruction is unnecessary. `_unpackmacro` (BACKLOG 6) becomes
  nearly free, since token↔string turns trivial. The nud forces a dispatch adjustment: a `_word` in
  expression position must be exempt from `has_meta_block`'s `UMeta` routing (ADR 0006/0011),
  exactly as inline `_macro`/`_pattern` already are. `PTerm` sits in the rule-head index, in the
  `_opt`/`_rep` structure checks and in the match — the area where a regression is least visible,
  which is why BACKLOG 7 deferred it and why the corpus, not the unit tests, is the safety net here.

## 0055 — The core instruction names are renamed in one pass

- **Status:** accepted · 2026-08-15 · sprint `file-io-names`
- **Context:** the instruction set grew over four sprints and carries names from eras that no longer
  exist. `_whilenz`/`_whilelz` are branch-on-zero vocabulary from the `_brz` mechanism ADR 0027
  deleted; `_expr` installs a grammar *rule*, not an expression; `_nt`/`_t` are BNF terms for
  something that is not a nonterminal — `_nt` names a binding target with a precedence, which is
  what the internal `slot` record ([types.ml:109](lib/types.ml#L109)) has always called it. A core
  whose thesis is minimality can least afford wrong names: it has no library for them to hide in.
- **Decision:** rename in one pass — `_read`→`_input` (forced, see 0052), `_delete`→`_del`,
  `_whilenz`→`_whilenot0`, `_whilelz`→`_whileneg`, `_expr`→`_rule`, `_exprright`→`_ruleright`,
  `_nt`→`_bind`, `_ntcollect`→`_bindcollect`, `_ntdefer`→`_binddefer`, `_t`→`_word` (0056).
  `_bind` because it names the *action*, a verb like `_store`/`_append`, leaving `slot` free as the
  name of the internal structure instead of spending one word on two layers. Semantics and arity
  are untouched. `_and`/`_or`/`_xor` are deliberately **not** renamed, though they collide with the
  prelude's logical `and`/`or` — keeping the blast radius reviewable.
- **Consequences:** every name appears in `oracle.ml` (serialisation), `build.ml`/`eval.ml`
  (dispatch), `prelude/prelude.prs`, `konzept.md` §1.4 and in every corpus `out.dict`/`out.parse` —
  so the corpus is blessed **per package**, never once at the end. `_whilenot0` is the first core
  name containing a digit; this is lexically free, because classification reads the *first*
  character (§1.3) and that is `_`. BACKLOG 11 will later dissolve the `_bind` family into
  `_collect <sort> _bind X`, renaming two of these heads a second time — the accepted price for
  keeping this sprint clear of parser composition.

## 0054 — A source has an identity, and errors name it

- **Status:** accepted · 2026-08-15 · sprint `file-io-names` · extends 0048
- **Context:** once `_exec` can drive foreign source (0053), the §10 error column is incomplete:
  `line 12` is unresolvable in a program with imports. ADR 0048 already decided *for this reason*
  to run prelude and source as separate token streams rather than concatenating them — so that a
  line number means something. That is only half the statement: a line means something once it is
  said what it is a line *in*.
- **Decision:** a token stream carries a source designation, and the error formatter emits it
  alongside the line and the frame chain.
- **Consequences:** the designation sits on the stream, not on the token (`tok` already has `line`).
  A macro body parsed at first activation must still be able to name its source — the same
  requirement that put spans on the token rather than in a source table (ADR 0043); the mechanism
  is left to the spec. This also decides how a path resolves (relative to cwd vs. relative to the
  importing file), which is why that question is deliberately not answered before this entry.

## 0053 — Import is `_exec` on a string, driven live

- **Status:** accepted · 2026-08-15 · sprint `file-io-names`
- **Context:** loading another Protos program means executing source text. The obvious route — wrap
  it in a macro and `_exec` that — cannot work: `Eval.ensure_body` segments and parses the **whole**
  body at first activation under the macro's frozen `cap` (ADR 0031). An imported file that installs
  grammar would not see its own rules for later units of the same body, restricting import to files
  that grow no syntax, i.e. to the uninteresting case. Making bodies parse live is BACKLOG 4, a
  sprint of its own. Only `drive_frame0` parses live, unit by unit — the path `bin/main.ml` already
  takes for `--prelude`.
- **Decision:** a string operand of `_exec` is tokenized and driven as a **nested top level**
  (`drive_frame0`), not activated as a frame. Loading source is therefore a composition of `_read`
  and `_exec`, and the surface `import "…"` is a prelude rule, not core support. No `_load` head:
  an extra core head coupling I/O to execution contradicts ADR 0026.
- **Consequences:** `_exec` carries two semantics on one head — macro means activation under a
  frozen `cap`, string means a live drive. Defensible, because source text has no capture: it was
  never built against a grammar. It is still a case distinction and belongs in `konzept.md` §6.5 as
  one. No idempotence: a file imported twice runs twice. A load-once register cannot sit on `_read`
  (which must be allowed to re-read a data file), and while the prelude stays one file (deliberately
  out of scope this sprint) no diamond arises — so the rule is documented, not built.

## 0052 — stdin becomes `_input` and yields a string

- **Status:** accepted · 2026-08-15 · sprint `file-io-names`
- **Context:** the rename is **forced, not cosmetic**. Fixed arity is the invariant that makes
  separator-free segmentation possible (§1.3, §1.4), so `_read <key>` (one operand) and
  `_read <key> <path>` (two, ADR 0051) cannot be the same head. Separately, the stdin op parses its
  line as a number — `int_of_string` with a fallback to `float_of_string`
  ([eval.ml:296](lib/eval.ml#L296)), which defines the number format as whatever the OCaml runtime
  happens to accept. That was a workaround from a time when no value could hold a line of text.
- **Decision:** the stdin op is `_input <key>` and yields the line as a **string**. String→number is
  the existing operand form `_int`/`_float` (ADR 0042), which gains a string case. BACKLOG 6 already
  named this residue and classified it as not a meta feature.
- **Consequences:** `_input` can no longer fail with "not a number" — the error moves to the
  coercion, where it belongs, and becomes optional rather than unavoidable. `_read` appears in no
  prelude and no corpus case today, so the rename is cheap; the opcode name is asserted in
  `test/test_protos.ml` and in the oracle's serialisation.

## 0051 — File I/O is two ops on whole files, not handles

- **Status:** accepted · 2026-08-15 · sprint `file-io-names`
- **Context:** the interpreter is closed off from the world: nothing enters but one stdin line,
  nothing leaves but `_print`. Since ADR 0039 a file's content *is* an expressible value — a string
  is the char case of the sequence.
- **Decision:** `_read <key> <pathstring>` and `_write <key> <pathstring>`, whole file as a string.
  No handles, no streams, no open/close.
- **Consequences:** a handle would be a new value type — or an int table inside the interpreter,
  i.e. a third piece of hidden global state next to the dict and the grammar — plus four ops instead
  of two. The price, taken deliberately: no large files, no line-wise streaming. For an interpreter
  whose dict is an in-process hashtable that is not a real loss. A missing file is a `RunError`
  naming the path. Corpus cases that write need a path that does not leak into the repo and a
  cleanup rule, since the runner is a `dune test` gate and must stay reproducible.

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

## 0033 — Top-level segmentation is a pull cursor (realises the top-level half of 0028)

- **Status:** accepted · 2026-07-28 · sprint `structured-control`
- **Context:** ADR 0028 established that removing forward jumps lets segmentation become lazy, and
  left the follow-through to a later sprint. `main.ml` still computed the whole unit table up front
  (`Lex.segment (tokenize src)` over prelude+source in one pass) and handed the array to
  `drive_frame0`. That eager pass is precisely what ADR 0020 named as limit (iii): a delimiter
  registered by the prelude arrives too late, because every boundary was already decided.
- **Decision:** `Lex` gains a `cursor` + `next_unit` pull API; `segment` becomes a thin drain over
  it and stays the eager form for macro bodies (§5.2, one cached parse per value) and for the tests
  that assert unit boundaries. `Eval.drive_frame0`/`run_toplevel` now take the raw `tok array` and
  pull one unit at a time: unit *i* is parsed **and fully evaluated** before unit *i+1*'s extent is
  computed.
- **Consequences:**
  - **Behaviour-neutral by construction, and measured so:** `next_unit` is still purely lexical
    (konzept §1.3), so this moves *when* a boundary is decided, not *what* decides it. All 80 unit
    tests and 23 corpus cases pass with no re-blessing.
  - The value delivered is the seam, not an observable feature — deliberately so. It is only worth
    having because a grammar-aware boundary follows; standing alone it would be speculative
    structure.
  - `run_toplevel : tok array -> unit` (was `tok array array`), which is also simply a nicer API —
    callers no longer segment by hand.
  - Does **not** touch macro bodies: `ensure_body` still segments the whole body eagerly at first
    activation. Making *those* lazy is the `cap`-freeze question, which stays closed (ADR 0031).
  - ADR 0028 stays `proposed`: its `_delim`/multi-line-block half is not done, and 0020/0023 are
    still open. This entry realises only the mechanism, not the payoff.

## 0032 — The frame stack pays for itself as the `RunError` context; no pop on the error path

- **Status:** accepted · 2026-07-28 · sprint `structured-control`
- **Context:** after 0024–0027 stripped the instruction pointer and the label table, the frame stack
  was read by nothing in the interpreter — `push`/`pop` maintained it only so `depth` could guard
  runaway recursion, `Frame.current` was referenced solely by its own unit test, and `frame.fid` was
  written but never consumed. Meanwhile `types.ml` §10 has always claimed a `RunError` carries a
  "frame-chain (body_id stack) + ip" context column, which it did not. Options: delete the stack and
  keep a bare counter, or make it deliver the documented context.
- **Decision:** deliver the context. `Frame.chain`/`Frame.context` format the live `body_id` stack
  (`" in macro#1 <- macro#2 <- top-level"`), `Frame.current` is deleted, and `fid` now has exactly
  one consumer. Crucially `activate` **stops popping on the error path**: an error aborts the whole
  run (nothing between it and `run_source` catches a `RunError`), so leaving the stack intact is what
  lets `drive_frame0` format the chain at the catch site. `Frame.reset` at the start of every run
  clears it, which the REPL already did per input.
- **Consequences:**
  - Deleting the stack instead was rejected: in a language whose control flow is nested macro
    activations, "where did this fail" is worth more than the ~20 lines it costs, and §10 promised it.
  - Formatting at one catch site (rather than at each of the ~25 `raise (RunError …)` sites) is what
    keeps the diff small — the price is that the chain is the one at *unwind* time, which is the same
    stack because nothing pops on the way out.
  - `out.error` compares only the error *class*, so the corpus is unaffected. One unit test asserted
    an exact message and was updated; `t_error_context_chain` now pins the nested shape.
  - The `+ ip` half of §10's promise stays unfulfilled and is now unfulfillable — there is no
    instruction pointer since 0024–0027. The comment is corrected in place.

## 0031 — An inline macro's `cap` is its parse-time grammar, not its build-time grammar

- **Status:** accepted · 2026-07-28 · sprint `structured-control`
- **Context:** the language had two freeze points for `macro.cap`. A named macro (`M = _macro … _end`,
  a `UMeta` unit) is built when the unit executes, so its `cap` is the grammar at that moment — and
  because each execution of the definition creates a *new* macro value, that is self-consistent. An
  inline `_macro … _end` (`NBuild`/`AMacro`, ADR 0010/0029) is memoised: the value is created **once**
  but its site runs many times, so "the grammar when it was built" means "the grammar during whichever
  activation happened to reach this site first". `build.ml` admitted as much ("just at first eval, not
  install"). Inside a macro body the two moments genuinely diverge: the whole body is parsed at first
  activation under `macro.cap`, but a later body unit builds its inline macro only when execution
  reaches it — a rule installed by an earlier body unit sits in between.
- **Decision:** an inline macro captures the grammar its source slice was **parsed** under. `NBuild`
  and `AMacro` gain a `grammar` field, filled from `st.g` in `capture_build`/`defer_wrap`/`parse_core`;
  `Build.build_one ~cap` threads it into `bstate`, and `build_macro` reads `st.cap` instead of
  `!Grammar.current`. Inside a macro body this makes the inline macro's `cap` equal to the enclosing
  body's `cap`. The rule is now sayable in one line: *an inline macro literal freezes lexically, an
  executed macro definition freezes dynamically.*
- **Consequences:**
  - Building still happens at first eval — it must, because it allocates a `body_id` and the §4.1
    parse invariant forbids side effects. Only the captured grammar moves; ADR 0010's build-once
    identity is untouched.
  - Snapshotting a persistent grammar is a pure value copy, so the parse stays pure.
  - Verified behaviour-neutral on the existing suite: all 79 unit tests and all 23 corpus cases pass
    **unchanged** — no `out.dict` needed re-blessing, so no inline macro in the prelude or corpus was
    built at a different `gv` than it was parsed. The corpus therefore did not cover this at all; the
    new `t_inline_cap_is_parse_time` is the regression net, and it was confirmed to fail under the
    old build-time freeze.
  - `artefacts/spec-interpreter1.md` §7 ("`_macro` … friert `cap = !current` ein") stays accurate for
    the `UMeta` path only; this entry is the correction for the inline path.
  - Does **not** touch the `cap`-freeze itself, which stays: it is what allows `macro.parse` to be one
    unconditional cache with no gv-invalidation (the mechanism ADR 0030 deleted).

## 0030 — The top-level unit cache is dead code and is removed

- **Status:** accepted · 2026-07-27 · sprint `structured-control`
- **Context:** `lib/cache.ml` held a `(unit index → gv × unit_parse)` cache for frame 0. Its whole
  purpose was the backward jump (konzept §6.3): re-reaching a unit re-parsed it only if the grammar
  version had moved on since. Macro bodies never used it — their parse lives in `macro.parse` and
  never invalidates (§5.2).
- **Decision:** delete the module. With 0024–0027 there is no backward jump, so every top-level unit
  is reached exactly once and `Cache.find` can never hit. The driver now parses each unit with the
  grammar current at that point and evaluates it immediately.
- **Consequences:**
  - `corpus/jump-backward-over-expr` (the case that exercised the re-parse path) is deleted rather
    than migrated — the path it covered no longer exists.
  - "Unit *i* parses under the grammar unit *i−1* installed" is still the load-bearing property and
    is still observable via `--parse-dump` (`Eval.parse_log` keeps the gv column).
  - If lazy segmentation (0028) ever reintroduces re-reachable units, this comes back as a new
    decision, not as a revert.

## 0029 — A core operand may be an inline `_macro … _end` (`AMacro`)

- **Status:** accepted · 2026-07-27 · sprint `structured-control`
- **Context:** `_whilenz`/`_whilelz` (0024) take a macro as their second operand, and the prelude
  writes that body inline: `_whilenz K _macro … _end`. But `arg` only had `AName`/`ADeref`/`ALit` —
  a `UCore` operand could not hold a macro at all. That is why `_store`/`_delete` carrying a meta
  block are routed to `UMeta` instead (ADR 0011).
- **Decision:** add a fourth operand form, `AMacro of tok list * value option ref`. `parse_core`
  captures the balanced block as a raw slice; `arg_value` builds it via `Build.build_one` on first
  evaluation and memoises it — the same build-once contract as `NBuild` in expression position
  (ADR 0010).
- **Consequences:**
  - A loop body keeps **one** identity across all iterations. Binding it to a key instead
    (`BODY = _macro … _end` before the loop) would allocate a fresh `body_id` on every execution of
    the enclosing macro and clobber that key under nesting — which is why this is a core change and
    not a prelude idiom.
  - `_exec` accepts the inline form too, for free.
  - Routing these units to `UMeta` (the `_store` precedent) was rejected: `eval_build` lives in
    `build.ml`, which `eval.ml` depends on, so a loop implemented there would invert the module
    dependency.
  - `corpus/inline-loop` now pins the build-once property through a loop body rather than through a
    backward jump.

## 0028 — Removing forward jumps unlocks lazy segmentation (follow-up sprint)

- **Status:** proposed · 2026-07-27 · sprint `structured-control`
- **Context:** segmentation must be purely lexical and eager today because `segment` has to produce a
  label table of unit indices *before* any grammar exists (ADR 0021, konzept §1.3). That circularity is
  what blocks a delimiter table (`_delim { }`) and multi-line `{ … }` blocks (ADR 0020/0023).
- **Decision:** once 0024–0027 land and no jump can target a unit index, segmentation may become lazy —
  units produced on demand, with the grammar available at segmentation time. Deliberately **not** part of
  the `structured-control` sprint: that sprint only removes the blocker.
- **Consequences:**
  - ADR 0021's argument "EOL cannot be dropped, it is the instruction boundary" loses its premise. EOL
    stays untouched in `structured-control`; revisiting it is this entry's sprint.
  - 0020 and 0023 should be decided together with this one, not piecemeal.

## 0027 — Non-local exit is dropped without replacement; `break` comes from the condition key

- **Status:** accepted · 2026-07-27 · sprint `structured-control` (AD-4)
- **Context:** `Lbl` values plus `#jmp` gave longjmp semantics with body-identity checks (konzept §6.2):
  non-local exit from nested frames, exercised by `corpus/unwind-hook` and the early abort in
  `corpus/recursion`. Removing the label machinery removes that capability. Options weighed: keep a
  minimal `_return` (abort current frame), introduce a structured escape value, or drop it entirely.
- **Decision:** drop it entirely for this sprint. `break`/`continue` are covered by 0024 (write the
  condition key from inside the body); early exit from a macro is expressed by wrapping the remainder of
  the body in a one-shot loop. No `_return`, no escape type.
- **Consequences:**
  - `corpus/unwind-hook` is deleted; `corpus/recursion` is rewritten to prove the one-shot-loop idiom
    keeps recursion expressible — that rewrite is the load-bearing evidence for this decision.
  - `_lblof` (konzept §11) and the whole computed-jump branch disappear from the roadmap.
  - `--test-lbl` in `bin/main.ml`, the `#jmp` prelude rule and the `Lbl` value type are removed.
  - ADR 0021 is **partly stale from here on**: its rationale rests on `_brz`/`#jmp` setting the
    instruction pointer to `units_toks.(ip)`. That mechanism is gone; prec 10 is free again. 0021 stays
    as written (append-only) — this entry is the correction.
  - If the restriction proves too tight in practice, restoring a frame exit is its own sprint.

## 0026 — `if` stays derivable: no `_ifz`/`_ifnz` core instruction

- **Status:** accepted · 2026-07-27 · sprint `structured-control` (AD-3)
- **Context:** with 0024 in place, a conditional is a loop that runs at most once (first body line clears
  the condition key). A dedicated `_ifnz` would be arity-2 and trivial to implement, and would make
  `IF_ELSE_M` obviously readable.
- **Decision:** no. Anything the prelude can build does not belong in the core — that is the point of
  Protos. `IF_ELSE_M` remains a single prelude rule with an `_opt` else branch (ADR 0015 unchanged).
- **Consequences:**
  - The `IF_ELSE_M` site needs an `ELSE` sentinel and clobbers `ACC`; it must carry a comment explaining
    the one-shot-loop encoding, or it is unreadable.
  - Revisit if the prelude's control-flow section becomes unmaintainable.

## 0025 — Loop polarity is positive: `_whilenz` / `_whilelz`

- **Status:** accepted · 2026-07-27 · sprint `structured-control` (AD-2)
- **Context:** the draft `prelude/prelude_whilez.txt` uses `_whilez` (loop while zero), inherited from
  `_brz`'s inverted reading. `while cond do …` reads positively, so every condition has to be negated.
- **Decision:** `_whilenz <key> <macro>` loops while `key != 0`; `_whilelz <key> <macro>` loops while
  `key < 0`.
- **Consequences:**
  - Measurable gain in the draft: the `_exec NOT_M` line after each condition evaluation in `WHILE_M` and
    in the comparison macros disappears.
  - Breaking with the `_brz`/`_brlz` naming lineage costs nothing — those instructions are deleted in
    this same sprint.
  - `prelude/prelude_whilez.txt` is therefore a **reference, not a template**: every loop in it must be
    inverted when carried over.

## 0024 — The loop condition is a key, not a macro

- **Status:** accepted · 2026-07-27 · sprint `structured-control` (AD-1)
- **Context:** `_whilenz` needs a condition. Either a **key** (re-tested each iteration, body must write
  it) or a **macro** (`_exec`d each iteration, its result tested). The macro form looks more convenient:
  the caller does not have to thread re-evaluation.
- **Decision:** key form — `_whilenz <key> <macro>`, fixed arity 2, same shape as the deleted
  `_brz <key> <target>`. The macro operand may be a key or an inline `_macro … _end` (ADR 0010).
- **Consequences:**
  - The "every caller threads re-evaluation" objection does not hold: exactly one site threads it,
    `WHILE_M` in the prelude, in two lines. The surface `while … do …` (with its `_ntdefer` condition
    slot, ADR 0019) is unchanged.
  - **`break` is free** — the body writes the condition key. The same trick gives one-shot execution,
    which is what 0026 builds `if` on, and what `ISZERO_M`/`ISNEG_M`/`AND_M`/`OR_M` are built on.
  - Smallest possible core: the macro form would have needed replacement constructs for both.

## 0023 — Quirk 3 is only half-solved: core ops are units, expressions are not (supersedes 0012)

- **Status:** proposed · 2026-07-26 · sprint `patterns-inline`
- **Context:** ADR 0012 backlogged "multiple expression units per line" and predicted the fix would be
  "an explicit statement-separator token that `consume_to_eol` treats as a boundary". This sprint
  shipped a separator (0021) — but at the **grammar** layer, not the segmentation layer, so 0012's
  prediction was wrong about the mechanism and its Status is now misleading. Measured after 0021:
  `x = 1 : print 5` works, but 0012's original case `i = i - 1 : _print i` is **still** a ParseError.
- **Decision:** close 0012 as superseded and restate what actually remains. The residual is *not*
  about separators at all — it is that **core ops are units and expressions are expressions**, two
  disjoint syntactic categories. `_print i` is dispatched by `parse_unit` via `Lex.core_arity`
  self-segmentation and never reaches the Pratt parser; the `:` rule can only sequence things the
  Pratt parser can produce. Bridging the two (so a unit can appear in expression position, or a
  block can hold units) is the same underlying gap as the multi-line `{ … }` limit in 0020.
- **Consequences:**
  - Expression-only sequencing is done and shipped; no separator work is outstanding.
  - The remaining gap is a **category** problem, not a syntax problem, and is entangled with the
    segmentation question in 0020. Both should be decided together, not piecemeal.
  - Kept `proposed` as a live backlog item, replacing 0012 in that role.

## 0022 — List consumption and strings become their own sprint; the instruction set is not fixed

- **Status:** superseded by 0036, 0038 · 2026-07-26 · sprint `patterns-inline`
- **Context:** the `patterns-inline` sprint plan scoped list *consumption* (`_len`/`_nth`/`_head`/
  `_tail`/iteration) as a follow-up plan **inside this sprint**, on top of the build/collect half that
  shipped. It was never planned or built — lists remain inert (bindable, comparable, printable as a
  whole). The sprint instead expanded into `_ntdefer`, short-circuit logic, `exec`, increment/
  decrement, expression blocks and the statement separator.
- **Decision:** do not stretch this sprint further. Move list consumption into a **sprint of its own**,
  together with **strings**, which are still missing entirely from the value model. The concrete
  instruction set is deliberately left open — `_len`/`_nth`/`_head`/`_tail` was a sketch, not a
  commitment, and strings will likely reshape it (a string is arguably a list of chars, so the two
  should be designed against one another rather than bolted together afterwards).
- **Consequences:**
  - Lists stay inert until that sprint. `corpus/list-literal` and `comma-list` cover build+collect only.
  - Sequencing matters: the branching rework (structured `_whilez`-style control flow) is planned
    first, and iteration primitives depend on what control flow ends up looking like — designing list
    iteration before that would likely be wasted.
  - ADR 0016 (strict separated-list syntax) stays `proposed` and folds naturally into that sprint.

## 0021 — Statements are a grammar rule, not an engine feature: infix `:` at prec 0, `=`/`#jmp` moved to 10

- **Status:** accepted · 2026-07-26 · sprint `patterns-inline`
- **Context:** an experiment (`_expr 80 _pattern _nt STMT _t : _end #nop`) tried to introduce
  statements and failed three ways: `print 10 :` → `RunError: expected a value`, `i ++ : print 10 :`
  → `ParseError: trailing tokens`. The proposal on the table was to drop EOL as an expression
  terminator entirely and add an `_exprstmt` **core instruction** to mark a unit as continuable.
- **Decision:** neither. Statements need **no engine change** — the failures were a precedence bug
  and a shape bug in the rule, both fixable in the prelude.
  - **EOL cannot be dropped.** It is not an expression terminator but the *instruction boundary*:
    `segment` returns units plus a label table of **unit indices**, `Lbl (frame, idx)` holds one,
    and `_brz`/`#jmp` set the instruction pointer to `units_toks.(ip)`. Without EOL a file is one
    unit and every jump target disappears — the entire control-flow layer (`while`, `if`, `and`/`or`)
    rests on it. This is also *why* segmentation must stay purely lexical (konzept §1.3): it runs
    before any grammar exists.
  - **A separator is structurally infix.** A postfix rule ends after the `:`; `led_loop` then sees a
    nud rule, stops folding, and `parse_expr` reports trailing tokens. Hence
    `_exprright 0 _pattern _nt STMT _t : _nt STMTREST _end SEQ_M`, right-associative so
    `a : b : c` = `a : (b : c)` and `SEQ_M = _macro STMTREST _end` reduces to the last expression
    (C's comma operator).
  - **Prec 0 is the only correct level, so `=` and `#jmp` move to 10.** The `RunError` came from
    prec 80 binding *tighter* than `print` (40), pulling `:` into its operand: `print (10 :)` → `#nop`
    → Nil → value-typed slot rejects it. A separator must bind looser than everything. Prec 0 was
    occupied by `=` (`_exprright 0`) and `#jmp`; because `=` parses its RHS at `loosest` (ADR 0020),
    it swallowed the separator — measured: `x = 1 : print 5` left **x nil**. All other prelude rules
    sit at ≥ 30, so the renumbering is collision-free.
- **Consequences:**
  - `x = 1 : print 5 : x = x + 41` → x = 42; `( 7 : 8 : 9 )` → 9. Corpus `stmt-sequence`.
  - The real payoff is `{ … }`: a block slice comes from an already-EOL-bounded unit and can
    therefore never contain a newline, so without a joiner a block held exactly one expression.
    `{ i ++ : print i : i ++ }` now works and stays repeatedly activatable.
  - Behaviour-neutral for existing code: across the corpus **no `out.trace` changed** (only
    `out.dict`, from the three new prelude keys).
  - **Known limit — `:` separates, it does not terminate.** `a : b :` is a ParseError; the infix
    rule's right operand is mandatory. An optional right slot would need `_nt STMT _opt _t : … _end`,
    which `build` rejects: a led rule requires a terminal *directly* after the lead slot
    (`PSlot :: PTerm`), not an `_opt`. Fixing that is a real (small) engine change, deliberately
    deferred. Corpus `stmt-sequence-trailing` is the guard that it cannot change unnoticed.
  - EOL therefore remains the statement terminator; `:` only fills in where no newline can go.

## 0020 — `slotPrec`'s terminal-followed floor is `loosest` (−1), not 0; `{ … }` is an expression block

- **Status:** accepted · 2026-07-26 · sprint `patterns-inline`
- **Context:** an experiment to make `{ … }` a universal replacement for `_macro … _end` surfaced
  that `( x = 1 )` is a `ParseError` — and so is `{ x = 1 }`. Cause: `slotPrec` returned **0** for a
  slot immediately followed by a terminal, while `led_loop` folds only rules with `prec > min_prec`.
  Precedence-0 operators (`=` via `_exprright 0`, `#jmp`) were therefore locked out of *every*
  terminal-followed slot. The 0 came from the v2 spec (§2) and was never a deliberate cap — −1 was
  already in use as a real `min_prec` elsewhere (`parse_expr`'s top level, and an `_exprright 0`
  rule's trailing slot at prec−1).
- **Decision:** introduce a named `Grammar.loosest = -1` and use it both as `parse_expr`'s top-level
  floor and as `slotPrec`'s `next_is_term` result. Rule precedences are non-negative by
  construction — `read_int` accepts only `TNum (Int _)` and the tokenizer classifies a chunk as a
  number only when it starts with a digit (a sign is a separate token, konzept §1.3), so `_expr -1 …`
  cannot lex — hence −1 is below all of them. `min_int` was considered and rejected: it buys no
  additional headroom over a provably-non-negative range, and a sentinel that cannot be used in
  arithmetic is worse than an ordinary int. Loosening is safe because the following terminal has no
  led rule of its own and stops the fold regardless of `min_prec`.
  Separately, the prelude gains `{ e }` as an **expression block** — a `_ntdefer` slot (ADR 0019)
  binds the slice as a macro and `BLOCKLIT_M = _macro BLOCK_M _end` reduces to exactly that macro,
  the macro-typed twin of `IDENT_M` for parentheses.
- **Consequences:**
  - `( x = 1 )`, `{ x = 1 }` and assignments in any terminal-followed slot now parse. Verified
    behaviour-neutral otherwise: across the whole corpus **no `out.trace` changed** (only `out.dict`,
    from body-id renumbering).
  - `{ e }` is a storable, repeatedly-activatable macro literal: `x = { a ++ }` then `exec x`.
  - **`{ … }` is explicitly *not* a general `_macro … _end` replacement.** Three separate limits, none
    of them fixable in `slotPrec` or `_ntdefer`: (i) a deferred slot holds exactly one *expression*,
    (ii) core ops (`_print 100`) are units, not expressions, and (iii) a multi-line `{ … }` does not
    survive segmentation, which is purely lexical (konzept §1.3) and hardcodes `_macro`/`_pattern`/
    `_opt`/`_rep` as its block openers. Making (iii) work needs the *segmenter* to know `{`/`}`;
    registering them at runtime does not help because `main.ml` segments prelude+source in one pass
    up front, so a prelude-registered delimiter would arrive too late (it would work in macro bodies
    and the REPL only — a worse inconsistency). Left open deliberately.
  - **Known follow-on:** the static bind guard (§4.2) rejects an `NRule` for a non-value slot, so
    `while … do { … }` is a ParseError — a rule's produced type is not statically known, and the
    guard assumes rules yield values. `{ … }` therefore composes into expressions but not yet into
    macro-typed slots. Separate decision.

## 0019 — `_ntdefer`: a deferred slot is a re-wrapped inline `_macro`, not a new value type

- **Status:** accepted · 2026-07-26 · sprint `patterns-inline`
- **Context:** two features needed an operand that is *parsed* but not *evaluated*: short-circuit
  `and`/`or` (the right operand must not run when the left already decides), and a `while`
  condition that re-evaluates per iteration without the caller writing `_macro … _end` by hand.
  Both were parked as "v4 `_ntdefer`". Three routes were on the table:
  (a) capture the slot's raw tokens without parsing — rejected, a raw scan cannot know where a
  trailing operand ends, so `a and b or c` would swallow `or c`;
  (b) a new `Thunk of node` value — correct, but `value` is matched exhaustively across
  `type_of`/`tag_ok`/`coerce`/`oracle`/arith (AGENTS.md forbids wildcards), so one variant ripples
  through the whole interpreter;
  (c) parse the slot normally, then re-wrap the *consumed token slice* as an inline `_macro … _end`.
- **Decision:** (c). `_ntdefer K` marks the slot `defer = true` and forces `typ = TMacro`;
  `Parse.walk` records `st.pos` around the ordinary `parse st sp`, then binds
  `NBuild (_macro :: slice @ _end)` instead of the parsed node. Precedence is untouched — the real
  parse still decides the extent — and the existing NBuild machinery (build-once memoisation,
  the `_macro`-head type guard, `_exec`, `exec`, `coerce`, the oracle dump) carries the rest with
  no new value type and no `eval.ml` change. An operand that is *already* an explicit inline
  `_macro … _end` passes through unwrapped, so a deferred slot accepts both forms and the previous
  `while _macro … _end do …` spelling keeps working.
- **Consequences:**
  - `and`/`or` become short-circuit; the prelude binds the right operand to a macro-typed key
    `OPD` and reads it as `ACC = exec OPD`. Reading the result *after* activation is what makes it
    nesting-safe: the deferred body may clobber `ACC`/`OP`/`OPD` freely.
  - The §6.3 aliasing invariant is deliberately widened: a deferred slot's expression runs *after*
    all sibling slots are already written to the dict (and possibly many times), so it observes
    them bound. A rule macro must therefore read each deferred slot exactly once, and never rely on
    a dict key surviving across an `exec` of one.
  - Two gates, both `BuildError`: a led rule's *leading* slot cannot be deferred (it is parsed by
    `led_loop` before the rule is known, so its extent is unrecoverable), and `_ntdefer` is
    rejected inside `_rep` (it would break `walk_rep`'s flat one-value-per-iteration contract).
  - **Known limitation:** a deferred slot that is the *last* pelem of a high-precedence rule parses
    at that rule's precedence (`Grammar.slot_prec`), so e.g. the trailing `else` branch of the
    prec-100 `if` rule cannot take a bare expression — it still needs `_macro … _end`. Deferring
    `if`/`then`/`else` is therefore left out of this change; making statement-level trailing slots
    parse loosely is a separate decision about `slot_prec`, not about `_ntdefer`.

## 0018 — Capturing a macro's result via a surface `exec` operator, not a core change

- **Status:** accepted · 2026-07-22 · sprint `patterns-inline`
- **Context:** there was no way to store a macro's result value. `x = _exec inc` fails (ParseError:
  `_exec` is a core-op head, not an expression operand → `inc` is a trailing token); `_store x _exec
  inc` fails too (`_store` has arity 2, so segmentation grabs `x`+`_exec` as its two operands and
  `_store x _exec` derefs the undefined key `_exec`). Yet `_exec` *already* reduces to its result (the
  activation result flows to the frame result register — `_exec inc` as a bare unit prints `=> …`). The
  gap is **composition**: core-op operands are flat (`AName`/`ADeref`/`ALit`), so no core op can nest
  another. Considered making `_exec` an operand (`AExec` arg + `lex`/`parse`/`eval` changes, ~4 modules):
  it only fixes the `_store` form, not the surface `=` form (still needs a grammar rule), and pushes
  composition into the core the flat-`arg` design deliberately keeps out.
- **Decision:** add a prelude-only surface operator `exec` — a prefix rule binding a macro-typed slot
  and activating it, reducing to its result, exactly as `a + b` captures `ADD_M`'s result:
  `RUNMACRO = #nop` · `RUN_M = _macro _exec RUNMACRO _end` · `_expr 95 _pattern _t exec _nt RUNMACRO
  _end RUN_M`. Now `x = exec inc` works, and `exec` composes in expressions (`exec inc + 100`) and in
  macro bodies (captured-at-definition). Zero engine change. Token `exec` (plain word) over `#exec`/`$`
  — reads as a keyword, chosen by the user. High prec (95) so it binds as a primary expression.
- **Consequences:** prelude-only (`RUNMACRO`/`RUN_M` + one prec-95 rule), no engine change. New
  `macro-result` corpus case; corpus re-blessed for the +1 body-id shift (`RUN_M`; no `out.trace`
  changed). Documented in konzept.md §9.2. Establishes the principle: **operand composition lives at the
  grammar layer, not the core** — the general "any core op as an operand" nesting stays out of scope.

## 0017 — Increment/Decrement: lvalue key-slot, immediate (non-deferred) write-back

- **Status:** accepted · 2026-07-22 · sprint `patterns-inline`
- **Context:** `++`/`--` need the *lvalue* (the key) to write back in place, so the operand slot must be
  `_nt VAR` (key-typed → binds raw, §4.4), not a value slot. Two failure modes surfaced in the
  experimental prelude: (a) a **value** lead-slot (`_nt ACC`) with an unbound `VAR` in the body
  incremented a stray global instead of the operand; (b) **low** parse-prec (20) made postfix bind
  loosely — `a + b++` parsed as `(a+b)++`, which also fails the key-guard on the composite lead. A
  separate question was whether post-inc's "return old value" needs the planned `_ntdefer`
  (short-circuit) mechanism, i.e. whether the write must be *deferred* to a C-style sequence point.
- **Decision:** postfix binds at **prec 91** (same as prefix) with a **key lead-slot**; the macro saves
  the old value (`_store TEMP _get VAR`), increments in place, and returns `TEMP` (post) or the new
  value (pre). High prec is *required*, not cosmetic: the key-guard (§4.2) only accepts a bare atom as
  lead, so `++` must bind directly to the identifier. Prefix (nud) and postfix (led) share token `++`
  via the `pattern[0]` role split — no conflict. The write-back is **immediate** (post-order,
  left→right), **not** deferred to a sequence point: `a++ * a` with `a=5` yields `5*6=30`, not `25`.
  Chosen deliberately — well-defined beats C's UB — and it is **orthogonal to `_ntdefer`**, which
  defers operand *reads* for short-circuit, not a pending *write*. Post-inc therefore needs no v4 work.
- **Consequences:** prelude-only change (`PRE_INC_M`/`PRE_DEC_M`/`POST_INC_M`/`POST_DEC_M` + four
  prec-91 rules), zero engine change. New `increment` corpus case (all four ops + the `30`/tight-
  binding edge cases); the whole corpus re-blessed for the +4 body-id/cap-version shift (no `out.trace`
  changed → semantics intact). Documented in konzept.md §9.2. Sequence-point/deferred-write semantics
  are explicitly out of scope (would need a pending-write queue flushed at a statement boundary).

## 0016 — Strict separated-list syntax stays in backlog (comma is optional-separator sugar)

- **Status:** accepted · 2026-08-10 (proposed 2026-07-22) · sprint `patterns-inline`, resolved in
  `sequences-types`
- **Context:** the desired list grammar is strict `[ (value (`,` value)*)? ]`. Encoding it needs an
  **optional leading value** — a sub-pattern gated by "a value follows" (FIRST/FOLLOW), not by a
  single lead terminal. Our `_opt` is deliberately terminal-gated for LL(1) (ADR 0014), so it cannot
  express that. A strict encoding would additionally need (a) a new negative/FIRST-gated sub-pattern
  construct (`_end`-closed, per project convention), (b) concatenation of multiple `_ntcollect` slots
  sharing one `dst` (`eval.ml` currently lets the last write win), and (c) absent-`_opt` collect slots
  binding an empty `VList` instead of `Nil`. That is a feature of its own, beyond "make typed-but-dead
  v4 features real".
- **Decision:** ship the **permissive** form instead — the comma is optional separator *sugar* inside
  the existing `_rep`: `[ _rep _ntcollect LIST _opt _t , _end _end _t ]`. `_opt` is now allowed inside
  `_rep` **iff its body is terminal-only** (no slots), which keeps `walk_rep`'s flat one-value-per-
  iteration contract intact. Accepts `[ a b c ]`, `[ a, b, c ]`, `[ a, b, c, ]`, `[ ]` alike — a
  superset of the prior space-only literal, so no existing behaviour changes. Strict validation
  (reject `[ a b ]` / double comma) is **backlogged** as the new-construct work above.
- **Consequences:** one relaxed guard in `build.ml` (`pattern_has_slot` check on `_opt`-in-`_rep`),
  the reworked `LIST` prelude rule, a `comma-list` corpus case, and unit coverage (`rep comma
  separator`, plus the in-rep `_opt` gating boundary). Concatenation (b) and empty-list-on-absent (c)
  remain unbuilt — they are only needed by the strict encoding, which this defers.
- **Resolution (2026-08-10, sprint `sequences-types`):** the permissive form is **confirmed**, not
  replaced. `[ a b ]` stays valid. The sprint plan scoped "ADR 0016 gets an end status", and this
  is that status rather than a deferral of the deferral: the three missing pieces above were
  re-examined against the shipped engine and all three are still missing, all three are still
  new construction, and none of them got cheaper from anything this sprint built. `_quote` and the
  token-span change filled the sprint's meta-layer budget; stacking a fourth pattern construct on
  top is exactly the sprawl ADR 0022 argued against by name. What *is* new is that the cost is now
  itemised rather than estimated — carried forward as **BACKLOG 10** with the three pieces named,
  so the next attempt starts from a shape instead of a wish.

## 0015 — `_exec` on Nil is a no-op

- **Status:** accepted · 2026-07-22 · sprint `patterns-inline`
- **Context:** the single if-rule (Quirk 1, ADR 0009) makes the `else` branch an `_opt` sub-pattern.
  When `else` is absent, `_opt` binds `ELSEMACRO = Nil`; the one macro `IFELSE_M` then `_exec`s
  that slot unconditionally. But `_exec Nil` raised `RunError`, and there is **no** pure-prelude way
  to detect the absence first: `_brz`/comparison need a *number* (`as_num`), so they reject both a
  Nil and a real `Macro` slot alike — the "detect via `_brz`" clause in ADR 0009 does not apply to a
  macro-typed slot. Without a core enabler a single if/else rule is unbuildable.
- **Decision:** `_exec Nil` is a **no-op** (returns Nil, activates nothing) instead of erroring.
  Semantically clean — "executing the empty/absent macro does nothing" — and it makes an absent
  `_opt` sub-macro safe to `_exec` unconditionally, which is exactly what one if/else rule needs.
  Non-macro, non-Nil `_exec` targets still error.
- **Consequences:** one branch in `eval.ml`'s `exec` (both the direct and `_get` paths). Enables the
  unified `IFELSE_M` rule in `prelude/prelude.txt`; unit-tested (`_exec Nil` no-op) and covered by
  the `cond-inline` corpus case (missing-else path). Completes Quirk 1's resolution alongside 0009.

## 0008 — Legacy corpus migration under v3 semantics

- **Status:** accepted · 2026-07-17
- **Context:** the prototype corpus (`../projekt/corpus`, 12 cases) is the §9 migration source
  ("`in.src` unverändert, `out.buffer` gelöscht, `out.dict`/`out.trace` neu, von Hand abgenommen,
  Abweichungen je Fall dokumentieren"). Several inputs use prototype-only machinery that v3
  deliberately dropped (ADR 0001): `RES` (v3 canonicalises comparison/logic results into `ACC`),
  `#mov`/`MOVTO`/`TEMP`, and gensym-sealed labels (`T$0…`, replaced by frame-local label tables,
  §5). None of `RES`/`#mov` appear in `docs/konzept.md` v3.
- **Decision:** migrate the *behaviours*, not the prototype-isms. Each legacy input is carried
  into `corpus/` verbatim **except** for two documented substitutions: `_print RES` → `_print ACC`
  (result canonicalisation) and `#jmp <label>` top-level indirection → `_brz ZERO <label>` (the v3
  unconditional-local-jump idiom, since `#jmp` needs an lbl value and `_lblof` is out of scope,
  §6.4/§11). The `move` case (`#mov`) is dropped — it has no v3 konzept counterpart. Every case
  carries a `notes` file stating its origin and any deviation. The §9 mandatory new cases are
  authored fresh against `prelude/prelude.txt`.
- **Consequences:** `out.dict` includes the whole prelude macro table (~35 lines) per case —
  deterministic (body_id in allocation order, ADR 0004/§8) and constant across cases, so diffs
  stay readable; the case-specific signal is `out.trace` plus a few keys. Expected files are
  `--bless`-generated then hand-approved.

## 0007 — Prelude reordered into self-extension dependency layers

- **Status:** accepted · 2026-07-17
- **Context:** `prelude/prelude.txt` was grouped by category (all bool/arith/comparison/logic
  macros first, then all `_expr` rules). The comparison macros (`EQ_M`…`LE_M`) use surface syntax
  in their bodies (`ACC = ACC - OP`), but a macro freezes the grammar at **definition** time
  (§5.1 capture-at-definition, ADR 0004; mandated by the §9 "grammar-capture" case). Grouped that
  way, `-` is not yet installed when the comparison macros are defined, so their lazy body-parse at
  first activation raised `ParseError: trailing tokens after expression unit`. The prelude never
  actually ran end-to-end before this sprint (no interpreter existed).
- **Decision:** reorder into strict dependency layers — core-op macros → arithmetic/bitwise rules
  → comparison macros (now `-`/`=` are installed) → comparison rules → logic macros → logic rules
  → jump. Only the arithmetic/bitwise `_expr` block moved (up, ahead of the comparison macros); no
  macro body or rule changed. This is a prelude-authoring fix, not a semantics change: the
  interpreter's capture-at-definition rule is correct and unchanged.
- **Consequences:** comparison macros now capture `cap=v12` (grammar after the arithmetic rules)
  instead of `v1`; verified by the full prelude loading clean and the arithmetic/comparison/logic
  surface computing correctly (`3*(28/7)-10+2`=4, `-2*3`=-6, `1.5<2`=1, `not 5`=0, …). The layered
  order also documents the intended bottom-up growth of the language for future readers.

## 0012 — Quirk 3 (multiple expression-units per line) stays in backlog

- **Status:** superseded by 0023 · 2026-07-20
- **Context:** an expression-headed unit runs to end-of-line (`consume_to_eol`, spec §3) because
  segmentation is grammar-free — an expression cannot know its own end without the grammar. So
  `i = i - 1 _print i` on one line becomes one unit; the Pratt parser then rejects the trailing
  `_print i` ("trailing tokens after expression unit"). Core ops self-segment by fixed arity and
  *can* share a line; only expression units cannot. Diagnosed and reproduced this session.
- **Decision:** leave it. Newline separates expression statements — working-as-designed. A real
  fix would add an explicit statement-separator token that `consume_to_eol` treats as a boundary;
  that is a language/spec addition, not a bug fix, and is **not** scoped into `patterns-inline`.
- **Consequences:** multi-line macro bodies stay the idiom; revisit if a separator token earns its
  place. Kept `proposed` as a live backlog item.

## 0011 — Dispatch revision: expression-with-macro-operand is UExpr (revises 0006)

- **Status:** accepted · 2026-07-22 (proposed 2026-07-20) · sprint `patterns-inline` (AD-4)
- **Context:** ADR 0006's `has_meta_block` routes *any* unit containing a `_macro`/`_pattern`
  block to `UMeta`. With inline macros (0010) an expression like `if 1<2 then _macro…_end` must
  reach the Pratt parser, not `eval_build` (today it errors "expected =").
- **Decision:** route to `UMeta` only for (a) a genuine meta head; (b) `_store`/`_delete` whose
  value is a meta block (a `UCore` `arg` cannot hold a macro); (c) a `KEY = <meta-block>` binding
  **while `=` is not yet a grammar rule** (bootstrap, before ASSIGN_M installs). Otherwise `UExpr`,
  and the Pratt parser emits `NBuild` (0010) for inline `_macro`/`_pattern`. The grammar-dependent
  clause (c) keeps early prelude bindings on `eval_build` and later `K = _macro` on the ASSIGN path.
- **Consequences:** the exact dispatch predicate is `spec-design`'s to finalise; `parse.ml`'s
  `has_meta_block`/`parse_unit` change. Supersedes 0006's blanket rule for the expression case;
  0006's `_store`/`=`-bootstrap handling survives as clauses (b)/(c).

## 0010 — Inline macros as a memoised NBuild node (deliberate §4.1 deviation)

- **Status:** accepted · 2026-07-22 (proposed 2026-07-20) · sprint `patterns-inline` (AD-3)
- **Context:** parsing is side-effect-free (spec §4.1), so there is no nud for `_macro` — building
  a macro allocates a `body_id` and freezes `cap`, a build-time act. Inlining a macro into an
  expression (operand or assignment RHS) therefore has no path today.
- **Decision:** add a `node` branch `NBuild of tok list * value option ref`. The Pratt nud for
  `_macro`/`_pattern` captures only the raw body tokens + an empty memo cell (parse stays pure);
  `eval_node` builds the value on first reach and memoises it in the cell (build-once). This is
  **general** — it also covers `a = _macro…` (the ASSIGN RHS is an `NBuild`). **Deliberately
  deviates from §4.1** ("re-evaluated `_macro` = new identity, cold cache"): an inline *literal*
  has exactly one identity across all activations, which is the point of the memo (warm body-parse
  cache in loops). Grammar capture freezes at first eval — accepted, documented limitation.
- **Consequences:** `types.ml` (NBuild), `parse.ml` (nud + dispatch, see 0011), `eval.ml` (build +
  memo). Corpus must include an inline macro re-activated in a loop to pin the build-once identity.

## 0009 — `_opt` absence sets its slots to Nil

- **Status:** accepted · 2026-07-22 (proposed 2026-07-20) · sprint `patterns-inline` (AD-2)
- **Context:** a non-matched `_opt` sub-pattern leaves its slots unwritten. Slot keys are global
  scratch, so an unwritten slot would retain a stale value (the ACC/OP aliasing hazard, konzept
  §4.2 caveat) — the macro could not reliably detect absence.
- **Decision:** a non-matched `_opt` explicitly sets its slots to `Nil`; the macro tests absence
  via `_brz`/comparison. No new value or presence-flag type. This is how `if…then…else` and
  `if…then` coexist in one rule (resolving Quirk 1).
- **Consequences:** `parse.ml` walk + `eval.ml` bind must zero the opt's slots on the skip path.
- **Graduation note (2026-07-22):** the "`_brz`/comparison detects absence" claim holds only for a
  **value**-typed opt slot. A **macro**-typed slot (the `else` branch) is Nil-or-Macro, and both
  reject `as_num` — so absence there is handled by making `_exec Nil` a no-op instead (ADR 0015).

## 0014 — Pattern engine: `_opt`/`_rep`/`_ntcollect` go live

- **Status:** accepted · 2026-07-22 (proposed 2026-07-20) · sprint `patterns-inline`
- **Note:** renumbered from a duplicate `0008` (collided with the accepted "Legacy corpus
  migration" 0008); the sprint's `patterns-inline` entries are 0009–0011 + 0013/0014 + 0015.
- **Context:** `pelem = … | POpt | PRep` and `slot.collect` are typed but dead (parse/build raise
  "out of scope v4"). Spec §11 / konzept §11 defer them; this sprint promotes them.
- **Decision:** implement `_opt` (optional sub-pattern), `_rep` (zero-or-more repetition) and
  `_ntcollect` (a slot that accumulates each `_rep` iteration into a `listofvalue`, see 0013).
  Grammar-free segmentation and the side-effect-free match invariant (§4.1) are preserved — the
  match still binds no dict and evaluates nothing in skipped/repeated branches.
- **Consequences:** `parse.ml` (walk handles POpt/PRep), `build.ml` (`build_pattern` stops raising
  on `_opt`/`_rep`, honours `collect`). Element-type-vs-list-tag interaction finalised in spec-design.

## 0013 — `listofvalue` value type (`VList`/`TList`), build + collection only

- **Status:** accepted · 2026-07-22 (proposed 2026-07-20) · sprint `patterns-inline` (AD-1)
- **Note:** renumbered from a duplicate `0007` (collided with the accepted "Prelude reordered"
  0007) to resolve the ID clash; referenced as 0013 by ADR 0014.
- **Context:** `_rep`/`_ntcollect` need a real list value. konzept lists `list` as v4 (needs base
  instructions). This sprint adds the *type* and its *construction*, deferring consumption ops.
- **Decision:** add `value` branch `VList of value list` and `ttag TList`; thread through `type_of`,
  `coerce` (§6.2: `TList` ← key-deref+tag-check, raw `VList` kept, else error), `tag_ok`,
  `oracle.value_str`, `eval_node`. Exhaustive matching (AGENTS.md) forces every central match site
  to handle it. **Scope: build + collection only** — the list is bindable, comparable and printable
  as a whole; consumption ops (`_len`/`_nth`/`_head`/`_tail`/iteration) are a **second plan within
  this same sprint**, once part 1 is tested (not v4).
- **Consequences:** `types.ml`, `eval.ml`, `build.ml`, `oracle.ml` touched. List `==` (structural
  equality over `value list`, float/NaN handling) is an open detail for spec-design.

## 0006 — Meta-unit boundary and global-state placement

- **Status:** accepted · 2026-07-17
- **Context:** the spec underspecifies the UCore/UMeta split. §4.1 says UMeta is for a "Kopf ∈
  Meta" head, yet the prelude binds macros with `_store KEY _macro…` and `KEY = _macro…`, whose
  heads are `_store`/a user name. §6.1 acknowledges this ("UMeta … nur in `_store`/`=`-Form
  sinnvoll"). Also, §12 gives the global dict `mem` and the body-id counter no module home.
- **Decision:**
  1. **Dispatch (`parse.ml`): a unit that contains a `_macro`/`_pattern` block is UMeta**, even
     when its head is `_store` or a bare name. Its value is built by `eval_build` at runtime, so
     it must not go through `UCore` (whose `arg` cannot hold a macro) or the Pratt parser (which
     has no nud for `_macro`). Order: label → meta-head → contains-meta-block → core → expr.
  2. **`eval_build` is the bootstrap meta-language evaluator** and itself handles the two binding
     forms `_store KEY V` and `KEY = V` (the `=` here is interpreted directly, not via the
     grammar's ASSIGN rule, since these units never reach the Pratt parser). It returns Nil for
     bindings/installs and the built value for a bare value form (§6.1).
  3. **Global program state lives in `build.ml`:** the dict `mem` and the `body_id` counter.
     `mem` must sit at or below `build` (build both reads it, for `_nt` type snapshots and macro
     args, and writes it, for bindings) while `eval` depends on `build` — so it cannot live in
     `eval` without a cycle, and a separate state module would be one more than §12 allows.
     `current` stays in `grammar.ml` (ADR-implicit, natural owner of grammar state).
- **Consequences:** `_store`/`=` exist in two evaluators — `eval.ml`'s runtime `UCore Store` (for
  macro bodies and simple top-level stores) and `build.ml`'s meta-layer binding — but they share
  the one `mem`, so there is no state duplication, only a small amount of parsing logic.

## 0005 — `tok` gains a `TNL` newline pseudo-token

- **Status:** accepted · 2026-07-17
- **Context:** spec §3 introduces "Newline als Pseudo-Token für die Segmentierung", but §1 types
  `tok = TNum | TWord` with no newline. Segmentation must stay grammar-free (konzept §1.3), so
  expression units are bounded by end-of-line, not by parsing. Macro bodies are segmented
  *lazily* at first activation (§5), so a raw `macro.toks` must still carry its line boundaries.
- **Decision:** add `TNL` to `tok`. `Lex.tokenize` emits it per source newline; `Lex.segment`
  drops it from single-line units but keeps it *inside* `_macro`/`_pattern` blocks, so the raw
  body slice stored in `macro.toks` retains the newlines its later segmentation needs.
- **Consequences:** `parse.ml` only ever sees TNL-free unit token arrays (segmentation already
  stripped them, except inside meta blocks that are handled as raw `UMeta`), so no downstream
  module special-cases TNL beyond segmentation and body extraction.

## 0004 — Spec §1 ADT sketch reconciled with the §2/§4/§6 prose

- **Status:** accepted · 2026-07-17
- **Context:** the `artefacts/spec-interpreter1.md` §1 value-model sketch is an early draft that
  the later prose refines in three places; transcribing §1 verbatim would contradict §2/§6.
- **Decision:**
  1. **`macro.cap` is a `grammar`, not a `gv`.** §1 writes `cap: gv`, but §2 ("Makro-Werte
     halten ihre Capture-`grammar`, nicht nur die Nummer") and §7 (`cap = !current`, where
     `current : grammar ref`) require the whole captured grammar to re-parse the body with the
     frozen closure grammar (§5.1). The gv number for cache-keys/dumps is recovered as `cap.v`.
  2. **`_label X` dispatches to `ULabel`, not `UCore`.** §4.1, §5 and §3 all build the label
     table from `ULabel` units; the §6.1 table loosely lists `_label` in the `UCore` "→ Nil" row,
     but that is a grouping-by-result artifact, not a dispatch claim. `opcode` therefore has no
     `_label`.
  3. **Arithmetic opcodes: non-`f` promote, `f` force float.** konzept §1.4 lists both `_add`
     and `_addf`. The §9 test `1.5 < 2` flows through `_sub` (`SUB_M`), so `_sub` et al. must
     accept float operands — the non-`f` ops promote (Int op Int = Int; any Flt ⇒ Flt), the `f`
     variants force float. `_mod/_and/_or/_xor` stay integer-only. The `f` variants are unused by
     the prelude but kept in `opcode` for an exhaustive, honest core.
- **Consequences:** `types.ml` deviates from the §1 sketch as above; the §1 text stays as the
  historical sketch. No behavioural surprise downstream — the prose was already the contract.

## 0003 — Test framework: Alcotest

- **Status:** accepted · 2026-07-17
- **Context:** need a test runner for the OCaml interpreter — unit tests over the ADT-heavy
  eval/parse layer plus the `docs/konzept.md` §9 corpus oracle (dict/trace diffing).
- **Decision:** Alcotest, over OUnit2 or a bare `dune test` + hand-rolled runner.
- **Consequences:** adds `alcotest` (+ transitive `cmdliner`/`fmt`/`re`) as a dev dependency;
  the corpus/oracle runner itself (§8/§9 of the spec) still lives in `main.ml`, Alcotest only
  wraps the unit-test layer around it.

## 0002 — Interpreter #1 is a from-scratch rewrite, not a port

- **Status:** accepted · 2026-07-17
- **Context:** an earlier prototype exists, but v3's value model (Frames, Result-Register,
  lazy-cached macro-body parse, `key`/`lbl` types) is structurally incompatible with it
  (`konzept.md` §7.2/§10).
- **Decision:** build Interpreter #1 from scratch in OCaml per `artefacts/spec-interpreter1.md`;
  do not attempt to migrate the prototype's code.
- **Consequences:** more upfront work, but avoids papering over a structural mismatch;
  correctness before speed is the explicit goal for #1 (a JIT is #3, out of scope for now).

## 0001 — v3 replaces the two-phase buffer model with a single-pass interpreter

- **Status:** accepted · 2026-07-17
- **Context:** v2's compile → expand → flat buffer → run pipeline required label-sealing via
  gensym and a `B`/`D` namespace split; both added complexity that fought the goal of a
  minimal, self-extending core.
- **Decision:** v3 tokenizes the whole source once, then does incremental parse-then-eval per
  unit with first-class macros (the fexpr/operative model) and an explicit Frame stack for
  control state. See `docs/konzept.md` for the full rationale and consequences.
- **Consequences:** simpler mental model (Definition vs. Activation replaces the two-tier
  immediate/deferred split), but per Wand 1998 no general static program transformations are
  valid once unevaluated code is first-class observable (`konzept.md` §7.2) — accepted
  explicitly as the price of the design.
