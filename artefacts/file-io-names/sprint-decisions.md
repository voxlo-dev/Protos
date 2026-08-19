# Decisions — sprint file-io-names

Whole-file I/O, `_exec`-driven import, the core instruction rename, and source identity in errors.

These sections predate the current ADR shape: each carries a `**Status:**` line — status,
date, sprint and any supersede relation — where a section written today would carry
`**Ticket:**`. Content is unchanged from `docs/decisions.md`; only the order was flipped to
ascending so new sections append at the bottom. The one-line index over all decisions is
[`docs/decisions.md`](../../docs/decisions.md).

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

## 0052 — stdin becomes `_input` and yields a string

- **Status:** accepted · 2026-08-15 · sprint `file-io-names`
- **Context:** the rename is **forced, not cosmetic**. Fixed arity is the invariant that makes
  separator-free segmentation possible (§1.3, §1.4), so `_read <key>` (one operand) and
  `_read <key> <path>` (two, ADR 0051) cannot be the same head. Separately, the stdin op parses its
  line as a number — `int_of_string` with a fallback to `float_of_string`
  ([eval.ml:296](../../lib/eval.ml#L296)), which defines the number format as whatever the OCaml runtime
  happens to accept. That was a workaround from a time when no value could hold a line of text.
- **Decision:** the stdin op is `_input <key>` and yields the line as a **string**. String→number is
  the existing operand form `_int`/`_float` (ADR 0042), which gains a string case. BACKLOG 6 already
  named this residue and classified it as not a meta feature.
- **Consequences:** `_input` can no longer fail with "not a number" — the error moves to the
  coercion, where it belongs, and becomes optional rather than unavoidable. `_read` appears in no
  prelude and no corpus case today, so the rename is cheap; the opcode name is asserted in
  `test/test_protos.ml` and in the oracle's serialisation.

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

## 0055 — The core instruction names are renamed in one pass

- **Status:** accepted · 2026-08-15 · sprint `file-io-names`
- **Context:** the instruction set grew over four sprints and carries names from eras that no longer
  exist. `_whilenz`/`_whilelz` are branch-on-zero vocabulary from the `_brz` mechanism ADR 0027
  deleted; `_expr` installs a grammar *rule*, not an expression; `_nt`/`_t` are BNF terms for
  something that is not a nonterminal — `_nt` names a binding target with a precedence, which is
  what the internal `slot` record ([types.ml:109](../../lib/types.ml#L109)) has always called it. A core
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
  [main.ml](../../bin/main.ml)) instead of a switch. That wiring is **temporary**, recorded as
  BACKLOG 13 so the planned corpus rework picks it up rather than inheriting it silently. The
  marker file is renamed `+prelude` → `+proscript` across all 30 opted-in cases. Nothing else about
  the mechanism changes: ProScript is still driven as its own token stream with its own `src` name
  (`<proscript>`), because concatenating it with the case source would make every reported line an
  offset into the pair (0048).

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

## 0060 — 0056's predicted dispatch adjustment was unnecessary

- **Status:** accepted · 2026-08-15 · sprint `file-io-names` · corrects a consequence of 0056
- **Context:** 0056 predicted that the `_word` nud "forces a dispatch adjustment: a `_word` in
  expression position must be exempt from `has_meta_block`'s `UMeta` routing, exactly as inline
  `_macro`/`_pattern` already are". Building it showed the premise was wrong.
- **Decision:** record that no exemption was needed, rather than leave a documented instruction
  nobody executed. `has_meta_block` ([parse.ml](../../lib/parse.ml)) only ever tested for `_macro`
  and `_pattern` — never for `_t`/`_word`. The routing that *does* mention `_word` is
  `is_meta_head`, and it fires only on a unit's **first** token; `x = _word moin` starts with `x`
  and therefore reached `UExpr` all along. What was actually missing was the nud itself, plus a
  `parse_core` arm (0059).
- **Consequences:** none in the code — this entry exists so the next reader does not go looking
  for an exemption that is not there, and does not add one "for consistency". The lesson is
  narrower than it looks: 0056 reasoned from the *category* (`_word` is a meta head) instead of
  from the *predicate* (`has_meta_block` reads one specific token list).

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
