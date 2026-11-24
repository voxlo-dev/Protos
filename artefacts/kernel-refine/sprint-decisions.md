# Decisions — sprint kernel-refine

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0173 — `__bootstrap__` replaces the reader forms, adopted in full

- **Ticket:** `T-079`, settled in the sprint planning; built as `T-089`; revisits 0170

After ADR 0170 the parser still holds 18 reader words as cases of its own (`_macro`, `_end`, the
four pattern blocks, `_word`, seven `_bind*`, `_bindin`, `_collect`, `__rule__`, `__ruleright__`,
`__activate__`). They read in two ways: the value readers take one tightest atom per operand,
which is exactly the shape of every prelude line; the token readers take raw tokens or balance a
body up to `_end`, which is what 0170 rejected as rules for no behaviour gain.

Adopted in full, not only for the value readers: `__bootstrap__ K N` reads `K` as a raw token and
`N` as a key, and activates `K` + `N`'s own pattern at the tightest precedence with `N` as body,
reduced without a frame. Every reader form becomes a native macro that carries a pre-built
pattern, and the interpreter's grammar is that one rule. The reader vocabulary then sits in the
prelude beside the ops, as Protos code a program can see and extend, which is the claim of
ADR 0153 taken to the reader. The narrow variant (value readers only) was rejected: it keeps
two kinds of syntax in the interpreter, so the grammar is still not one rule.

Consequences: what 0170 named becomes `T-089`'s work — a body element balancing every opener that
closes on `_end`, natives for a pattern from its elements and for slot building, slot names read
as raw tokens through a rule. Reader forms become rules a program can shadow. The ops stay
`_activate _rule _OP_PREC …` lines, so their signatures remain Protos code. `T-089` runs after
`T-088` (its constant operands let one native serve several surface words) and `T-080` (so the
slot words are converted once, in their final shape).

## 0174 — `_bindbody` and `_bindin` stay two words over one native

- **Ticket:** `T-081`, settled in the sprint planning; built in `T-089`

`_bindbody` and `_bindin` are one slot mode inside. Merging the words needs a grammar value for
"live at the use site", which the kernel does not have. A value `LIVE` resolved where it is used
was weighed: it would remove `_bindbody` and let `_parse LIVE T` parse under the current grammar.
Rejected: it denotes the grammar of whichever cursor reads it (a macro's snapshot, or
`Grammar.current` at the top level), so a stored `LIVE` means something else elsewhere, and `==`,
`_print`, `_typeof` have no honest answer. Every grammar operand would need a case for it, the
special value ADR 0153 rules out, and `_bindin` would still branch on it for the rechunk.

Decided: the surface keeps both words; underneath, one native `__BINDIN__`, with `_bindbody X`
spelled as `__BINDIN__ NIL X` through `T-088`'s constant operands. The marker lives in one
bootstrap line, never in a value programs see. A cursor-grammar snapshot (`_grammar`, honest value
semantics) would give `_parse` the live grammar's rules; it is a candidate for coreutils (`T-053`).

## 0175 — Constant operands are `_fix`, a value op; `_parse` splits into `_match`/`_parse`

- **Ticket:** `T-088`, settled in its spec (`spec_constant-operands.md`)

A native-bodied rule maps slots 1:1 onto operands, so each surface variant needed a native. Three
forms for fixing operands were weighed: a pattern element binding a dst to a constant (no new
native, but a non-matching element in a pattern, and of no use to a `__bootstrap__` line, which
has no pattern of its own), operand syntax inside `__rule__` (a parser change `T-089` removes
again), and constants built into `__bootstrap__` (only from `T-089` on, and ops stay
`__rule__ _OP_PREC …` lines under ADR 0173, so they would need a second way anyway).

Decided: `_fix N I V`, partial application on values — a native `__FIX__` deriving a native with
operand I fixed to V, which bypasses coercion. Rule bodies and future bootstrap lines both take a
native value, so one mechanism serves both, and the fast path stays. One native per family:
`__SCOPE__ K M` (Nil K scoped, place K catching), `__RULE__ ASSOC …`, `__LEXRULE__ KIND …`; modes
are ints behind `_`-keys stored by the prelude (`_ASSOC_RIGHT`, `_LEX_SKIP`, …), readable at the
call and plain values underneath. With the mode a constant, `_parse` splits by purpose (ADR 0153)
into `_match L S` (lexical rule) and `_parse G S` (grammar) over one `__PARSE__ MODE R S`, which
ADR 0158 F3 held back only to avoid a kernel word. Natives 47 → 44.

## 0176 — One slot word `_bindtype`, dispatch groups by slot sort

- **Ticket:** `T-080`, settled in its spec (`spec_typed-slots-dispatch.md`)

The slot sort was one axis inside but four words outside, int and float had no tag, and a sort only
checked, so ProScript's `+` and `==` branched on `_typeof` inside one macro (88 activations for a
numeric `a + b`). Parsing cannot choose an overload, since values exist only at eval; binding can,
because every operand is evaluated before any slot binds and parser-equal rules already parse as
one lockstep group.

Decided: `_bindtype T X` over the `_typeof` id space, `_bind` staying as id 0, the three other
words gone; the ids are `_T_*` keys stored by the prelude, so ProScript's `T_*` block goes. int and
float get tags; id 16 accepts any sequence, so `seq` is one sort. Rules of one shape and equal
prec/assoc whose slot sorts differ stay active together and are tried youngest first at bind; a
younger rule covering an older one slot by slot shadows it as before; none accepting is a RunError
naming the sorts. Most-specific-first was rejected: it needs a partial order on sorts and a rule
for ambiguous pairs (`(int, nil)` against `(nil, int)`), while youngest first is today's shadowing
order and lets a program write the fallback first and the overloads after. Promotion (an int
accepted by a float slot) was rejected with it: hidden conversions would make the order matter
beyond what a reader sees.

## 0177 — Natives carry a pattern, `_fix` drops its slot; slot names stay raw tokens

- **Ticket:** `T-089`, settled in its spec (`spec_bootstrap-readers.md`); refines 0065, 0173, 0174

ADR 0173 left open how a native carries its pattern and how one native serves several reader
words. Decided: every native has a pattern with one slot per operand in operand order — the 1:1
mapping native-bodied rules already use — by default a `_bindraw` atom each, and `_fix N I V` drops
slot I as it drops operand I. `__bootstrap__ K N` takes N as one tightest atom, so a `_fix`
expression is a valid N. The reader natives are `__MACRO__`, `__PATTERN__ KIND ELEMS` (the four
blocks), `__WORD__`, `__SLOT__ MODE A NAME KEY` (all six slot words) and `__COLLECT__`; natives
44 → 49. `__SLOT__` is ADR 0174's `__BINDIN__` widened to the whole slot family, the way
`__PARSE__` serves `_match` and `_parse`; the two-native variant (`__BINDTYPE__` beside
`__BINDIN__`, plus one for raw/defer) was rejected as a family split across three natives.

Slot names are read as one raw token (`_cap NAME _notword …`, with a `_get KEY` branch), never
parsed. Reading the name as an atom through the grammar was weighed: simpler (one operand, `_get`
for free) and more general (any key expression names a slot), but it lifts ADR 0065 — an installed
nud rule or lexical action could shadow a name — and degrades diagnostics: `_bind` at a line end
would take the next line's first token, `_bind 5` would fail only at eval. `T-089` is
behaviour-neutral with diagnostics kept, so the raw token wins.

A body slot that stops on `_end` balances every `_end` opener (`Lex.is_end_opener`), for every
rule, not only the `_macro` reader: a nested `_pattern … _end` cut such a body before (ADR 0169's
spike). A separate slot mode for `_macro` alone was rejected as more code for a narrower fix.

Settled while building: the reader-diagnostic prefix applies to every native-bodied rule, ops
included, since it changes no corpus case and names the op; a number-token slot name is a RunError
at eval (`Lex.num_of_chunk`), not a ParseError, since the name pattern takes any token and
`__WORD__` must keep numbers; `_macro`/`_word` lose the parser's static guard (now rule
applications, judged at coerce). Bubblesort n=200 unchanged (0.72–0.73 s), ProScript load
+0.01 s.

## 0178 — `__ARITH__` and `__ELEM__`; `__X__` names stay inside the prelude

- **Ticket:** `T-091`; applies 0175

ADR 0175's one-native-per-family rule reaches the last two families split by surface word only:
`__ARITH__ OP A B` switches over the ten binary ops and names the surface op in every error
(`_add: int and list`), `__ELEM__ KIND A` over `_chars`/`_notchars`/`_notword`/`_till`; natives
49 → 37. `_sign` stays its own native: unary, with a different result, and a `nil` B would be a
marker every binary op has to reject. The mode keys are `_ARITH_*`/`_ELEM_*`, family-prefixed like
`_LEX_*` and `_PARSE_*`; the ticket's `_OP_ADD` would read as a sibling of `_OP_PREC`.

Every mode is spelled by its key: the prelude stores all mode keys right after `_store` is
bootstrapped, so the reader lines read `_fix __PATTERN__ 0 _PAT_OPT`, `_fix __SLOT__ 0 _SLOT_RAW`,
`_fix __RULE__ 0 _ASSOC_RIGHT` (the `_fix` index stays a number: it counts operands). The derived
natives are inlined into their rule lines (`… _end _fix __ARITH__ 0 _ARITH_ADD`), as `__SCOPE__` and
`__LEXRULE__` are: a `__X__` name does not leave the prelude. Prelude aliases (`_store __ADD__ _fix
…`) were built first and dropped for that reason. ProScript's `+` thus loses T-090's native int
and float members: they would only repeat the fallback's `{ _add A B }`, so the dispatch group is
reduced to the fallback and the sequence members, and `seq + val` runs `{ _append A B }`. The native
members return with `T-071`. Every `+` pays one activation: bubblesort n=200 0.707 s → 0.765–0.78 s
in one session, accepted. The dump gains the 14 mode keys; macro ids shift.
