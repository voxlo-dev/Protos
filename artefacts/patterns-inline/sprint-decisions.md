# Decisions — sprint patterns-inline

The pattern engine (`_opt`/`_rep`/collect), inline macros, and the statement separator.

These sections predate the current ADR shape: each carries a `**Status:**` line — status,
date, sprint and any supersede relation — where a section written today would carry
`**Ticket:**`. Content is unchanged from `docs/decisions.md`; only the order was flipped to
ascending so new sections append at the bottom. The one-line index over all decisions is
[`docs/decisions.md`](../../docs/decisions.md).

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
