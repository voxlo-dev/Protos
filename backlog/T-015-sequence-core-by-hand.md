# T-015 — The sequence core is unusable by hand

- **Summary:** The core cannot make an empty or computed sequence, `_append` takes only an element, and there is no `_char` cast — the sequence core works as specified and stays hostile to code written directly against it
- **Category:** decision
- **Importance:** medium
- **Effort:** S per piece
- **Depends on:** none technically — it is a decision about how much the core owes a human writing it directly

## Why

Three separate gaps compound. ProScript hides them behind its list literal and its operators, so
only hand-written core code (the REPL, a test, a bootstrap layer) runs into them:

- **There is no way to make a sequence in the core.** `_word` and `_quote` produce one, and both
  are literal forms — an *empty* or *computed* sequence has no core spelling at all. `_append`
  needs a sequence to start from, so a core program cannot build one up.
- **`_append` takes an element, not a sequence.** Correct per ADR 0036/0038 (`coerce et`), but
  concatenation then means a `_whilenot0` loop over `_nth`, and the two failures
  (`_append s <seq>` → `type mismatch on bind`, `_append <non-seq> x` → `expected a sequence`)
  read as if the same thing were wrong twice.
- **No `_char` cast.** A character can only be named by its codepoint, so appending `!` means
  writing `33`.

Each piece is small, and each one is a *language* decision. Deciding them one at a time in a REPL
session is how the core grows warts.

## What

Three pieces, none requiring the others:

- **A sequence initialiser.** The vocabulary exists: the bind keyword *is* the sort (ADR 0065), so
  an initialiser can name its element sort the same way. The cheapest form, `_append Nil x`,
  cannot make an *empty* sequence — and an empty string must stay distinguishable from an empty
  list (ADR 0037).
- **`_append <seq> <seq>` as concatenation** — an overload on the second operand: element if it
  coerces, splice if it is a same-tagged sequence. It has to respect ADR 0078's split
  (`_setnth` *mutates* the named list, `_append` *constructs* a new one), and rank ≥ 2 is real
  since ADR 0065/0070 (`corpus/sequence-nests-in-itself`): a splice overload would make a
  sequence of sequences unbuildable by appending.
- **`_char` as a cast** beside `_int`/`_float` (the `Cast` opcode, ADR 0042): a one-element string
  to its codepoint and back. Purely ergonomic, and it overlaps with `T-020`.

## Links

Old `docs/backlog.md` item 15 ("BACKLOG 15"). ADR 0036–0038, ADR 0042, ADR 0065, ADR 0070,
ADR 0072 (non-destructive readers), ADR 0078.
Related: `T-019`, `T-020`.
