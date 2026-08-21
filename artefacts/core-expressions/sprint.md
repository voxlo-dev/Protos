# Sprint — core-expressions

Date: 2026-08-20

<!-- The SPRINT FILE: the frame above, the board below. Written by `plan` (sprint mode),
     opened by `open-sprint`, frozen by `close-sprint` with the sprint.
     - The frame is written once and approved by the user; only a deliberate re-plan touches it.
     - The board is the one living section — the workflows move lines, and that is all.
     - INDEX ONLY: every item is a ticket in `backlog/` and shows here as one line, its Summary
       verbatim. Work detail lives in the ticket, decision rationale in `sprint-decisions.md`
       next to this file. Keep the whole frame under ~a page. -->

## Goal

**Es gibt nur noch Ausdrücke.** Der Interpreter kennt heute drei Sorten von Unit — `UCore`,
`UMeta`, `UExpr` — und zwei Leser für denselben Tokenstrom: den Pratt-Parser und `build.ml`s
eigenen, grammatikblinden Cursor. Wo eine Unit hinfällt, entscheidet `Lex.core_arity` schon in
der Segmentierung, also *bevor* irgendein Parser sie sieht. Daraus folgen die Symptome, die seit
ADR 0012 im Backlog stehen: `i = i - 1 : _print i` ist ein ParseError (`T-003`), ein `"foo"` im
Pattern ist unschreibbar (`T-007`), `_len s` zerstört `s` (`T-015`), und ein `_rule` braucht für
seinen Makro-Operanden eine benannte Zwischenstufe.

Der Sprint reisst die Kategoriegrenze ein. Kern-Ops und die Meta-Ebene werden Nuds im
Pratt-Parser (ADR 0071, 0074), der implizite Write-Back fällt (ADR 0072), und ein Makro liefert
den Wert seiner letzten Unit statt des letzten nicht-nil-Werts (ADR 0073). Der zentrale Befund,
der das trägt: **`arg` ist ein Duplikat von `node` + `coerce`** — Wert- und Target-Position fallen
seit ADR 0065 von selbst aus dem Slot-Sort-Guard heraus, es braucht keine zweite
Operanden-Auflösung. Netto verschwindet mehr Code, als entsteht.

**Abnahmesignal:** `examples/brainfck.prs` läuft mit inline geschriebenen Regeln —
`_rule 3 _pattern " + " _end { … }`, ohne die sechs benannten Zwischenmakros, die heute
zwischen jeder Regel und ihrem Rumpf stehen.

## Non-goals

- **Der Segmenter-Knoten schrumpft, er fällt nicht.** `T-003` wird gelöst, aber `T-001`
  (registrierbare Delimiter, mehrzeiliges `{ … }`) und `T-002` (EOL verliert sein Privileg)
  bleiben im Backlog: `_end`-Balancierung und `consume_to_eol` überleben diesen Sprint
  unverändert. Was er beiträgt, ist die halbe Liste aus `lex.ml`, die `T-001` anklagt —
  `core_arity`, `consume_arg`, `is_operand_kw`, `is_block_opener` verschwinden. `T-008` bleibt
  damit weiter hinter `T-001`/`T-002` gesperrt.
- **Zeichen bleiben Ints.** Kein `_char`, kein Stringify-Op, keine Zeichen-Literale. Brainfuck
  `.` gibt weiterhin die Zahl aus. `T-020` und die Zeichen-Hälfte von `T-015` bleiben
  unangetastet im Backlog — bewusste Entscheidung des Users, um den Sprint auf die Struktur zu
  halten.
- **Der Rest von `T-015`**: Sequenz-Initialisierer und `_append` als Konkatenation sind eigene
  Sprachentscheidungen. Nur die „non-destructive readers"-Hälfte fällt hier.
- **Live geparste Makro-Rümpfe** (`T-004`/`T-005`). ADR 0074 macht inline und benannt identisch,
  also gibt es danach *eine* Konstruktionsstelle statt zwei — der `cap`-Freeze und der
  unbedingte Body-Cache bleiben trotzdem stehen. `T-004` wird billiger, nicht gelöst.
- **`_unpack`/`_unpackmacro`** (`T-006`). Ein auswertbares `_pattern` rückt sie näher; sie
  bleiben eine eigene Entscheidung.
- **Operator-Overloading** (`T-019`) und der Listen-Setter (`T-014`).

## Decisions

- **0071** — Die Kategorie-Trennung fällt: ein Kern-Op ist ein Ausdruck · [sprint-decisions.md](sprint-decisions.md#0071--die-kategorie-trennung-fällt-ein-kern-op-ist-ein-ausdruck)
- **0072** — Kein Kern-Op schreibt implizit zurück; ein Effekt wird geschrieben · [sprint-decisions.md](sprint-decisions.md#0072--kein-kern-op-schreibt-implizit-zurück-ein-effekt-wird-geschrieben)
- **0073** — Ein Makro liefert den Wert seiner letzten Unit · [sprint-decisions.md](sprint-decisions.md#0073--ein-makro-liefert-den-wert-seiner-letzten-unit)
- **0074** — Inline und benannt sind dasselbe: die Meta-Ebene ist die Ausdrucks-Ebene · [sprint-decisions.md](sprint-decisions.md#0074--inline-und-benannt-sind-dasselbe-die-meta-ebene-ist-die-ausdrucks-ebene)
- **0075** — Ein nebeneinandergestellter Operand ist ein Atom · [sprint-decisions.md](sprint-decisions.md#0075--ein-nebeneinandergestellter-operand-ist-ein-atom)

`T-025`, das eine offene `decision`-Ticket des Sprints, war bewusst *nicht* vorentschieden: die
Operand-Präzedenz braucht eine Zahl und einen Satz, und die Projekt-Memory hält fest, dass genau
dort die Parser-Bugs dieses Projekts landen. Es ist im Sprint als ADR 0075 gefallen.

---

## Board

<!-- The sprint scope: every ticket pulled into this sprint, one line each, its Summary
     verbatim. The status token is the only thing that moves — flip the word, and leave the
     order and shape of the list as they are.
     open     ← `open-sprint` pulls it from `backlog.md` (this is the sprint scope)
     active   ← a build workflow picked it up
     to test  ← that workflow committed it
     done     ← `e2e` or the user verified it
     At close, `close-sprint` distils the done ones and dissolves their ticket files, carries
     anything unfinished back to `backlog.md`, and freezes this file.
     A mid-sprint bug may be added here directly. -->

### Tickets

Geordnet nach Abhängigkeit, nicht nach Grösse. `T-025` steht vorn, weil jede folgende Zeile eine
Präzedenz braucht und drei Konstrukte dieselbe teilen. `T-003` ist der Umbau selbst und die
Grundlage der übrigen drei. `T-027` und `T-026` sind unabhängig voneinander und können parallel
laufen. `T-007` fällt aus `T-026` mit ab und steht nur deshalb eigenständig auf dem Board, weil
es ein eigenes Abnahmekriterium hat. `T-028` kommt zuletzt: die Prelude ist die Probe, nicht die
Nacharbeit.

**Corpus-Regel für diesen Sprint:** pro Ticket blessen, nie am Ende gesammelt — 54 von 55
Corpus-Fällen berühren Kern-Ops, und ein reviewbarer Diff hat genau eine Ursache.

- [`T-025`](../../backlog/T-025-operand-precedence.md) Die Operand-Präzedenz — nebeneinandergestellte Operanden haben kein Trennterminal, also entscheidet allein die Präzedenz, wo einer endet; heute wird die Frage pro Konstrukt neu beantwortet und braucht eine Konstante und einen Satz · decision · high · M · [spec](spec_core-ops-as-nodes.md) · to test
- [`T-003`](../../backlog/T-003-quirk3-core-ops-are-units.md) The rest of Quirk 3 — `i = i - 1 : _print i` is still a ParseError because a core-op head is self-segmented by `Lex.core_arity` and never reaches the Pratt parser · decision · medium · M · [spec](spec_core-ops-as-nodes.md) · to test
- [`T-027`](../../backlog/T-027-writeback-falls.md) Der Write-Back fällt — Arithmetik, Sequenz-Ops, `_typeof`, `_input` und `_read` schreiben ihr Ergebnis heute ins Target ihres ersten Operanden; künftig liefern sie es nur noch, und wer es behalten will, weist es zu · decision · high · M · [spec](spec_write-back-falls.md) · to test
- [`T-026`](../../backlog/T-026-meta-layer-expressions.md) Die Meta-Ebene wird Expression-Ebene — `_macro`/`_pattern`/`_rule`/`_bind*` werden Nuds im Pratt-Parser, wodurch `Build`s eigener grammatikblinder Cursor und mit ihm `UMeta`, `has_meta_block` und `is_assign_bootstrap` verschwinden · feature · high · L · [spec](spec_meta-as-expressions.md) · to test
- [`T-007`](../../backlog/T-007-bare-string-in-pattern.md) A bare `"foo"` inside a pattern body — the `_t` → `_word` unification shipped except for its pattern half: `PTerm` stayed, because pattern bodies are read by `Build`'s meta cursor, which never runs the grammar · feature · low · M · [spec](spec_meta-as-expressions.md) · to test
- [`T-028`](../../backlog/T-028-prelude-rewrite.md) Prelude und Beispielprogramme auf die neue Semantik — `proscript.prs` baut seine Vergleichs-, Logik- und Listenschicht vollständig auf dem Write-Back auf; ohne ihn ist sie stumm falsch statt laut kaputt · refactor · critical · L · [spec](spec_write-back-falls.md) · to test
