# Spec — Strukturierter Kontrollfluss (`_whilenz`/`_whilelz`)

Date: 2026-07-27 · Status: done · Plan: `artefacts/structured-control/sprint-plan.md`

Sprint-weiter Spec (ein Spec für den ganzen Sprint, auf Wunsch). Entscheidungsgrundlage:
`docs/decisions.md` ADR **0024–0028**. Referenz-Entwurf: `prelude/prelude_whilez.txt`
(untracked; **Referenz, nicht Vorlage** — Polarität ist gedreht, ADR 0025).

## Goal / problem

Der Kontrollfluss ist heute Assembly (`_label`/`_brz`/`_brlz` + `Lbl`-Werte + Label-Tabelle +
Instruction Pointer). Das erzwingt, dass ein Makro-Rumpf ein **adressierbares Array** ist und
Segmentierung eifrig und rein lexikalisch läuft. Dieser Spec tauscht das gegen zwei strukturierte
Schleifen-Instruktionen; ein Makro-Rumpf wird eine **Sequenz**. Die Sprachoberfläche
(`if`/`else`, `while … do …`, `and`/`or`, Vergleiche) bleibt unverändert — sie wird in der
Prelude neu darauf gebaut.

## Scope

- **In:** Kern-Instruktionen `_whilenz`/`_whilelz`; Entfernen von `_label`/`_brz`/`_brlz`,
  `Lbl`/`TLbl`, `ULabel`, Label-Tabelle, Instruction Pointer, `Unwind`/`unwind_to`, `#jmp`,
  `--test-lbl`; Rumpf als Sequenz; Prelude-Neubau; Korpus-Migration; Unit-Test-Anpassung.
- **Out:** Lazy Segmentierung, `_delim { }`, mehrzeilige Blöcke (ADR 0028/0020/0023) ·
  Listen-Konsum, Strings (0022) · `_return`/Escape-Werte (0027) · `_lblof` (fällt ersatzlos weg) ·
  Doku-Nachzug (`konzept.md`, `architecture.md`, Spec §6.4) — das ist der `maintain-docs`-Schritt
  des Workflows, nicht ein Implement-Paket.

## Approach

**Zwei Instruktionen, feste Arität 2** — die Segmentierungs-Invariante (§1.4) bleibt gewahrt:

```
_whilenz <key> <makro>     ; solange key != 0: Makro aktivieren
_whilelz <key> <makro>     ; solange key <  0: Makro aktivieren
```

Der `<makro>`-Operand ist ein Key oder ein inline `_macro … _end` (ADR 0010, unverändert).

**Ausführung = wiederholtes `_exec`.** Jede Iteration ist exakt eine Makro-Aktivierung auf dem
bestehenden Pfad: Frame push → Unit-Sequenz durchlaufen → pop. Damit bleiben Tiefenlimit,
Ergebnis-Register-Semantik (§4.3) und die `RES = exec …`-Muster der Prelude unverändert, und es
gibt keinen zweiten Aktivierungspfad. Die Schleifen-Instruktion selbst ergibt `Nil` (wie zuvor
`_brz`). Die Bedingung wird **vor** jeder Iteration geprüft (0 Iterationen sind möglich).

**`break` ist kein Konstrukt** (ADR 0024): der Rumpf schreibt den Bedingungs-Key. Dieselbe
Mechanik kodiert die Einmal-Ausführung, auf der `IF_ELSE_M`, `ISZERO_M`, `ISNEG_M`, `AND_M`,
`OR_M` beruhen.

**Frame wird sequenziell.** `frame` verliert `mutable ip`, `body` verliert `labels`. Beide
Treiberschleifen (`Eval.activate`s `while f.ip < n` und `Eval.drive_frame0`) werden zu geradem
Durchlauf über die Unit-Folge. `Lex.segment` gibt nur noch Units zurück, keine Label-Tabelle.

## Behaviour delta

Das Projekt hat kein `behaviour.md` — `docs/konzept.md` füllt die Rolle. Die Deltas:

1. `_label`, `_brz`, `_brlz` existieren nicht mehr; ihre Verwendung ist ein Parse-/Runtime-Fehler.
2. `_whilenz key m` aktiviert `m` wiederholt, solange `key != 0`; Prüfung vor jeder Iteration;
   Ergebnis der Instruktion ist `Nil`. `_whilelz` analog für `key < 0`.
3. Nicht-numerischer Bedingungs-Key → `RunError` (gleiche Regel wie beim alten `_brz`).
4. Ein Makro-Rumpf ist eine Sequenz — es gibt keine adressierbare Unit-Position mehr, also auch
   keinen `Lbl`-Wert und keinen Frame-übergreifenden Sprung (ADR 0027).
5. Top-Level-Units laufen genau einmal, in Lesereihenfolge. Es gibt keinen Vorwärtssprung mehr,
   der eine `_expr`-Installation überspringt, und keinen Rückwärtssprung, der eine Unit erneut
   parst.
6. Die Sprachoberfläche bleibt identisch: `if c then … else …`, `while c do …`, `and`/`or`
   (short-circuit), alle Vergleichsoperatoren, `exec`, `{ … }`, `:`, Listen — unverändertes
   Verhalten, neu implementiert.

## Components

| Datei | Änderung |
| --- | --- |
| `lib/types.ml` | `TLbl`/`Lbl` raus; `Brz`/`Brlz` → `Whilenz`/`Whilelz`; `ULabel` raus; `body = { units }` (ohne `labels`); `frame` ohne `mutable ip` |
| `lib/lex.ml` | `segment` gibt nur Units zurück (Signatur ändert sich, viele Call-Sites); `_label`-Pre-Scan + Duplikatsprüfung raus; `core_arity` für die beiden neuen Opcodes (2) |
| `lib/frame.ml` | `exception Unwind`, `unwind_to`, `has_frame` raus; `push`/`pop`/`depth`/`max_depth`/`current` bleiben |
| `lib/eval.ml` | `do_branch` → Schleifen-Ausführung über den `_exec`-Pfad; `activate` und `drive_frame0` als gerade Sequenz-Durchläufe; `ULabel`-Zweig und die `Unwind`-Handler raus; `TLbl` aus Typprüfung/Koerzierung |
| `lib/parse.ml`, `lib/build.ml` | `ULabel`-Dispatch und `TLbl`-Fälle raus |
| `lib/cache.ml` | **Prüfen:** ohne Rückwärtssprünge läuft jede Top-Level-Unit genau einmal, und Makro-Rümpfe frieren ihre Grammatik zur Definitionszeit ein (§5.1) → `Cache.top` hat keinen Treffer-Fall mehr. Wenn tot: entfernen, sonst die Rechtfertigung im Paketbericht festhalten (→ ADR-Kandidat) |
| `lib/oracle.ml` | `segment`-Signatur nachziehen |
| `bin/main.ml` | `--test-lbl` und die Lbl-Injektion raus; `segment`-Signatur |
| `prelude/prelude.txt` | Neubau aus `prelude_whilez.txt`, **jede Schleife polaritätsgedreht**; `#jmp`-Regel raus (prec 10 wird frei) |
| `corpus/` | 4 löschen, 4 umschreiben, 1 prüfen (Tabelle unten) |
| `test/test_protos.ml` | ~36 label-bezogene Stellen; drei Label-Tabellen-Tests löschen, `segment`-Call-Sites (7×) nachziehen, `t_recursion`, Opcode-Dispatch-Tests anpassen, neue Tests für die Schleifen |

### Korpus-Migration

| Fall | Aktion |
| --- | --- |
| `countdown-core` | umschreiben — Kern-Countdown auf `_whilelz`/`_whilenz` |
| `recursion` | umschreiben — Abbruch-`_brz` → Einmal-Schleife um den rekursiven `_exec`; **belegt ADR 0027** |
| `inline-loop` | umschreiben — build-once/Warm-Cache (ADR 0010) muss abgedeckt bleiben |
| `expr-label-isolation` | umschreiben + umbenennen (Label-Sealing-Begründung entfällt, Test bleibt gültig) |
| `while-loop` | prüfen — Oberfläche unverändert, Erwartung sollte identisch bleiben |
| `local-jump` | löschen — Idiom existiert nicht mehr |
| `frame-label-isolation` | löschen — ohne Labelnamen keine Kollision |
| `jump-forward-over-expr` | löschen — Vorwärtssprünge entfallen (genau der Unlock) |
| `jump-backward-over-expr` | löschen — der gv-Cache-Re-Parse-Pfad verschwindet mit den Sprüngen (siehe `cache.ml`) |
| `unwind-hook` | löschen — ADR 0027 |

## Strategy

- **Test:** core · **e2e:** no
- **Smoke script:** —
- **Modules to test:** `lib/lex.ml` (Segmentierung ohne Label-Tabelle, `core_arity` der neuen
  Opcodes), `lib/eval.ml` (Schleifen-Semantik: 0 Iterationen, n Iterationen, `break` durch
  Key-Schreiben im Rumpf, verschachtelte Schleifen, `_whilelz`-Grenzfälle bei 0 und negativ,
  nicht-numerischer Key → `RunError`, Tiefenlimit bei rekursivem `_exec` in einer Schleife),
  `prelude/prelude.txt` über den `corpus/` (Akzeptanz-Suite = der eigentliche Test)
- **Implementation — technique:** direct
- **Implementation — execution:** **gemischt (Nutzerentscheidung)** — P1 `inline`,
  P2 + P3 `subagent-driven: dynamic`
- **e2e test case:** —

## Implement packages

- **P1 — Kern-Umbau** *(inline)* — Label-Maschinerie entfernen, `_whilenz`/`_whilelz` einbauen,
  Rumpf als Sequenz, `cache.ml`-Prüfung. Gate: **`dune build` grün**. `dune test` ist an dieser
  Stelle bewusst rot (Prelude und Korpus hängen noch an `_brz`) — das ist erwartet und wird im
  Commit vermerkt. Files: `lib/{types,lex,frame,eval,parse,build,cache,oracle}.ml`, `bin/main.ml`.
- **P2 — Prelude-Neubau** *(subagent)* — `prelude/prelude.txt` aus `prelude_whilez.txt`
  übertragen, **Polarität gedreht** (die `_exec NOT_M`-Zeilen nach jeder Bedingungs-Auswertung
  entfallen dabei), `#jmp`-Regel raus, `ISNEG_M`-Entwurfsfehler beheben (s. offene Frage).
  Gate: Prelude lädt fehlerfrei; `corpus/while-loop`, `compare-matrix`, `cond-inline`,
  `short-circuit`, `canonicalize` grün. Files: `prelude/prelude.txt`.
- **P3 — Korpus + Unit-Tests** *(subagent)* — Migrationstabelle abarbeiten, `test_protos.ml`
  nachziehen, neue Schleifen-Tests schreiben. Gate: **`dune test` vollständig grün**.
  Files: `corpus/**`, `test/test_protos.ml`.

## Acceptance criteria

- [x] `_label`, `_brz`, `_brlz`, `#jmp`, `--test-lbl` existieren nirgends mehr in `lib/`, `bin/`,
      `prelude/`, `corpus/`
- [x] `Lbl`, `TLbl`, `ULabel`, `body.labels`, `frame.ip`, `Frame.Unwind`, `Frame.unwind_to` sind
      entfernt; `types.ml` bleibt wildcard-frei (Projekt-Codestyle)
- [x] `_whilenz k m` führt `m` 0-mal aus, wenn `k = 0`; n-mal, wenn der Rumpf `k` nach n
      Iterationen auf 0 setzt
- [x] `_whilelz k m` läuft bei `k < 0`, nicht bei `k = 0` und nicht bei `k > 0`
- [x] Ein Rumpf, der den Bedingungs-Key setzt, beendet die Schleife sofort nach der laufenden
      Iteration (`break`-Idiom)
- [x] Verschachtelte Schleifen laufen unabhängig; die innere beendet die äußere nicht
- [x] Nicht-numerischer Bedingungs-Key → `RunError`
- [x] Rekursion bleibt ausdrückbar: `corpus/recursion` liefert unverändert `3,2,1,0`
- [x] `corpus/while-loop` liefert unveränderte Ausgabe gegenüber `main`
- [x] Alle Oberflächen-Korpusfälle (`arith-precedence`, `assign-chain`, `canonicalize`,
      `comma-list`, `compare-matrix`, `cond-inline`, `exec-macro`, `expr-block`, `increment`,
      `list-literal`, `macro-result`, `neg-prefix`, `paren`, `short-circuit`, `stmt-sequence*`,
      `depth-limit`) liefern unveränderte Ausgabe
- [x] `dune test` grün (Unit-Suite + Korpus)

## Open questions

1. **`prelude_whilez.txt` Z. 115 (`ISNEG_M`):** ✅ gelöst in P2 — `ISNEG_M` nutzt jetzt
   `_whilelz`s eigene Testrichtung mit dem Einmal-Schleifen-Break, spiegelbildlich zu `ISZERO_M`.
2. **`lib/cache.ml`:** ✅ als tot festgestellt und in P1 gelöscht → ADR 0030.

Zusätzlich während der Umsetzung entstanden und entschieden:

3. **Inline-Makro als Core-Operand:** `_whilenz K _macro … _end` war mit dem bestehenden
   `arg`-Typ nicht darstellbar. Neue Variante `AMacro` → ADR 0029.
