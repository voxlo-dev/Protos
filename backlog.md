# Backlog — Protos

<!-- CONTRACT (binding):
  - PURPOSE: the living index of everything OPEN. One line per ticket, two columns.
    The column IS the status — ticket files carry none.
  - DRAFT = captured, not ready to pull. BACKLOG = refined, ready to pull into a sprint.
  - IN FLIGHT lives elsewhere: once pulled, a ticket is listed on the sprint file's board
    (`artefacts/{sprint}/sprint.md`) and nowhere else. Never in both.
  - INDEX ONLY — the line is the ticket's own Summary, verbatim. Never restate or expand
    the ticket here; the detail is the file in `tickets/`.
  - WHO MOVES: `plan` and any run that captures something → Draft/Backlog · `open-sprint`
    pulls Backlog → the sprint board · `close-sprint` carries anything unfinished back here.
  - OPEN DECISIONS live here as `decision` tickets. Once settled they graduate to
    `docs/decisions.md` and leave the board for good.
  - A fix done on the spot needs no ticket. Capture only what isn't being done now.
-->

**Ticket ID = old backlog item number.** `T-009` is what the ADRs and the frozen `artefacts/`
call "BACKLOG 9". Those documents are append-only and were not rewritten, so the mapping is
1:1 by construction and stays that way. `T-016`/`T-017` come from the old "Also open, tracked
elsewhere" section; `T-007` carries the open remainder of an item that is otherwise done.

## Draft

- `T-007` A bare `"foo"` inside a pattern body — the `_t` → `_word` unification shipped except for its pattern half: `PTerm` stayed, because pattern bodies are read by `Build`'s meta cursor, which never runs the grammar · feature · low
- `T-017` Non-local exit has no replacement — `return`/`break` across frame boundaries went away with the labels; the one-shot-loop idiom covers it at the cost of readability · decision · low

## Backlog

- `T-001` Runtime block delimiters — block delimiters become a runtime table instead of hardcoded lists in `lib/lex.ml`, so `{ … }` may span lines · decision · high · M
- `T-002` EOL loses its privileged status — a grammar-aware segmenter makes "runs to end of line" a default rather than a law, allowing multi-line expressions and rule definitions · decision · medium · M–L
- `T-003` The rest of Quirk 3 — `i = i - 1 : _print i` is still a ParseError because a core-op head is self-segmented by `Lex.core_arity` and never reaches the Pratt parser · decision · medium · M
- `T-004` Macro bodies parse live — a macro body is segmented and parsed whole at first activation under a frozen `cap`; making it live means dropping both the freeze and the unconditional cache · feature · low · L
- `T-005` Collapse the `body` record — a one-field record whose collapse is trivial and must wait for `T-004` · chore · low · XS
- `T-006` `_unpack` / `_unpackmacro` — `_unpackmacro` turns a token sequence into a macro value (nearly free); `_unpack` feeds one back into the parser at runtime (risky, own ADR) · feature · medium · S + L
- `T-008` Drop `//` from the tokenizer — `/* … */` already exists as an ordinary ProScript rule, so the lexical comment is a removable privilege; afterwards the tokenizer knows only whitespace · refactor · medium · S
- `T-009` The static bind guard predates typed data — after the ADR 0064 hotfix the motivating case is still open: a sequence literal nested directly in another fails at the element slot · decision · medium · S
- `T-010` Strict separated-list syntax — the comma is optional-separator sugar today, so nothing rejects a malformed list; a strict grammar needs a FIRST-gated optional leading value, which `_opt` cannot express · feature · low · M
- `T-011` The slot sort belongs in the pattern — `_type` declares a sort globally per key, but the sort is a property of *the rule*; move it into the pattern and `_type`, the `types` registry and the declare-once BuildError all disappear · decision · high · M
- `T-012` A digit-initial chunk should match a number *grammar* — `Lex.classify_chunk` classifies on the first character alone, so `0044)` inside a comment is a fatal LexError · feature · medium · S
- `T-013` The corpus runner's wired ProScript path — `bin/main.ml` holds the path as a constant, the last place where one program is privileged · chore · low · S
- `T-014` The list setter writes with `( )` — ProScript reads with `a [ i ]` but writes with `a ( i ) = v`, because one led rule per token wins and a setter on `[` would delete the getter · decision · medium · S + M–L
- `T-015` The sequence core is unusable by hand — destructive `_len`/`_nth`, no way to make a sequence in the core, and `_append` taking only an element · decision · medium · S per piece
- `T-016` `:` separates, it does not terminate — `a : b :` is a ParseError; fixing it needs a led rule to accept `_opt` after its lead slot · feature · low · S

<!-- ENTANGLEMENT, carried over from the old backlog's ordering note:
  T-001 · T-002 · T-003 are one knot, not three independent tickets — ADR 0028 and 0023 both
  say so ("should be decided together, not piecemeal"). T-001 is the entry point. T-008 hangs
  off the same knot as its last step (dissolve every pre-assigned character down to whitespace,
  AD-8) and is only safe once T-001 and T-002 have landed.

  T-011 is the second hinge: T-007, T-009, T-010, T-014 and parts of T-015 all wait on where a
  slot's sort comes from.
-->
