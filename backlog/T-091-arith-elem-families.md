# T-091 — `__ARITH__` and `__ELEM__`: two more native families

Template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

- **Summary:** Fold the ten binary arithmetic natives into `__ARITH__ OP A B` and the four unary pattern-element constructors into `__ELEM__ KIND A`, their surface words spelled by `_fix` in the prelude (ADR 0175), natives 49 → ~37
- **Category:** refactor
- **Importance:** low
- **Effort:** M
- **Depends on:** `T-088`, `T-080`, `T-090`

## Why

ADR 0175 made "one native per family" the rule and applied it to scope, rule, lexical rule and
parse. Two families remain split by surface word only: `_add` … `_rshift` are one factory in
`native.ml` (`arith word f`) differing only in `f`, and `_chars`/`_notchars`/`_notword`/`_till`
are unary constructors of one pattern element each (`_chars`/`_notchars` already share
`chars ~neg`). The δ-set counts what the interpreter must know; the variants are prelude spelling.

## What

- `__ARITH__ OP A B` for `_add` `_sub` `_mul` `_div` `_mod` `_and` `_or` `_xor` `_lshift`
  `_rshift`; `__ELEM__ KIND A` for `_chars` `_notchars` `_notword` `_till`. Modes as ints behind
  `_`-keys stored by the prelude (`_OP_ADD`, `_ELEM_CHARS`, …), like `_LEX_SKIP`.
- `_sign` stays its own native: unary, a different result, and a `nil` B would be a marker every
  binary op must reject.
- Errors still name the surface op (`_add: int and string`).
- `T-080`'s dispatch groups and `T-090`'s `run __ADD__` overloads in `proscript.prs` reach the
  derived natives; the native fast path stays.
- Behaviour-neutral: unit tests and corpus green; bubblesort n=200 measured before and after in
  one session — every `+` now runs through a `_fix`-derived native and an op switch.

## Links

ADR 0175, 0176, 0177.
