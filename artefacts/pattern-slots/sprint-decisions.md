# Decisions — sprint pattern-slots

<!-- CONTRACT (binding):
  - The reasoning behind every decision this sprint SETTLED — the detail behind the
    one-liners in `docs/decisions.md`. One `##` section each, ~15 lines, newest at the bottom.
  - Exists only where the project has `docs/decisions.md`; NNNN comes from that index.
  - WRITTEN LIVE: whoever settles a decision appends its section here and its index line there
    in the same move, so the rest of the sprint stops re-litigating it. Writers: `open-sprint`
    · `maintain-docs` · `close-sprint` (only what's still missing).
  - A `decision` ticket dissolves once its section stands here. Decisions settled *without* a
    ticket (in a plan, a spec, a run) get a section too — this file is their home as well.
  - Frozen with the sprint. To overturn one, decide again in the current sprint and mark the
    old index line `superseded by NNNN`.
-->

## 0065 — Sort and arity are properties of the pattern, not of the key

- **Ticket:** `T-011`

`_type <key> <sort>` (ADR 0040) declares a slot's sort once, globally, per key. It works only
because every ProScript slot key happens to have exactly one role, and the design already
contradicts itself: `defer` and `typ` are both fields of `slot` and both are binding modes, yet
`_binddefer` is spelled at the use site while sort-ness is declared globally. `_binddefer` is the
precedent; `_type` is the outlier. What is actually missing is not an ability but a composition —
a `_collect` over *keys* is not expressible at all, and ADR 0066's separated-list grammar wants
exactly that split.

**Decided:** the sort moves into the pattern, and `_type`, the `types` registry, `declared`,
`declare_type` and the declare-once BuildError all disappear. Four binding keywords, the sort
fixed by the keyword except where it cannot be, plus `_collect` as an orthogonal arity prefix:

- `_bind X` — one deref, the default sort · `_bindkey X` — no deref · `_binddefer X` — do not
  evaluate, re-wrap · `_ntmacro X` — an already-built macro value
- `_collect <elem-sort> _bind X` replaces `_bindcollect X`; with `_bindkey`/`_binddefer`/`_ntmacro`
  the element sort is fixed by the keyword and is not spelled

Three findings constrain it, and all three survived into the decision. **`_bind`'s default is
today's `TNil`, not `TValue`** — `coerce TValue` rejects sequences, which is why `ITSEQ`/`PVAR`/
`SVAL`/`PRINT`/`VAL`/`STMT` are all `nil` and why `print " hi "` failed until `PRINT` was widened;
so `TValue` and `TNil` **merge**, and "must be a scalar" stays where the core ops already check
it. **Only three of the four keywords are modes** — `_ntmacro` is `coerce`'s deref plus a tag
check, a check in mode's clothing; it is kept as convenience sugar rather than promoted, because
without it `while c do 5` degrades from a ParseError to a RunError and that would be the second
diagnosis regression after ADR 0064. **The element sort is spelled, never inferred** —
`corpus/string-as-chars` collects codepoints into a *string*, and its deciding case is the empty
one, where there is no element to infer from and an empty string must still differ from an empty
list (same reason ADR 0037 puts the tag on the value).

This **supersedes ADR 0040 rather than reverting it**: 0040's real win was killing the pre-seeding
wart (`OPD = nop`, `LIST = 0`), and the wart stays dead — the sort now comes from the pattern
instead of from the key's current dict value. New capability that falls out: `_collect _bindkey X`
and `_collect _binddefer X`, the latter being what `examples/brainfck.prs` was written against and
what `build.ml`'s "`_binddefer` inside `_rep` is out of scope" rejects today.

**Amendment (2026-08-19, while speccing it — `spec_slot-sorts.md`).** Two names sharpened, one
sublanguage dropped. `_ntmacro` becomes **`_bindmacro`**: it belongs to the `_bind*` family and
spelling it otherwise was the same kind of outlier the ADR removes. And the `<elem-sort>` word
after `_collect` disappears in favour of a fifth keyword **`_bindchar`** — the word covered
`nil`/`key`/`macro` redundantly with the keywords that already say them, leaving it to carry
exactly one real case (`corpus/string-as-chars`), which is far too little to keep `read_type`'s
word grammar alive while `_type` is being deleted for the same reason. So: five keywords,
`_collect <bindkw> X`, and `read_type` falls without replacement.

**`_collect` nests** — `_collect _collect _bind X` is a `listof listof nil`, only the outermost one
marking the slot as a rep-collect slot. That was not in the amendment as first written: it claimed
rank-2 element sorts were unbuildable anyway and cost nothing. They were not. `_type OUT listof
listof value` with `_bindcollect OUT` worked and `t_nested_sequence` covered it — `T-009`'s open
question is the *different* one of a sequence literal nested directly in another (`[ 1 [ 2 3 ] ]`),
which fails at the element slot; composing two rules was always fine. So the `listof` recursion is
kept, moved out of a word grammar and into the keyword that already means "one sequence level".

## 0066 — `_opt` is gated on its own FOLLOW, not on a leading terminal

- **Ticket:** `T-010` (and `T-016`, which shares the construct)

`_opt` must begin with a terminal (`build.ml`: "`_opt` sub-pattern must be terminal-led"), for
LL(1) (ADR 0014). Two tickets die on that same restriction, which neither of them noticed:
`T-016`'s trailing `:` needs `_opt _bind STMTREST _end` — an `_opt` beginning with a *slot* — and
`T-010`'s strict list needs an optional *leading value*. `T-010` therefore specified a fourth
pattern element next to `_opt`/`_rep`/`_quote`, gated on FIRST.

**Decided:** no fourth element. The terminal-led restriction is dropped and `_opt` is gated on its
own **FOLLOW**, computed locally from the enclosing pattern. The insight that makes this cheap:
for a slot-led `_opt` the gate can only ever be *negative*, because a value's FIRST set is
effectively every token — so the useful test is "the next token is not what follows this `_opt`".
That FOLLOW is one terminal read straight off the pattern, not a global grammar analysis, so §7.1
holds (parse success still does not depend on the runtime dict) and there is no backtracking.
A terminal-led `_opt` keeps its current behaviour as the special case where FIRST is also decisive.

A structural build check keeps it decidable, in the style of the existing `check_rep_stops`: an
`_opt` must be followed by a terminal, by a `_rep` (whose stop terminal is the FOLLOW), or by
nothing (end-of-unit is the FOLLOW). Anything else is a BuildError. Verified against both target
cases: `a : b :` → trailing `_opt`, unit exhausted, absent; `[ ]` → next token is the `_rep`'s
stop `]`, absent; `[ a, b ]` → next is `a`, present. Chosen over the fourth element because
ADR 0022 warns about pattern-element sprawl by name, and one construct serving both tickets is
the outcome that warning asks for.

Also settled here, since it is the same absence semantics: for a **collect** slot an absent `_opt`
binds an **empty sequence**, not `Nil` — matching `walk_rep`, which already binds the empty list
for zero iterations. Scalar slots keep binding `Nil`.

**Amendment, 2026-08-20 (P1b, `spec_follow-gate.md`):** "computed locally from the enclosing
pattern" was incomplete. `follow_of`'s own `[] -> outer` case already threads an inherited FOLLOW
through a pattern's *own* nested `_opt`/`_rep` — but every rule application starts a fresh parse
of its pattern with `~outer:None` (`apply_nud`/`apply_led`), so a rule with a trailing slot-led
`_opt` and nothing after it in its own pattern always computed `None`, even when that rule was
itself being parsed inside another rule's slot with a real terminal still to come. `BLOCKLIT_M`'s
`{ … }` and `IDENT_M`'s `( … )` both wrap `;`-chained `SEQ_M` applications this way: `SEQ_M`'s
pattern ends at its own `_opt`, so it cannot see the enclosing `}`/`)` — its FOLLOW is genuinely a
property of *where this parse of the pattern is happening*, not of the pattern alone.

Fixed by carrying it on the parser state instead of only within one pattern's walk: `pstate`
gains `pending : string list`, a stack of inherited terminals. `walk`'s `PSlot` branch computes
that slot's own FOLLOW (`Grammar.follow_of ~outer rest`, skipping the call entirely — not raising
— when `rest` is itself undecidable, i.e. begins with another slot or `_opt`) and pushes it before
recursing into the slot's own parse, popping after (including on the exception path — a raised
`ParseError` aborts the unit regardless, so there is nothing to clean up beyond restoring
`pending` for the caller). `walk_opt`'s slot-led gate, on a static FOLLOW of `None`, now reads the
head of `pending` instead of degenerating straight to "any token is a value": absent iff the next
token is either end-of-unit or that inherited terminal. An empty `pending` — true top level, or a
rule whose own tail already carried a static FOLLOW — reduces to exactly P1's rule, so every
terminal-led `_opt` and every pre-P1 gate is unaffected.

Why this only surfaced now, after P1's corpus and unit tests both went green: every `_opt` gate
before P1 was terminal-led, hence a **positive** FIRST match — "is the next token exactly this
terminal" needs no notion of "what comes after", so nesting was never exercised. P1's own new
slot-led gate is the first **negative** one, and a negative gate is precisely the shape that needs
the true boundary, not just *a* boundary local to the smallest pattern in scope. §7.1 and ADR 0062
both still hold: `pending` is parser state exactly like `pos`, read from nowhere but the pattern
and the call stack, and the gate remains one token of lookahead with no backtracking.

## 0067 — The sort becomes observable at runtime, rather than buying backtracking

- **Ticket:** `T-018` (settled in the sprint planning; `T-014` is the caller that forced it)

ProScript reads a list with `a [ i ]` but writes with `a ( i ) = v`. That asymmetry is forced, not
chosen: `Grammar.install` prepends and `led_loop` takes `r :: _`, so **one led rule per token wins**
(ADR 0062) — a setter on `[` does not extend the getter, it deletes it. The single-rule fix
`a [ i ] _opt = v _end` parses fine but cannot be *implemented*: the macro would have to tell "the
`_opt` was absent" from "the value was `0`", and **a program cannot ask what it is holding**.
`_whilenot0` on Nil raises rather than answering false; `_len` answers 1 for a scalar and for Nil
alike; the `_bindcollect` counting trick is out because an absent `_opt` binds Nil, not an empty
list. The only sort testable today is *macro*, via `_exec` on Nil being a no-op (ADR 0015).

The two routes for `T-014` alone were: give `find_led` real ordered choice with backtracking —
anticipated by a comment in `grammar.ml`, but it costs the LL(1) property documented across
`parse.ml` and reopens ADR 0062 — or add the missing interrogation.

**Decided: interrogation, and general rather than special.** A `_isnil` predicate was the first
proposal and is dropped; the op is **`_typeof <any>`**, arity 1, answering a small int id, and
`_typeof X = 0` is the nil test. The generalisation costs nothing in the core — the same arity-1
op, a match over `value` instead of one comparison — and buys the thing `_isnil` could never
reach: a rule macro that branches on the *sort* of what it was handed, which is what makes
operator overloading possible at all (`T-019`).

**Int ids, not names.** A string answer would require string equality to be bootstrapped first,
i.e. a character loop placed ahead of everything that uses characters. Ints make the comparison a
`_sub`, and `proscript.prs` gives the ids named aliases.

**One id space, sequences composed as `16 + <elem-id>`:** `0` nil · `1` key · `2` macro ·
`3` pattern · `4` slot · `5` int · `6` float · `7` char · `16 + t` a sequence with element tag
`t`. So `string` = 23 and `listof macro` = 18 — the latter being what `examples/brainfck.prs`
produces. Composite rather than flat `string`/`list` ids because the element sort is exactly what
ADR 0065 just made spellable, and a runtime answer that could not see it would contradict the
sprint's own thesis. **Id 7 is never returned for a value**: a character *is* an int at runtime
(`seq_of_string` builds `Val (Int codepoint)`, and `tag_ok TChar (Val (Int _))` holds), because
ADR 0037 puts the tag on the sequence rather than on the element. The table states that instead of
papering over it.

Consequences: PEG ordered choice loses its last consumer in the backlog and is a non-goal.
`VSeq (TSeq _, _)` has no id — nesting is `T-009`'s open rank ≥ 2 question, and `T-018`'s spec
must give it a defined behaviour rather than an accident. And the **result convention is
deliberately left to that spec**: every arity-1 core op writes into its first operand's target, so
`_typeof ACC` destroys `ACC` before a dispatch can use it; `_typeof` is the first core op that is a
predicate rather than a transformation, and the call sites decide better than the planning can.

## 0068 — The list grammar becomes strict; the comma is a mandatory separator

- **Ticket:** `T-010`

ADR 0016 kept the comma as optional separator sugar (`_collect _bind LIST _opt _word , _end`
inside the `_rep` body): `[ a b ]`, `[ a, b ]` and `[ a, b, ]` all collected identically, and
that was the right call *then* — `_opt` had to be terminal-led (pre-ADR-0066), so the only
place a comma could be spelled at all was after each element, and nothing could gate on
whether an element came first without a comma already consumed. A strict grammar was
unwritable, not merely unwanted.

**Decided: respell `LIST_M`'s pattern to the strict form** — an optional leading value, then
zero or more `, value` pairs, both collecting into the same `dst`:

```
_word [ _opt _collect _bind LIST _end
    _rep _word , _collect _bind LIST _end
_word ]
```

What changed since ADR 0016: ADR 0066 gates `_opt` on its own FOLLOW rather than requiring a
terminal lead, so a slot-led `_opt _collect _bind LIST _end` in front of the `_rep` is now
buildable — it is absent iff the next token is the `_rep`'s stop `]` (`follow_of`'s `PRep _ ::
rest` case, verified in P1/P1b). ADR 0065/P2 makes `_collect` legal in that scalar position
(one-element sequence when present, empty when absent) and lets two `LIST`-keyed collect
bindings concatenate in pattern order instead of the last one winning. Neither existed when
0016 was written; both are exactly what makes the fourth pattern element 0066 explicitly
declined to add unnecessary.

**Cost, stated plainly:** `[ a b ]` (space-separated, ADR 0016's whole point) and `[ a, b, ]`
(trailing comma, previously tolerated) are now ParseErrors instead of quietly succeeding. Any
program written against the old grammar needs commas inserted and trailing ones removed —
`examples/proscript.prs` itself (`LIST_SET_M`'s corpus case) and several corpus cases moved for
exactly this reason. Traded for a grammar that actually rejects malformed lists rather than
accepting three spellings of the same list by accident, which is the thing `T-010` asked for
from the start.

**Supersedes ADR 0016.**

## 0069 — A `_rep` element's precedence comes from its separator, not from the rule

**Ticket:** `T-024`. **Accepted** 2026-08-20.

`Grammar.slot_prec` had two answers: a slot followed by a terminal parses at `loosest` (the
terminal re-anchors and stops the fold, ADR 0020), any other slot at the rule's own precedence.
For a slot that *ends a `_rep` body* neither was right, and the two failure modes point in
opposite directions:

- `_rep _word , _collect _bind LIST _end` at `_rule 90` — the element parsed at 90, above `+`'s
  60, so `[ 1 + 2 , 3 ]` was a ParseError. The list literal could hold only atoms.
- `_rep _collect _binddefer INNER _end` at `_rule 2` — the element parsed at 2, below everything,
  so `[ > + + . < - ]` folded the whole line into one arithmetic expression over macro values.
  That is `examples/brainfck.prs`'s `RunError: arithmetic on a non-value`.

The rule's precedence describes how the rule binds *in its context*. It says nothing about how
loose its interior may be, and for a repetition body the answer does not come from the rule at
all — it comes from **what separates two iterations**:

- **terminal-led body** (`, _collect _bind L`): every boundary is a terminal, the stop included.
  Identical to the ADR 0020 case, so the element parses at `loosest` and may be a full
  expression.
- **slot-led body** (`_collect _binddefer INNER`): the next token *is* the next element. Nothing
  anchors a fold, and any fold swallows a sibling. The element can only be one nud atom —
  `Grammar.tightest` (`max_int`), the mirror of `loosest`.

`Parse.rep_pos` (`Outside | Separated | Adjacent`) carries the distinction down from `walk_rep`,
replacing the boolean `~in_rep` that already existed for the collect-binding decision. The same
threading fixes the third case for free: a slot ending an `_opt` body now consults the inherited
FOLLOW (`outer`) instead of assuming none, which is what makes the leading element of the strict
list an expression too.

**Options weighed.** *Make brainfck use a high precedence* — works (90 > 60) and needs no code,
but leaves `[ 1 + 2 , 3 ]` broken and makes a rule's precedence mean two unrelated things, so a
program has to guess a number above every operator it does not control. *Backtrack on a failed
fold* — buys the general case, and costs ADR 0062. Rejected on the spot.

**Cost.** "Element of an unseparated `_rep`" is now a genuinely restricted position: it holds an
atom, and a program that wants an expression there must put a separator in the pattern. That is
not a limitation so much as a statement of what the grammar could already parse — the previous
behaviour did not accept expressions there either, it mis-parsed them.

## 0070 — Rank is not a property of the language; the static guard judges only literals

**Ticket:** `T-009`. **Accepted** 2026-08-20.

`T-009` asked three questions. Two of them the sprint had already answered in code without
anyone writing it down, which is the reason this decision ratifies more than it decides.

**Does this language have rank ≥ 2?** Yes, and it has had it since ADR 0065. The ticket's
motivating case failed because a collect element slot carried a `value` sort from the `_type`
registry, so coercing a sequence into it was an error. The registry is gone; `_collect _bind`
means "a sequence of *unconstrained* elements" (`TSeq TNil`), and a sequence is an element like
any other. One list rule now nests in itself — `[ 1 , [ 2 , 3 ] , 4 ]` has length 3 and gives
`[ 2 3 ]` back at index 1, to any depth (`corpus/sequence-nests-in-itself`).

Rank was never a decision the language took. It fell out of a registry entry, and it fell back
out when the registry went. Deliberately **not** introduced: a rank-aware `_collect`, a way to
declare "elements must be scalars". A slot that wants a specific element sort already says so
(`_collect _bindchar` is a string, `_collect _collect _bind` is rank 2 by declaration, pinned by
`t_nested_sequence`); a slot that says `_bind` said "unconstrained" and gets it.

**Is the parse-time diagnosis worth buying back?** No, and not because §7.1 forbids reading the
runtime dict — because the claim would be false. The narrowest surviving form, *a rule never
yields a key, so an `NRule` may be rejected in a `_bindkey` slot*, is wrong:

```
K = _macro NIL_KEY _end
exec K = 7            /* NIL is 7 */
```

The lvalue is a rule expression whose result is a key. ADR 0064 did not merely trade diagnosis
for `{ … }` in `if`/`while` — it made **computed lvalues** a capability, and that is the corner
`T-014`'s compound lvalue will have to live in. `1 + 1 = 5` stays a RunError, permanently, and
`Parse.guard`'s `NRule -> ()` arm stops being a hotfix.

**What is `guard` for, then?** Exactly what its name says and nothing more: it judges the two
node shapes whose sort is on their face — a literal, and an inline build (whose leading keyword
fixes it, §7c). Everything else is the runtime's. The cleanup this decision carries is
documentation, not behaviour: the reachable slot sorts are precisely what `Build.bind_kw_typ`
produces (`TNil` · `TKey` · `TMacro` · `TChar`) plus `TSeq _` from `_collect`/`_quote`, so
`TPattern` and `TNT` are **value tags only** — no binding keyword yields them. The arms naming
them stay spelled out (a new sort must break the build, AGENTS.md), and the one error message
that promised an impossible "pattern slot" now names the `_bind` slot it actually means.

**Cost.** A malformed lvalue is diagnosed one phase later than in 2026-08-16, and there is no
route back. Weighed against `{ … }` binding directly in `if`/`while`/`for`, against rule
expressions reaching sequence slots, and against computed lvalues existing at all — the trade
was already made and this decision only stops re-opening it.
