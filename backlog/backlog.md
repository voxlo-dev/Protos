# Backlog — Protos

<!-- CONTRACT (binding):
  - Index of every ticket NOT yet pulled into a sprint. The column IS the status:
    Draft = captured, not ready · Backlog = refined, ready to pull.
  - A pulled ticket is indexed on the sprint board instead — one board at a time.
  - Index only: the line is the ticket's Summary verbatim, the detail its file, which stays
    put next to this one in `backlog/`.
  - Writers: `plan` and any run that captures something → Draft/Backlog · `open-sprint`
    pulls Backlog → the sprint board · `close-sprint` carries unfinished work back here.
  - Open decisions live here too, as `decision` tickets.
  - A fix done on the spot needs no ticket — capture only what isn't being done now.
-->

**Ticket ID = old backlog item number.** `T-009` is what the ADRs and the frozen `artefacts/`
call "BACKLOG 9". Those documents are append-only and were not rewritten, so the mapping is
1:1 by construction and stays that way. `T-016`/`T-017` come from the old "Also open, tracked
elsewhere" section; `T-007` carries the open remainder of an item that is otherwise done.

## Draft

- [`T-007`](T-007-bare-string-in-pattern.md) A bare `"foo"` inside a pattern body — the `_t` → `_word` unification shipped except for its pattern half: `PTerm` stayed, because pattern bodies are read by `Build`'s meta cursor, which never runs the grammar · feature · low
- [`T-017`](T-017-non-local-exit.md) Non-local exit has no replacement — `return`/`break` across frame boundaries went away with the labels; the one-shot-loop idiom covers it at the cost of readability · decision · low

## Backlog

- [`T-001`](T-001-runtime-block-delimiters.md) Runtime block delimiters — block delimiters become a runtime table instead of hardcoded lists in `lib/lex.ml`, so `{ … }` may span lines · decision · high · M
- [`T-002`](T-002-eol-loses-privilege.md) EOL loses its privileged status — a grammar-aware segmenter makes "runs to end of line" a default rather than a law, allowing multi-line expressions and rule definitions · decision · medium · M–L
- [`T-003`](T-003-quirk3-core-ops-are-units.md) The rest of Quirk 3 — `i = i - 1 : _print i` is still a ParseError because a core-op head is self-segmented by `Lex.core_arity` and never reaches the Pratt parser · decision · medium · M
- [`T-004`](T-004-macro-bodies-parse-live.md) Macro bodies parse live — a macro body is segmented and parsed whole at first activation under a frozen `cap`; making it live means dropping both the freeze and the unconditional cache · feature · low · L
- [`T-005`](T-005-collapse-body-record.md) Collapse the `body` record — a one-field record whose collapse is trivial and must wait for `T-004` · chore · low · XS
- [`T-006`](T-006-unpack-unpackmacro.md) `_unpack` / `_unpackmacro` — `_unpackmacro` turns a token sequence into a macro value (nearly free); `_unpack` feeds one back into the parser at runtime (risky, own ADR) · feature · medium · S + L
- [`T-008`](T-008-drop-line-comment-from-lexer.md) Drop `//` from the tokenizer — `/* … */` already exists as an ordinary ProScript rule, so the lexical comment is a removable privilege; afterwards the tokenizer knows only whitespace · refactor · medium · S
- [`T-009`](T-009-static-bind-guard.md) The static bind guard predates typed data — after the ADR 0064 hotfix the motivating case is still open: a sequence literal nested directly in another fails at the element slot · decision · medium · S
- [`T-010`](T-010-strict-list-syntax.md) Strict separated-list syntax — the comma is optional-separator sugar today, so nothing rejects a malformed list; a strict grammar needs a FIRST-gated optional leading value, which `_opt` cannot express · feature · low · M
- [`T-011`](T-011-slot-sort-in-pattern.md) The slot sort belongs in the pattern — `_type` declares a sort globally per key, but the sort is a property of *the rule*; move it into the pattern and `_type`, the `types` registry and the declare-once BuildError all disappear · decision · high · M
- [`T-012`](T-012-number-grammar-for-chunks.md) A digit-initial chunk should match a number *grammar* — `Lex.classify_chunk` classifies on the first character alone, so `0044)` inside a comment is a fatal LexError · feature · medium · S
- [`T-013`](T-013-corpus-proscript-path.md) The corpus runner's wired ProScript path — `bin/main.ml` holds the path as a constant, the last place where one program is privileged · chore · low · S
- [`T-014`](T-014-list-setter-syntax.md) The list setter writes with `( )` — ProScript reads with `a [ i ]` but writes with `a ( i ) = v`, because one led rule per token wins and a setter on `[` would delete the getter · decision · medium · S + M–L
- [`T-015`](T-015-sequence-core-by-hand.md) The sequence core is unusable by hand — destructive `_len`/`_nth`, no way to make a sequence in the core, and `_append` taking only an element · decision · medium · S per piece
- [`T-016`](T-016-statement-separator-trailing.md) `:` separates, it does not terminate — `a : b :` is a ParseError; fixing it needs a led rule to accept `_opt` after its lead slot · feature · low · S

<!-- ENTANGLEMENT, carried over from the old backlog's ordering note:
  T-001 · T-002 · T-003 are one knot, not three independent tickets — ADR 0028 and 0023 both
  say so ("should be decided together, not piecemeal"). T-001 is the entry point. T-008 hangs
  off the same knot as its last step (dissolve every pre-assigned character down to whitespace,
  AD-8) and is only safe once T-001 and T-002 have landed.

  T-011 is the second hinge: T-007, T-009, T-010, T-014 and parts of T-015 all wait on where a
  slot's sort comes from.
-->
