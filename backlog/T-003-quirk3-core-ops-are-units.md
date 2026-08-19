# T-003 — The rest of Quirk 3: core ops are units, expressions are expressions

- **Summary:** `i = i - 1 : _print i` is still a ParseError because a core-op head is self-segmented by `Lex.core_arity` and never reaches the Pratt parser
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** none technically — but see the knot note on `T-001`

## Why

ADR 0023 (`proposed`) restated the residue after the statement separator shipped: `x = 1 : print 5`
works, but `i = i - 1 : _print i` does not, because `_print i` is dispatched by `Lex.core_arity`
self-segmentation and never reaches the Pratt parser.

Nothing blocks this technically. It is held back only to avoid deciding the T-001 knot piecemeal.

## What

Two routes:

- **(a)** via `T-001` — a `{ … }` block that may span lines can hold *units*, covering half the
  gap without touching the category split.
- **(b)** tear the category boundary down: `nud` falls back to `parse_core` on a core-op head and
  `node` gains an `NCore` form. This one was **never blocked by the jumps** and is independently
  doable.

## Links

Old `docs/backlog.md` item 3 ("BACKLOG 3"). ADR 0023 (`proposed`, supersedes 0012), ADR 0020.
Knot: `T-001`, `T-002`, `T-008`.
