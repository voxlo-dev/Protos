# Plan — Strukturierter Kontrollfluss (`_whilenz`/`_whilelz` statt Labels & Branches)

Date: 2026-07-27
Sprint: `structured-control`

Sprint-Plan (*Lastenheft*, Produkt-/Sprachebene). Erzeugt von `plan` im sprint-plan-Modus;
Grundlage für `spec-design`. Grundlage dieses Plans: `TODO.md`, der Entwurf
`prelude/prelude_whilez.txt` (295 Z.), `docs/konzept.md` §1.4/§6/§9.3/§11,
`docs/decisions.md` 0021–0023, `artefacts/interpreter-init/spec-interpreter1.md` §6.4.

## Vision / goal

Protos' Kontrollfluss ist heute Assembly: `_label`, `_brz`, `_brlz`, ein `Lbl`-Wertetyp,
eine Label-Tabelle pro Frame und ein Instruction Pointer, der in ein adressierbares
Unit-Array zeigt. Das ist mächtig, aber es zwingt dem *ganzen* Interpreter eine
Architektur auf: Makro-Rümpfe müssen indizierbare Arrays sein, Segmentierung muss
eifrig und rein lexikalisch laufen, und jeder Sprung braucht Frame-Identität.

Dieser Sprint tauscht das gegen **eine strukturierte Schleifen-Instruktion**. Ein
Makro-Rumpf wird eine **Sequenz** statt eines adressierbaren Arrays. Alles, was die
Prelude heute an Kontrollfluss anbietet (`if`/`else`, `while`, `and`/`or`, die
Bool-Primitive, die Vergleichsmakros), wird darauf neu gebaut — ohne Verlust an
Ausdrucksstärke, die der Sprache heute wirklich zur Verfügung steht.

Der eigentliche Gewinn liegt hinter dem Sprint: **ohne Vorwärtssprünge darf
Segmentierung lazy werden.** Damit fällt die Zirkularität, an der die Delimiter-Tabelle
(`_delim { }`) und mehrzeilige Blöcke hängen (ADR 0020/0023). Das ist ausdrücklich
*nicht* Teil dieses Sprints — dieser Sprint schließt nur die Tür auf.

## Scope

**Drin:**

- Kern: `_label`, `_brz`, `_brlz` entfallen; `_whilenz` und `_whilelz` kommen.
- Der `Lbl`-Wertetyp, die Label-Tabelle pro Frame und der Instruction Pointer entfallen.
- Makro-Rumpf wird Sequenz statt adressierbares Array.
- Prelude-Neubau: Bool-Primitive, alle Vergleichsmakros, `AND_M`/`OR_M`, `WHILE_M`,
  `IF_ELSE_M` — Grundlage ist der bestehende Entwurf `prelude/prelude_whilez.txt`.
- Korpus-Migration: 9 label-abhängige Fälle umschreiben oder löschen (Tabelle unten).
- Doku: `konzept.md` §1.4 (Branching-Block), §6 (ganz), §9.3, §11; Spec §6.4.
- Aufräumen: `--test-lbl` in `bin/main.ml`, `#jmp`-Regel in der Prelude,
  `_lblof` als offener Punkt in §11.

**Bewusst draußen:**

- Lazy Segmentierung, `_delim { }`, mehrzeilige Blöcke (ADR 0020/0023) — Folge-Sprint.
- Listen-Konsum und Strings (ADR 0022), strikte Listen-Syntax (ADR 0016).
- Nicht-lokaler Frame-Ausstieg (`_return`, Escape-Werte) — siehe AD-4.

## User stories

- Als Sprachnutzer will ich Schleifen und Bedingungen schreiben, ohne Labels zu
  vergeben und ohne über Sprungrichtungen nachzudenken, damit Protos-Code lesbar ist.
- Als Sprachnutzer will ich `break` ausdrücken können, ohne dass die Sprache dafür ein
  eigenes Konstrukt braucht.
- Als Implementierer will ich einen Makro-Rumpf als Sequenz behandeln dürfen, damit
  Segmentierung später lazy werden kann.
- Als Implementierer will ich, dass der Kern nicht wächst: jedes ableitbare Konstrukt
  gehört in die Prelude, nicht in die Instruktionsliste.

## Features

- **`_whilenz <key> <makro>`** — führt das Makro wiederholt aus, solange `key != 0`.
  Feste Arität 2 (Segmentierungs-Invariante §1.4 gewahrt); der Makro-Operand darf ein
  Key oder ein inline `_macro … _end` sein (ADR 0010). Der Rumpf ist selbst ein Frame.
- **`_whilelz <key> <makro>`** — dasselbe, solange `key < 0`. Ersetzt `_brlz`.
- **`break` fällt gratis ab** — der Rumpf setzt den Bedingungs-Key. Genau dieser Trick
  kodiert im Entwurf auch die Einmal-Ausführung (`ACC = 1` als erste Rumpfzeile).
- **`if`/`else` als Einmal-Schleife** — `IF_ELSE_M` bleibt eine reine Prelude-Regel
  (eine Regel, `_opt`-else, ADR 0015 unverändert). Keine `_ifz`-Kerninstruktion.
- **`while … do …` unverändert an der Oberfläche** — der Bedingungs-Slot bleibt
  `_ntdefer` (ADR 0019); `WHILE_M` threadet das Re-Evaluieren einmalig in der Prelude.
- **Rekursion ohne Abbruch-Sprung** — der Abbruch-`_brz` in `COUNT_M` wird zur
  Einmal-Schleife um den rekursiven `_exec`. Muss im Korpus belegt werden.

## Refactors

- **Makro-Rumpf: Array → Sequenz** — der Grund, warum dieser Sprint existiert. Betrifft
  `lib/frame.ml`, `lib/eval.ml`, `lib/build.ml`, `lib/types.ml`.
- **Label-Maschinerie ersatzlos entfernen** — `Lbl`, Label-Tabelle, Instruction Pointer,
  `--test-lbl`, `#jmp`. Blast-Radius heute: `lib/{build,eval,frame,grammar,lex,oracle,
  parse,types}.ml`, `bin/main.ml`, `test/test_protos.ml`.

## Architecture & domain decisions

Diese vier Entscheidungen formen alles andere; sie graduieren als ADR 0024–0027 nach
`docs/decisions.md`.

### AD-1 — Bedingung ist ein **Key**, kein Makro

`_whilenz <key> <makro>`. Die Alternative (Bedingung als Makro, pro Iteration `_exec`t
und am Ergebnis getestet) wirkte im TODO bequemer, ist aber schlechter:

- Das Argument gegen die Key-Form war, "jeder Aufruf muss das Re-Evaluieren selbst
  threaden". Der Entwurf widerlegt das: es threadet genau **eine** Stelle, `WHILE_M`,
  mit zwei Zeilen — die Oberfläche `while … do …` bleibt unverändert.
- Die Key-Form macht `break` **gratis** (Key im Rumpf setzen) und damit auch die
  Einmal-Ausführung, auf der `IF_ELSE_M`, `ISZERO_M`, `ISNEG_M`, `AND_M` und `OR_M` im
  Entwurf beruhen. Die Makro-Form nimmt das weg und bräuchte Ersatzkonstrukte.
- Arität 2, gleiche Form wie das alte `_brz <key> <ziel>` — kleinster Kern.

### AD-2 — Polarität positiv: `_whilenz` / `_whilelz`

Loop **solange** `key != 0` bzw. `key < 0`. Der Entwurf schreibt `_whilez` (invers, aus
`_brz` geerbt). Konkreter Beleg für die positive Form: in `WHILE_M` und in den
Vergleichsmakros des Entwurfs entfallen damit die `_exec NOT_M`-Zeilen nach jeder
Bedingungs-Auswertung. Der Bruch mit der `_brz`-Namenserbfolge kostet nichts, weil
`_brz` in diesem Sprint gelöscht wird.

**Folge:** der Entwurf `prelude_whilez.txt` ist eine *Referenz*, keine Vorlage — jede
Schleife darin muss beim Übertragen in der Polarität gedreht werden.

### AD-3 — Kein `_ifz`/`_ifnz` im Kern

`if` bleibt ableitbar (zwei Einmal-Schleifen, wie im Entwurf). Der Kern wächst nicht —
das ist der Kernpunkt von Protos, und eine Instruktion, die die Prelude selbst bauen
kann, gehört nicht hinein. Preis: die `IF_ELSE_M`-Stelle in der Prelude braucht einen
`ELSE`-Sentinel, klobbert `ACC` und ist erklärungsbedürftig — sie muss entsprechend
kommentiert werden. Revidierbar, falls die Prelude unlesbar wird.

### AD-4 — Nicht-lokaler Ausstieg entfällt ersatzlos

`break`/`continue` sind über AD-1 abgedeckt. Ein Frame-Ausstieg (`_return`, longjmp,
Escape-Werte) kommt **nicht** in diesem Sprint. Konsequenzen, bewusst akzeptiert:

- `corpus/unwind-hook` und die longjmp-Semantik aus §6.2 entfallen ersatzlos.
- Früher Ausstieg aus einem Makro geht nur noch, indem der Rest des Rumpfs in eine
  Einmal-Schleife gehüllt wird. Rekursion bleibt damit möglich (Korpus-Beleg nötig).
- `_lblof` (§11) und der computed-jump-Ast fallen ganz weg.
- Wenn sich das in der Praxis als zu eng erweist, ist das ein eigener Sprint, kein
  Nachtrag.

### Korpus-Migration (9 Fälle)

| Fall | Schicksal | Begründung |
| --- | --- | --- |
| `countdown-core` | umschreiben | Kern-Countdown auf `_whilelz`/`_whilenz` |
| `recursion` | umschreiben | Abbruch-`_brz` → Einmal-Schleife; belegt AD-4-Tragfähigkeit |
| `inline-loop` | umschreiben | build-once/Warm-Cache (ADR 0010) muss abgedeckt bleiben |
| `jump-backward-over-expr` | umschreiben | gv-Cache-Re-Parse-Pfad muss abgedeckt bleiben — siehe offene Frage |
| `expr-label-isolation` | umschreiben + umbenennen | Test bleibt gültig, die Label-Sealing-Begründung entfällt |
| `while-loop` | prüfen | Oberfläche unverändert, Erwartung sollte identisch bleiben |
| `local-jump` | löschen | Idiom „unbedingter lokaler Sprung" existiert nicht mehr |
| `frame-label-isolation` | löschen | ohne Labelnamen gibt es keine Kollision mehr |
| `jump-forward-over-expr` | löschen | Vorwärtssprünge entfallen — genau das ist der Unlock |
| `unwind-hook` | löschen | AD-4 |

## Open questions

1. **Deckt der neue Korpus den gv-Cache-Re-Parse-Pfad noch ab?** `jump-backward-over-expr`
   testet heute, dass ein *Top-Level*-Rückwärtssprung über eine `_expr`-Unit den
   `(Unit, Grammatik-Version)`-Cache invalidiert. Ein `_whilenz`-Rumpf ist ein
   Makro-Frame, kein Top-Level. Falls der Pfad so nicht mehr erreichbar ist, braucht
   `spec-design` entweder einen anderen Testweg oder die Feststellung, dass der Pfad mit
   den Top-Level-Sprüngen ebenfalls verschwindet.
2. **Endlosschleifen.** Es gibt ein Frame-Tiefenlimit (`corpus/depth-limit`), aber kein
   Iterationslimit. Ein `_whilenz` kann hängen. Braucht der Interpreter ein Limit, oder
   ist das wie bisher Nutzerverantwortung? (Empfehlung: keine Änderung — ein Rückwärts-
   sprung konnte das genauso.)
3. **Entwurfsfehler in `prelude_whilez.txt` Z. 115:** `_whilelz ACC _whilez ACC _macro …`
   in `ISNEG_M` — zwei Schleifenköpfe auf einem Rumpf. Beim Übertragen zu klären.
4. **ADR 0021 teil-veraltet:** die dortige Begründung stützt sich auf „`_brz`/`#jmp`
   setzen den Instruction Pointer auf `units_toks.(ip)`". `#jmp` verschwindet, prec 10
   wird frei. 0021 bleibt append-only — die neue ADR muss das explizit richtigstellen.
5. **Bleibt EOL der Instruktions-Boundary?** ADR 0021 begründet EOL damit, dass jeder
   Sprung sonst sein Ziel verliert. Ohne Sprünge fällt dieses Argument weg — aber die
   Änderung gehört in den Folge-Sprint (lazy Segmentierung), nicht hierher. Hier nur
   festhalten, nicht anfassen.
