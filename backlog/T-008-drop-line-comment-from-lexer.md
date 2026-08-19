# T-008 — Drop `//` from the tokenizer; comments become grammar

- **Summary:** `/* … */` already exists as an ordinary ProScript rule, so the lexical `//` is a removable privilege — after which the tokenizer knows only whitespace
- **Category:** refactor
- **Importance:** medium
- **Effort:** S (the deletion)
- **Depends on:** `T-001`, `T-002`

## Why

`/* … */` **exists** — an ordinary ProScript rule whose macro discards its slot, built on
`_quote` (ADR 0044). The lexical comment is no longer the only way to write one. Deleting the
case from `lib/lex.ml` is three lines. ADR 0047 moved `;` → `//` so that `;` is free for the
grammar; that renamed the privilege without removing it, and this ticket is the removal.

Deferred because `//` is consumed at the *chunking* layer, before tokens exist, so it is the one
privilege a grammar-aware segmenter cannot rescue — a `//` inside a quote is gone before
`_quote` can see it. But a grammar comment is a *unit*, and until `T-001`/`T-002` land, a unit
ends at the newline: `/* … */` could not span lines and could not sit mid-expression the way
`//` does today. Deleting it before that trades a working comment for a worse one.

**Payoff:** afterwards the tokenizer knows **only whitespace** — the one character AD-8 shows to
be genuinely irreducible. That is the end state the "no pre-assigned character" principle names.

## What

Delete the `//` case from `lib/lex.ml`, once `T-001` and `T-002` have made a grammar comment as
capable as the lexical one.

## Links

Old `docs/backlog.md` item 8 ("BACKLOG 8"). ADR 0044, ADR 0047, sprint plan AD-8. Knot: `T-001`,
`T-002`, `T-003`. Related: `T-012`.
