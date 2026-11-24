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
