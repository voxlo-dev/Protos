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

- [`T-017`](T-017-non-local-exit.md) Non-local exit has no replacement — `return`/`break` across frame boundaries went away with the labels; the one-shot-loop idiom covers it at the cost of readability · decision · low

## Backlog

- [`T-004`](T-004-macro-bodies-parse-live.md) Macro bodies parse live — a macro body is segmented and parsed whole at first activation under a frozen `cap`; making it live means dropping both the freeze and the unconditional cache · feature · low · L
- [`T-005`](T-005-collapse-body-record.md) Collapse the `body` record — a one-field record whose collapse is trivial and must wait for `T-004` · chore · low · XS
- [`T-006`](T-006-unpack-unpackmacro.md) `_unpack` / `_unpackmacro` — `_unpackmacro` turns a token sequence into a macro value (nearly free); `_unpack` feeds one back into the parser at runtime (risky, own ADR) · feature · medium · S + L
- [`T-013`](T-013-corpus-proscript-path.md) The corpus runner's wired ProScript path — `bin/main.ml` holds the path as a constant, the last place where one program is privileged · chore · low · S
- [`T-014`](T-014-list-setter-syntax.md) The list setter writes with `( )` — ProScript reads with `a [ i ]` but writes with `a ( i ) = v`, because one led rule per token wins and a setter on `[` would delete the getter · decision · medium · S + M–L
- [`T-015`](T-015-sequence-core-by-hand.md) The sequence core is unusable by hand — destructive `_len`/`_nth`, no way to make a sequence in the core, and `_append` taking only an element · decision · medium · S per piece
- [`T-019`](T-019-overloaded-plus.md) `+` overloads on the sort of its operands — `" a " + " b "` is a RunError; with `_typeof` available, `ADD_M` can dispatch on its operands' sort and concatenate strings and lists instead of failing · feature · medium · S + M · depends on `T-018`
- [`T-020`](T-020-char-as-value-subtype.md) Is a character its own value, or just an int? — a character is an int at runtime, so `_nth " Hallo " 0` answers `72` and `_typeof` cannot tell a char from a number; revisit ADR 0039 and decide whether `char` becomes a real value form beside int and float · decision · medium · M · depends on `T-018`

- [`T-023`](T-023-headless-nud-rule.md) A rule whose pattern begins with `_rep` or `_opt` has no head terminal, so the head-keyed nud table cannot hold it — "this rule matches the whole unit" is a different dispatch, not a missing case · decision · medium · M · depends on `T-021`
- [`T-029`](T-029-result-register-split.md) Das Result-Register ist gespalten: Makro-Frame vs. Frame 0 — ein Makro-Rumpf liefert seit ADR 0073 den Wert seiner letzten Unit, aber der Top-Level-Frame nimmt weiterhin den letzten *nicht-nil*-Wert · decision · medium · S
- [`T-030`](T-030-activation-namespace.md) Eine Regelaktivierung hat keinen eigenen Namensraum — die Slots einer Regel binden unter ihren NT-Namen in den einen globalen Dict, also klobbert jede innere Aktivierung die äussere; verschachteltes `while` ist deshalb heute schon kaputt · decision · high · M
- [`T-031`](T-031-block-as-scope.md) Ist ein Block ein Scope? — hat Protos sichtbare Scope-Syntax, oder bleibt Lokalität unsichtbar an der Aktivierung · decision · medium · M · depends on `T-030`
- [`T-032`](T-032-functions.md) Funktionen: Parameter und Lokalität — das letzte fehlende ProScript-Feature; die Rückgabe-Hälfte steht seit ADR 0073 · feature · high · L · depends on `T-030`

<!-- ENTANGLEMENT, carried over from the old backlog's ordering note:
  T-001 · T-002 · T-003 WERE one knot, and ADR 0028/0023 said so ("should be decided together,
  not piecemeal"). T-003 was settled in `core-expressions` as ADR 0071. The remaining knot —
  T-001 · T-002 · T-008, plus T-012 which sits in the same file — was pulled whole into the
  sprint `unit-boundaries` on 2026-08-22 and settled there as ADR 0079–0087: the unit boundary
  moves into the parser, `_delim` is not built, and ADR 0028 is closed. Nothing of the knot is
  left on this board.

  T-011 WAS the second hinge — where a slot's sort comes from — and it is answered: the binding
  keyword IS the sort (ADR 0065). It shipped in `pattern-slots` together with T-016, T-010,
  T-018, T-021, T-022, T-024 and T-009, all dissolved at close on 2026-08-20. T-007 was waiting
  on that answer and went into `core-expressions`, where the meta layer becomes the expression
  layer (T-026) and PTerm's reason to exist disappears. Of T-015 only the "non-destructive
  readers" half is being taken (as T-027); the sequence initialiser, `_append` as concatenation
  and `_char` stay here — that sprint deliberately leaves characters alone. T-014 came back out of the
  sprint unstarted: its dependency turned out not to be T-011 at all but a compound-lvalue
  decision nobody has written yet (`a [ i ] ++`), so re-scope it before pulling it again.
-->
