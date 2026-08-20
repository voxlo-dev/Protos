# T-028 — Prelude und Beispielprogramme auf die neue Semantik

- **Summary:** `proscript.prs` baut seine Vergleichs-, Logik- und Listenschicht vollständig auf dem Write-Back auf; ohne ihn ist sie stumm falsch statt laut kaputt, und muss mitsamt den vier Beispielprogrammen neu geschrieben werden
- **Category:** refactor
- **Importance:** critical
- **Effort:** L
- **Depends on:** `T-027`, `T-026`

## Why

Das ist nicht Nacharbeit, sondern die eigentliche Probe. Die Prelude ist das einzige echte
Protos-Programm, das es gibt — wenn die neue Kernsemantik trägt, dann sieht man es hier, und wenn
sie eine Lücke hat, dann fällt sie hier auf und nirgends sonst.

Gefährlich ist dabei die *Art* des Bruchs. Fällt der Write-Back, dann rechnet `ACC - OP` in
`EQ_M` weiterhin fehlerfrei — nur landet das Ergebnis nirgends, und `_exec ISZERO_M` liest den
alten Wert von `ACC`. Kein Fehler, keine Ausnahme, ein falsches Ergebnis. Betroffen sind
`EQ_M`, `NE_M`, `LT_M`, `GE_M`, `GT_M`, `LE_M`, `AND_M`, `OR_M`, `ISZERO_M`, `ISNEG_M` und die
`_len`/`_nth`-Nutzer `LIST_LEN_M`, `LIST_GET_M`, `LIST_SET_M`, `FOR_M`, `UNTIL_M` — also die
Schichten 3 bis 7 von sieben.

Dazu kommt die zweite Hälfte: die Änderung am Result-Register (`T-027`) verschiebt potenziell das
Ergebnis **jedes** Makros, weil nicht mehr der letzte nicht-nil-Wert gewinnt, sondern die letzte
Zeile. Jedes Makro braucht eine bewusste letzte Zeile statt einer zufälligen.

## What

`examples/proscript.prs` auf explizite Zuweisung und Ausdrucks-Kern umschreiben, Schicht für
Schicht in der Reihenfolge, in der sie aufeinander aufbauen (ADR 0007), und `docs/proscript.md`
mit ihr nachziehen — es ist eine geführte Lesung der Datei und driftet sonst sofort.

Dieselbe Behandlung für `examples/brainfck.prs`, `bubblesort.prs`, `ps_fakultaet.prs` und
`helloworld.prs`. Für Brainfuck ist zusätzlich zu prüfen, ob die Regeln jetzt ohne die benannten
Zwischenmakros (`PLUS`, `MINUS`, `LEFT`, `RIGHT`, `PRINT`, `RUNLOOP`) auskommen — das inline
geschriebene `_rule 3 _pattern " + " _end { … }` ist die Abnahmeform dieses Sprints.

Nicht in Scope: dass Brainfuck `.` ein Zeichen statt einer Zahl ausgibt. Das ist `T-020`/`T-015`
und bleibt im Backlog.

## Links

Folgt aus `T-027` (Write-Back) und `T-026` (Meta-Ebene). ADR 0007 (Schichtung nach
Capture-Abhängigkeit), ADR 0058 (ProScript ist ein Programm). Zieht `docs/proscript.md` mit.
