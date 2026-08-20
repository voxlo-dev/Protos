# T-007 — A bare `"foo"` inside a pattern body

- **Summary:** The `_t` → `_word` unification shipped except for its pattern half: `PTerm` stayed, because pattern bodies are read by `Build`'s meta cursor, which never runs the grammar
- **Category:** feature
- **Importance:** low
- **Effort:** M
- **Depends on:** `T-011` — the pattern element set moves there anyway. — **met**, shipped in sprint `pattern-slots` (2026-08-20); the ticket file dissolved at close, the record is the frozen board plus its ADRs

## Why

The old backlog item "`_t` → `_word`: a terminal *is* a string" was **split in two at build
time** and mostly done in sprint `file-io-names` (ADR 0056, 0059, 0060): the `Term` value
constructor and the `TTerm` slot type left the value model, and `_word` gained a core-operand
form plus a nud.

The half that does not work is a bare `"foo"` inside a pattern. Pattern bodies are read by
`Build`'s meta cursor, which never runs the grammar, and `"…"` has been a grammar rule since
ADR 0041 — so the string literal simply is not available where a pattern is read. The `PTerm`
pattern element therefore stayed.

This ticket carries what is left of the old item 7 so that the "BACKLOG 7" references in the
ADRs and in `artefacts/` still resolve to something.

## What

Make a pattern body able to see the grammar (or give the meta cursor its own literal form), so
that `PTerm` can go and a terminal in a pattern is spelled the same way as everywhere else.

## Links

Old `docs/backlog.md` item 7 ("BACKLOG 7", otherwise done). ADR 0056, 0059, 0060, 0041.
Related: `T-006`, `T-010`, `T-011`.
