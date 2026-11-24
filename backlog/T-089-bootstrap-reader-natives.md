# T-089 — The reader forms as natives under `__bootstrap__`

Template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

- **Summary:** Build ADR 0173: one interpreter word `__bootstrap__ KEYWORD NATIVE`, every reader form (`_macro`, the pattern blocks, `_word`, the slot words, `_collect`, `_rule`, `_activate`) a native carrying its own pattern, installed by the prelude's first lines
- **Category:** refactor
- **Importance:** medium
- **Effort:** L
- **Depends on:** `T-088`, `T-080`

## Why

ADR 0173 adopts `__bootstrap__` in full: the interpreter's grammar becomes one rule and the reader
vocabulary moves into `kernel/prelude.prs`. Today the 18 reader words are match arms in
`parse.ml`'s `nud`, so a program can neither see nor extend how a macro, a pattern or a slot is
read.

## What

- `__bootstrap__ K N`: `K` a raw token, `N` a key; activates `K` + `N`'s pattern at the tightest
  precedence, `N` as body, reduced without a frame. The only word `parse.ml` knows.
- The reader forms become natives with pre-built patterns; `_bindbody`/`_bindin` share one
  native `__BINDIN__` (ADR 0174), the slot words share natives through constant operands
  (`T-088`).
- The work ADR 0170 named: a body element that balances every opener closing on `_end` (the
  spike of ADR 0169), natives for a pattern from its elements and for slot building, slot names
  read as raw tokens through a rule (`_bind _get X` included).
- Diagnostics keep their quality: a stray `_end`, an unterminated block, a slot word without a
  name still name the token.
- Behaviour-neutral: corpus and unit tests green without a changed expectation, except where a
  message changes; bubblesort parse time measured before and after.

## Links

ADR 0157, 0161, 0169, 0170, 0173, 0174. `artefacts/minimal-kernel/kernel-review.md` §2.
