# Spec — Rename-Pass, `_word` und ProScript

Date: 2026-08-15 · Status: draft · Plan: [sprint-plan.md](sprint-plan.md) (AD-5, AD-6)

Feature spec für `dynamic-workflow` — das *Pflichtenheft*. Spec 2 von 2 im Sprint
`file-io-names`; Spec 1 ([spec_file-io-import.md](spec_file-io-import.md)) ist done.
Wegwerf-Artefakt: die durable Wahrheit graduiert am Docs-Schritt nach `konzept.md`,
`architecture.md` und `decisions.md`.

## Goal / problem

Drei Dinge, die alle denselben Diff anfassen — die Namen im Kern, das Wertemodell hinter `_t`,
und den Sonderstatus der Prelude:

1. **Die Kernnamen zitieren gelöschte Mechanismen.** `_whilenz`/`_whilelz` sprechen
   Branch-on-Zero-Vokabular aus der `_brz`-Ära, die ADR 0027 entfernt hat; `_expr` installiert
   eine Grammatik*regel*, keine Expression; `_nt`/`_t` sind BNF-Begriffe für etwas, das kein
   Nichtterminal ist. Ein Kern, dessen These Minimalität ist, kann falsche Namen am wenigsten
   verstecken — er hat keine Bibliothek, in der sie untergehen.
2. **`Term` ist ein Wertkonstruktor, dessen ganzer Inhalt ein Name ist** — seit ADR 0039 ist ein
   Name ein String. Der Konstruktor trägt nichts mehr, was der String nicht trägt.
3. **Die Prelude ist kein Interpreterbestandteil mehr.** Seit Spec 1 kann ein Programm sich
   selbst laden (`_read` + `_exec`). Damit ist `--prelude` ein Schalter für etwas, das die
   Sprache inzwischen selbst kann — und die Prelude ist ein Programm unter Programmen. Sie
   bekommt einen eigenen Namen: **ProScript**.

Nutzerwert: `konzept.md` §1.4 wird ohne ADR-Historie lesbar, ein Meta-Wert verlässt das Modell,
und ein Protos-Programm ist ab hier selbsttragend — es sagt selbst, welche Sprache es spricht.

## Scope

- **In:**
  - Kern-Rename in einem Zug, neun Namen (ADR 0055, Tabelle unten).
  - `Term`/`TTerm` raus; `_t foo` liefert einen String (ADR 0056).
  - `_word` als **Operandenschlüsselwort** und mit **nud** (ADR 0056, BACKLOG 7).
  - Umbenennung Prelude → ProScript: `prelude/prelude.prs` → `examples/proscript.prs`,
    `docs/prelude.md` → `docs/examples.md`, Korpusmarker `+prelude` → `+proscript`.
  - `--prelude` entfällt aus dem CLI; die REPL startet nackt.
  - `examples/helloworld.prs` als erstes selbstladendes Programm.
- **Out:**
  - **Verschachtelung von Kernops in Operandenposition** (`_exec _read PRS _word …`) — heute
    erwogen und **verworfen**: sie macht die Arität-Buchhaltung der Segmentierung rekursiv und
    spart gegenüber der Zwei-Zeilen-Form genau eine Zeile. Als `proposed`-ADR festhalten, nicht
    bauen.
  - `_and`/`_or`/`_xor` werden **nicht** umbenannt, obwohl sie mit ProScripts logischem
    `and`/`or` kollidieren (ADR 0055: Blast-Radius reviewbar halten).
  - BACKLOG 6 (`_unpackmacro`) und BACKLOG 11 (`_collect <sort> _bind X`) — beide werden durch
    diese Spec billiger, keins wird hier gebaut.
  - Der geplante große Korpus-Umbau. Der feste ProScript-Ladeweg im Runner ist bis dahin
    **ausdrücklich temporär** (siehe Behaviour-Delta 4).

## Approach

Vier Packages in fester Reihenfolge, jedes mit genau **einer** Ursache im Korpus-Diff:

**Zuerst der Umzug** (P1) — reine Datei- und Pfadumbenennung, **kein** `out.*`-Diff. Damit ist
der Arbeitsbaum sauber, bevor die semantischen Änderungen anfangen. (Der Baum trägt den Anfang
davon bereits uncommitted: `prelude/prelude.prs` und `docs/prelude.md` gelöscht, `examples/` und
`docs/examples.md` untracked — P1 committet das mit, es wird nicht separat vorweggenommen.)

**Dann das Wertemodell** (P2) — `Term`/`TTerm` verlassen `types.ml`, `_t` liefert einen String.
Der Name `_t` bleibt in diesem Package noch stehen: so ist der `out.dict`-Diff hier *nur* der
Wertewechsel, nicht zusätzlich eine Umbenennung.

**Dann die Namen** (P3) — alle neun in einem Zug, mechanisch. Der größte Diff, aber der am
leichtesten zu reviewende: jede geänderte Zeile hat dieselbe Ursache.

**Zuletzt das Neue** (P4) — `_word` bekommt die Positionen, die es vorher nicht hatte. Das ist
das einzige Package, das Fähigkeit hinzufügt statt umzubenennen, und es baut auf dem Namen aus
P3 auf.

Warum diese Reihenfolge und nicht P2/P3 getauscht: `Term` zu entfernen *und gleichzeitig* `_t`
umzubenennen produziert einen Diff, in dem man nicht sieht, welche Zeile aus welchem Grund
anders ist — und der Korpus ist bei der Pattern-Element-Chirurgie das einzige Netz (ADR 0056).

## Behaviour delta

Das Projekt hat kein `behaviour.md`; `docs/konzept.md` füllt die Rolle. Die Regeln, die dort am
Docs-Schritt landen:

1. **Die Prelude heißt ProScript** und liegt als `examples/proscript.prs` bei den
   Beispielprogrammen. Sie ist kein privilegierter Interpreterbestandteil mehr, sondern das
   erste Protos-Programm, das die Sprache aufspannt.
2. **`--prelude` existiert nicht mehr.** Ein Programm lädt ProScript selbst:
   `_read PRS _word examples/proscript.prs` gefolgt von `_exec PRS`. Pfade lösen gegen cwd auf
   (ADR 0057), Beispiele werden von der Repo-Wurzel aus gestartet.
3. **Die REPL startet nackt** — nur der Kern, keine Grammatik. Wer ProScript will, tippt die
   zwei Zeilen. Das ist der konsequente Fall von Regel 1: die REPL bekommt keinen Sonderweg
   zurück, den die Sprache gerade abgeschafft hat.
4. **Der Korpus-Runner lädt ProScript für Fälle mit `+proscript` fest aus
   `examples/proscript.prs`** — als eigener Tokenstrom mit eigenem `src`-Namen, Mechanismus
   unverändert. Das ist **Testinfrastruktur, kein Sprachfeature, und ausdrücklich temporär**:
   der Pfad ist verdrahtet, bis der geplante Korpus-Umbau ihn mitzieht. Als BACKLOG-Eintrag
   festhalten, damit die Verdrahtung nicht still zur Dauerlösung wird.
5. **`_t foo` liefert einen String.** `Term` und `TTerm` existieren nicht mehr; ein Slot mit
   Terminal-Charakter bindet einen String, und der Bind-Guard (§4.2) hat eine Kategorie weniger
   zu trennen. Das Pattern-Element **bleibt** — ein nacktes `"foo"` im Pattern wäre unmöglich,
   weil Pattern-Rümpfe von `Build`s Meta-Cursor gelesen werden und `"…"` seit ADR 0041 eine
   Grammatikregel ist, die der Cursor nie ausführt.
6. **Neun Kernnamen sind umbenannt** — Semantik und Arität unverändert. Die alten Namen sind
   **keine Aliase**; sie sind weg, und ihre Verwendung ist ein gewöhnlicher Parse-/Namensfehler.

   | heute | neu |
   | --- | --- |
   | `_delete` | `_del` |
   | `_whilenz` | `_whilenot0` |
   | `_whilelz` | `_whileneg` |
   | `_expr` | `_rule` |
   | `_exprright` | `_ruleright` |
   | `_nt` | `_bind` |
   | `_ntcollect` | `_bindcollect` |
   | `_ntdefer` | `_binddefer` |
   | `_t` | `_word` |

   (`_read`→`_input` aus derselben ADR-0055-Tabelle ist bereits in Spec 1 passiert.)
7. **`_word` ist ein Operandenschlüsselwort.** `_word <token>` zählt als *ein* Argument
   (`is_operand_kw` → `consume_arg` rechnet `j + 2`) und liefert dort einen String. Damit geht
   `_read PRS _word examples/proscript.prs` — ein Pfad ohne Anführungszeichen, ohne Grammatik,
   also auch **vor** dem Laden von ProScript. Das ist der Grund, warum es überhaupt im Kern
   sitzen muss: der Bootstrap-Loader kann sich nicht auf eine Regel stützen, die er erst lädt.
8. **`_word` hat einen nud.** `x = _word moin` bindet `"moin"`, wo heute ein
   `ParseError: trailing token "moin"` steht. Realisiert über das bestehende `NBuild` (ADR 0010).
9. **Ein Kernbefehl bleibt in Operandenposition unzulässig.** `_exec _read PRS _word …` ist
   weiterhin ein Fehler. Operandenschlüsselwörter (`_get`/`_int`/`_float`/`_bind`/`_word`) sind
   eine geschlossene Kategorie — Keyword plus genau ein Token —, keine allgemeine Verschachtelung.

## Components

### `lib/lex.ml`

- `core_arity`: `_delete`→`_del`, `_whilenz`→`_whilenot0`, `_whilelz`→`_whileneg` (P3).
- `is_operand_kw`: `_nt`→`_bind`, `_t`→`_word` (P3). `_word` ist damit **bereits** in der
  keyword+1-Buchhaltung — was P4 ergänzt, ist die Auflösung in `parse_core`, nicht die Zählung.
- Der Kommentar über `core_arity` nennt die Meta-Heads namentlich — mitziehen.
- `_whilenot0` ist der erste Kernname mit einer Ziffer. Lexikalisch folgenlos: `classify_chunk`
  liest das *erste* Zeichen (§1.3), und das ist `_`. Kein Codepfad ändert sich; ein Unit-Test,
  der das festhält, ist billiger als die Frage beim nächsten Mal erneut zu klären.

### `lib/types.ml`

- `Term` (Wertkonstruktor) und `TTerm` (Slot-Typ) entfallen (P2). Die Match-Erschöpfung im
  Projekt ist bewusst wildcard-frei — der Compiler zeigt jede Stelle; genau darauf verlassen.
- Neue `arg`-Variante für P4, analog `ACast` (ADR 0042):
  `AWord of string` — `_word <token>` in Kern-Operandenposition.

### `lib/parse.ml`

- P4: Arm in `parse_core` für `TWord "_word"` → `AWord tok`, Form exakt wie der `_get`-Arm
  (Keyword plus ein Token, sonst `ParseError`). **Heute fehlt dieser Arm für `_t` komplett** —
  `_store X _t foo` parst als zwei `AName` und scheitert an der Arität. Das ist der eigentliche
  Fix, nicht nur eine Umbenennung.
- P4: nud für `_word`, der einen String-Literal-Knoten über `NBuild` baut.
- Prüfen, ob `_word` aus dem `UMeta`-Routing ausgenommen werden muss (ADR 0056 vermutet das).
  Nach heutigem Stand ist das **wahrscheinlich gegenstandslos**: `has_meta_block`
  ([parse.ml:261](../../lib/parse.ml#L261)) prüft nur `_macro`/`_pattern`, und `x = _word moin`
  beginnt nicht mit einem Meta-Head, geht also ohnehin nach `UExpr`. Verifizieren statt
  annehmen — und wenn es gegenstandslos ist, im Docs-Schritt als Korrektur zu 0056 notieren.
- P3: `opcode_of`, `is_meta_head` und alle Namensliterale.

### `lib/build.ml`, `lib/eval.ml`, `lib/oracle.ml`

- P2: jede `Term`/`TTerm`-Stelle — Meta-Cursor, Bind-Guard, Rule-Head-Index, `_opt`/`_rep`-
  Strukturprüfungen, Match, Serialisierung. 40 Treffer über fünf Module plus Tests.
- P3: `oracle.ml` ist die Quelle jedes `out.dict`/`out.parse` — hier entsteht der Korpus-Diff.
- P4: `arg_value (AWord w)` → `Types.seq_of_string w`; `arg_target (AWord _)` → `RunError`
  (ein Store-Ziel kann kein Literal sein, wie `ALit`); Drucker in `oracle.ml`.
- P4: `_exec` matcht seine Operanden **selbst** ([eval.ml:359](../../lib/eval.ml#L359)) statt
  über `arg_value` zu gehen — es braucht keinen `AWord`-Arm, aber die Stelle ist beim Lesen
  irreführend, also im Zweifel einen Fehlerfall statt eines stillen Durchfalls.

### `bin/main.ml`

- `--prelude` und `take_prelude` entfallen; `usage` schrumpft (P1).
- `run_repl` verliert seinen Prelude-Parameter (Regel 3).
- `run_corpus`/`run_case`: der `+prelude`-Marker heißt `+proscript`, die Quelle ist fest
  `examples/proscript.prs`. Der Runner liest sie **vor** dem `Sys.chdir` in den Fallordner
  (Spec 1 hat diese Reihenfolge etabliert — nicht umsortieren).
- Der `src`-Name für den Strom: `<prelude>` → `<proscript>`. Er taucht in Fehlermeldungen auf.

### `test/`

- `test/dune`: `(deps ../prelude/prelude.prs)` → `../examples/proscript.prs` (P1).
- `test_protos.ml:1423`: der harte Pfad `"../prelude/prelude.prs"` (P1).
- Die Mini-Preludes im Test (`mini_prelude`, `opt_prelude`, `rep_prelude`, `comma_prelude`,
  `defer_prelude`, `inline_prelude`, `quote_prelude`) sind Protos-Quelltext und brauchen den
  Rename (P3). `defer_prelude` wird zusätzlich für eine Zeilennummer *gezählt*
  ([test_protos.ml:1096](../../test/test_protos.ml#L1096)) — Zeilenzahl nicht verändern.

### `examples/`

- `proscript.prs` — Rename der Regelköpfe in P3 (`_expr`→`_rule`, `_nt`→`_bind`, `_t`→`_word`,
  `_delete`→`_del`, Schleifen). Achtung auf die Kommentare: `/* … */` ist eine Grammatikregel,
  einzeilig, nicht schachtelbar, und ein ziffernbeginnender Chunk im Kommentartext muss eine
  gültige Zahl sein.
- `helloworld.prs` — in P4 auf die Zielform:
  ```
  _read PRS _word examples/proscript.prs
  _exec PRS
  print " Hello, World! "
  ```

### `corpus/`

- P1: 30 × `git mv +prelude +proscript`, kein `out.*`-Diff.
- P3: jede `in.src`, die einen umbenannten Namen verwendet, plus `out.dict`/`out.parse` **aller**
  `+proscript`-Fälle.
- P4: ein neuer Fall für `_word` in Operandenposition und einer für den nud.

## Strategy

- **Test:** core · **e2e:** no
- **Smoke script:** —
- **Modules to test:** `lex.ml` (`_word` in `is_operand_kw`, `_whilenot0`s Ziffer),
  `parse.ml` (`_word` als Kern-Operand, `_word`-nud in Ausdrucksposition, alte Namen sind
  Fehler), `eval.ml` (`arg_value`/`arg_target` für `AWord`), `build.ml` (Bind-Guard ohne
  `TTerm`, Rule-Head-Index ohne `PTerm`-Sonderfall). Der Rename selbst bekommt **keine**
  eigenen Unit-Tests — dafür ist der Korpus da (ADR 0056: „der Korpus, nicht die Unit-Tests,
  ist hier das Netz").
- **Implementation — technique:** direct
- **Implementation — execution:** inline
- **e2e test case:** —

**Bless-Regel, bindend:** der Korpus wird **pro Package** geblesst, nie einmal am Ende. Vor jedem
Bless den Diff daraufhin prüfen, dass er genau eine Ursache hat — P1 gar keine, P2 nur den
Wertewechsel, P3 nur Namen, P4 nur die neuen Fälle. Ein Bless mit zwei Ursachen ist nicht
reviewbar und der Grund, warum diese Spec vier Packages hat statt einem.

## Implement packages

1. **ProScript zieht um** — Datei-, Pfad- und Markerumbenennung; `--prelude` raus; REPL nackt.
   Erwartetes Ergebnis: `dune test` grün **ohne** Bless.
   Files: `bin/main.ml`, `test/dune`, `test/test_protos.ml`, `corpus/*/+prelude`,
   `examples/proscript.prs`, `docs/examples.md`, `.gitignore` falls nötig.
2. **`Term` und `TTerm` verlassen das Wertemodell** — `_t` liefert einen String, Name unverändert.
   Files: `lib/types.ml`, `lib/build.ml`, `lib/eval.ml`, `lib/oracle.ml`, `lib/parse.ml`,
   `test/test_protos.ml`. Bless: nur der Wertewechsel.
3. **Der Rename-Pass in einem Zug** — neun Namen, Semantik unverändert.
   Files: `lib/lex.ml`, `lib/parse.ml`, `lib/build.ml`, `lib/eval.ml`, `lib/oracle.ml`,
   `examples/*.prs`, `corpus/*/in.src`, `test/test_protos.ml`. Bless: nur Namen.
4. **`_word` in Operanden- und Ausdrucksposition** — `AWord`, `parse_core`-Arm, nud;
   `helloworld.prs` auf zwei Zeilen.
   Files: `lib/types.ml`, `lib/parse.ml`, `lib/eval.ml`, `lib/oracle.ml`,
   `examples/helloworld.prs`, `corpus/` (neue Fälle), `test/test_protos.ml`.

## Acceptance criteria

- [ ] `examples/proscript.prs` und `docs/examples.md` existieren; `prelude/` und
      `docs/prelude.md` nicht mehr. Kein Vorkommen von „prelude" mehr als *Produktbegriff*
      (Variablennamen im Runner dürfen bleiben, wenn sie die Testinfrastruktur meinen).
- [ ] `protos --prelude P FILE` ist kein gültiger Aufruf mehr; `usage` nennt den Schalter nicht.
- [ ] `protos --repl` startet ohne Grammatik: `print " x "` scheitert, bis ProScript geladen ist.
- [ ] Korpusfälle mit `+proscript` laden ProScript wie zuvor; P1 erzeugt **null** `out.*`-Diff.
- [ ] `Term` und `TTerm` kommen in `lib/` nicht mehr vor; `dune build` ist ohne Wildcard-Arm grün.
- [ ] Ein Slot, der ein Terminal bindet, hält einen String — durch einen Unit-Test belegt.
- [ ] Alle neun Namen aus der Tabelle sind umbenannt; kein alter Name funktioniert noch.
- [ ] `_whilenot0` lexiert als ein Wort (Unit-Test).
- [ ] `_read PRS _word examples/proscript.prs` + `_exec PRS` lädt ProScript — als Korpusfall
      **und** als `examples/helloworld.prs`, das von der Repo-Wurzel aus läuft.
- [ ] `x = _word moin` bindet `"moin"` statt `ParseError: trailing token "moin"`.
- [ ] `_word` als Store-Ziel (`_store _word foo 1`) ist ein sauberer `RunError`, kein Absturz.
- [ ] `_exec _read PRS _word …` bleibt ein Fehler (Regel 9, negativ abgesichert).
- [ ] `dune test` grün: Unit-Suite und alle Korpusfälle, nach jedem Package einzeln.
- [ ] Der Korpus wurde vier Mal geblesst, nicht ein Mal — je ein Commit mit genau einer Ursache.

## Open questions

Keine offenen Fragen; drei Punkte gehören am Docs-Schritt als Entscheidung ins Ledger
(`docs/decisions.md`, nächste freie Nummer ist **0058** — vor dem Schreiben den Maximalwert
erneut prüfen, vorbelegte Nummern kollidieren gern):

- **0058 — ProScript ist ein Programm, kein Interpreterbestandteil.** `--prelude` entfällt, die
  REPL startet nackt, der Korpus-Runner behält einen **temporär verdrahteten** Pfad. Dazu ein
  BACKLOG-Eintrag, der die Verdrahtung an den geplanten Korpus-Umbau hängt.
- **0059 — `_word` ist ein Operandenschlüsselwort; Kernops bleiben unverschachtelbar.**
  Status `accepted` für die erste Hälfte, mit der verworfenen Alternative (`ACore`) und ihrer
  Begründung im Consequences-Teil: rekursive Aritätsbuchhaltung in der Segmentierung gegen eine
  gesparte Zeile.
- **Korrektur zu 0056**, falls sich beim Bauen bestätigt, dass die dort vermutete
  `has_meta_block`-Ausnahme gegenstandslos ist — als eigener Eintrag, nicht als Edit an 0056
  (append-only).
