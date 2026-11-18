# Decisions — sprint kernel-prep

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0164 — The `_bind*` family: raw is a sort, `_collect` an op, a macro's site follows its value

- **Ticket:** `T-074`; amends 0065, 0141

The review of the eight `_bind*` words (konzept §3.3) found one purpose per word but three
inconsistencies in how they split and compose. `_bindraw` differs from `_bind` only in coercion
yet was an extent mode, so the parser told `_bind X` from `_bindraw X` while treating
`_bind X`/`_bindplace X` as equal. `_collect` on a body slot did not add a sequence level but
switched the elements to raw values under a sort that still said macro, and a second `_collect`
there was silently ignored. And whether a macro without a site runs at its caller depended on the
sort word: yes through `_bindmacro`, no through `_bind`.

Decided: a slot's sort is `Sort of ttag | Raw`, its mode is extent only (Plain · Defer · Body).
`_collect` is a core op on a slot value — not yet collect → collect, collect → one more sequence
level, a body slot → collect with sort raw, a collected body slot → RunError — so the parser loses
its two lookaheads and one path builds a slot. Every non-raw slot stamps an unsited macro with the
caller's env, so `_bindmacro` is a tag check and nothing else; the unit tests and the corpus pinned
no difference.

Rejected here: `_bindtype T X` as one sort word, which pays only together with dispatch by slot
sort among parser-equal rules (`T-080`, kernel build); merging `_bindbody` into `_bindin`, which
needs a value for the live grammar (`T-081`); dropping `_bindmacro`, which would lose the early
type error the kernel's sorted primitive slots need.
