# Decisions — sprint unit-boundaries

<!-- CONTRACT (binding):
  - The reasoning behind every decision this sprint SETTLED — the detail behind the
    one-liners in `docs/decisions.md`. One `##` section each, ~15 lines, newest at the bottom.
  - Exists only where the project has `docs/decisions.md`; NNNN comes from that index.
  - WRITTEN LIVE: whoever settles a decision appends its section here and its index line there
    in the same move, so the rest of the sprint stops re-litigating it. Writers: `open-sprint`
    · `maintain-docs` · `close-sprint` (only what's still missing).
  - A `decision` ticket dissolves once its section stands here. Decisions settled *without* a
    ticket (in a plan, a spec, a run) get a section too — this file is their home as well.
  - Frozen with the sprint. To overturn one, decide again in the current sprint and mark the
    old index line `superseded by NNNN`.
-->

## 0079 — Die Unit-Grenze entsteht im Parser; EOL ist ein Default, kein Gesetz

- **Ticket:** `T-002` — offen seit ADR 0021, von ADR 0028 (`proposed`) als Folgesprint benannt

`T-002` fragte nicht *wie*, sondern *was eine Unit stattdessen beendet*. Drei Antworten standen
zur Wahl, und die Diskussion hat eine vierte gefunden, die alle drei überflüssig macht.

Der Befund: **der Parser findet die Grenze längst selbst.** Ein Pratt-Parse endet, wo `led_loop`
nichts mehr falten kann; `Lex.consume_to_eol` schneidet nur vorher ab. Es braucht also keinen
neuen Terminator, sondern nur das Weglassen des Schnitts — plus einen Default für den Fall, dass
der Parse an einer Zeilengrenze *vollständig* ist.

Gewählt: **EOL beendet eine Unit auf Body-Ebene und wird innerhalb eines Patterns oder Slots
übersprungen.** Das ist Pythons implizite Zeilenfortsetzung. Sie ist die einzige der Optionen,
die `foo` / `- 1` auf zwei Zeilen sicher als zwei Units behält und trotzdem mehrzeilige `{ … }`
erlaubt, und sie kostet **keine** neue Sprachfläche und keinen Prelude-Umbau.

Verworfen wurde die reine Form („EOL ist Whitespace, `;` ist Pflicht"): sie hätte die Grenze
vollständig der Grammatik gegeben, aber um den Preis von ~1000 Zeilen `.prs`/`.src`-Churn und
eines neuen Pflicht-Trenners. Sie bleibt als *Konfiguration* erreichbar, sobald `_bindbody`
(ADR 0080, P4) die Body-Ebene strukturell macht — bis dahin schliesst EOL auf Body-Ebene hart,
weil `_binddefer` in `{ … }` auf demselben `Grammar.loosest` parst wie der Treiber und `led_loop`
die beiden deshalb nicht unterscheiden kann.

**Folge:** `Lex.next_unit`, `consume_to_eol`, `segment`, `cursor` entfallen; der Parser bekommt
`parse_unit` und teilt ihn mit `Eval.ensure_body`, sodass Top-Level und Makro-Rumpf denselben
Leser haben. `TNL` überlebt als Token (ADR 0005 bleibt gültig), verliert aber seine Sonderrolle.

## 0080 — Blockdelimiter bleiben grammatikgetrieben; `_delim` wird nicht gebaut

- **Ticket:** `T-001` — die Mechanismusfrage, die ADR 0020 (Limit iii) und ADR 0028 offenliessen

`T-001` bot drei Mechanismen an: `_delim OPEN CLOSE` als Meta-Kopf, Ableitung aus der Grammatik,
oder parsergetriebene Fortsetzung. **Keiner wird gebaut.** Mit ADR 0079 fällt mehrzeiliges
`{ … }` von selbst ab: `{ }` wird schon heute vom echten Parser über Präzedenz gefunden, nur der
EOL-Schnitt kam ihm zuvor.

Damit wird `T-001`s Prämisse *falsch* statt ungelöst. `is_block_opener` und `skip_block`
verschwinden; übrig bleibt `is_end_opener` für `_macro`/`_pattern`/`_opt`/`_rep`/`_quote` — das
ist keine Delimiter-Tabelle, sondern die reservierte Wortmenge des Kerns, und die darf
lexikalisch sein.

Der Preis, den wir bewusst zahlen: ein `{ … }`-Body wird weiterhin **eager** geparst, weil sein
Ende nur durch Parsen zu finden ist. Daraus folgt das Gesetz, das dieser Sprint ausspricht:
**ein Body, den man parsen muss, um sein Ende zu finden, hat eine eingefrorene Grammatik.**
`_macro … _end` ist davon ausgenommen, weil es rein lexikalisch gefangen wird — deshalb darf dort
ein `_rule` stehen, das für die nächste Unit desselben Rumpfes gilt, und in einem `{ … }` nicht.

P4 (`_bindbody`) hebt die Asymmetrie auf, indem `{ … }` einen echten Body-Leser bekommt. Ob es in
diesem Sprint gefahren wird, ist der Ausstiegspunkt und bewusst offen gelassen.

## 0081 — Das Newline-Terminal ist `"\n"`, geschrieben als Dict-Default `EOL`

- **Ticket:** `T-002` — Teilentscheidung, im Brainstorming vom User eingebracht

Erste Fassung war ein eingebauter Nud `_eol` in der Klasse von `_word`/`_end`, mit `EOL` als
verbotenem Bezeichner. Verworfen zugunsten eines **Dict-Defaults** `EOL = "\n"` neben
`NIL`/`NIL_KEY` (konzept §9.1), aus drei Gründen:

- **Kein Code im Pattern-Pfad.** `eval_pattern_elems` wertet jedes Element über `value_of` aus —
  ein bares Key derefiert also bereits auf seinen Dict-Wert — und `pelem_of_value` macht aus
  `VSeq (TChar, …)` schon heute ein `PTerm`. Beide Zeilen existieren.
- **Konstruktiv kollisionsfrei.** Der Head heisst `"\n"`, nicht `"EOL"`. `tokenize` trennt Chunks
  an `' '`/`'\t'`/`'\r'`/`'\n'`, also kann kein Chunk je ein Newline enthalten: `PTerm "\n"` ist
  nur vom Zeilenumbruch matchbar. `EOL` ist bloss die Schreibweise. Ein reservierter Name wäre
  eine Konvention gewesen, das hier ist eine Eigenschaft.
- **Konsistent mit ADR 0056** — ein Terminal *ist* ein String. `_eol` hätte eine Ausnahme gemacht,
  und die Frage aufgeworfen, was der Nud in Ausdrucksposition bedeutet. So gibt es dort nichts zu
  entwerfen: `EOL` ist überall ein gewöhnlicher String (`_print EOL`, `_append S EOL`, nach
  `T-019` auch `" a " + EOL + " b "`).

Überschreibbar wie `NIL`, und das ist unschädlich: installierte Regeln halten ihr `PTerm "\n"`
eingefroren, ein späteres `EOL = …` ändert nur danach geschriebene Patterns.

## 0082 — `_unit` markiert eine Regel als Statement: Wrapper um den Pattern-Wert, nicht Kopf-Variante

- **Ticket:** `T-002` — Teilentscheidung

Eine Regel muss sagen können „ich bin ein Statement": ich beende eine Unit **und** ich darf eine
beginnen. Die zweite Hälfte ist das, was einen Kommentar ohne `;` direkt hinter ein Statement
stellt — die Unit-Level-Policy erlaubt eine Restposition genau dann, wenn dort eine markierte
Nud-Regel eröffnet, während `print X Y` ein lokaler Fehler bleibt statt still in zwei Units zu
zerfallen.

Drei Ablagen standen zur Wahl:

- **Kopf-Variante** (`_unitrule`/`_unitruleright`) — verworfen: `right` und `unit` sind
  orthogonal (die Statement-Regel ist beides), also entsteht das Kreuzprodukt, und beim nächsten
  orthogonalen Bit acht Köpfe.
- **Pattern-Element** (`PUnit`) — verworfen: ein pelem, der nichts matcht und nichts bindet, ist
  eine Direktive in einer Liste, deren einziger Zweck Matching ist; in `_opt`/`_rep` wäre „hier
  endet die Unit" ausserdem unentscheidbar.
- **Wrapper um den Pattern-Wert** — gewählt. `_unit <pattern>` ist ein unärer Nud, komponiert
  deshalb mit `_pattern` *und* `_quote` (was die quote-geführte Kommentarregel braucht), und die
  Markierung reist auf dem `Pat`-Wert zu `install_rule`.

Die Ablage am Pattern ist nicht willkürlich: `install_rule` liest Rolle und Head schon heute aus
`pattern[0]` ab — das Dispatch-Verhalten einer Regel wird ohnehin am Pattern abgelesen, und
„unit-level" ist eine Eigenschaft mehr in derselben Reihe. **Guard:** ein markiertes `Pat`, das
in ein anderes Pattern gespliced wird, ist sinnlos und wird von `pelem_of_value` laut abgelehnt.

## 0083 — Am Zeilenumbruch entscheiden drei Anwärter, in fester Reihenfolge

- **Ticket:** `T-002` — fiel bei der Umsetzung von P2, nicht im Brainstorming

ADR 0079 stellte den Default auf „offen ⇒ überspringen, nichts offen ⇒ Schluss". P2 legte offen, dass
„offen" an einem Umbruch **mehrdeutig** ist, sobald eine EOL-Led-Regel existiert: dieselbe Stelle kann eine
Fortsetzung sein (`( 1` / Umbruch / `+ 2 )`), blosses Layout vor dem erwarteten Terminal
(`if X > 3` / Umbruch / `then …`), oder eine Statement-Grenze (`print 1` / Umbruch / `print 2`). Die erste
Fassung fragte nur die EOL-Regel und zerlegte damit jeden mehrzeiligen Klammerausdruck.

Gewählt ist eine Reihenfolge statt einer Präzedenz-Konstruktion, weil die drei Fälle nicht auf einer Skala
liegen:

1. **Fortsetzung** — die nächste Zeile beginnt mit einem Operator, der auf diesem `min_prec` bindet. Dann
   war der Ausdruck nie fertig, und kein Trenner darf dazwischen. (Scala und Kotlin entscheiden dieselbe
   Frage genauso; JavaScripts ASI ist das Spiegelbild und gilt als der schlechtere Handel.)
2. **Das erwartete Terminal** — dort steht das Terminal, auf das das innerste umschliessende Pattern
   wartet. Der Umbruch gehört dann keinem von beiden.
3. **Die EOL-Regel** — erst jetzt darf eine installierte Led-Regel auf dem Newline-Head greifen.

Und die vierte Möglichkeit ist die eigentliche Korrektur: **ein Umbruch, den keiner brauchen kann, bleibt
liegen.** Die P1-Fassung konsumierte ihn, sobald *irgendein* Pattern noch offen war — auch wenn das offene
Pattern zwei Ebenen weiter aussen sass. `print 1` / Umbruch / `print 2` innerhalb eines `{ … }` verlor so
seine Grenze an `print`s eigenen Operanden-Slot.

Der Preis, offen benannt: „innerhalb eines Konstrukts" ist bis `_bindbody` (ADR 0080, P4) das Feinste, was
der Parser unterscheiden kann. Deshalb liest `foo` / Umbruch / `- 1` auf Top-Level als zwei Units, in einem
Block aber als eine Subtraktion — `-` ist im Prelude beides. Die Asymmetrie ist die von ADR 0079 bereits
angekündigte, hier nur an einer konkreten Stelle sichtbar.

## 0084 — Ein Quote konsumiert einen schliessenden Zeilenumbruch nicht

- **Ticket:** `T-008` — fiel bei der Umsetzung von P3

`quote_literal` verbraucht sein Schluss-Delimiter, seit es `_quote` gibt: bei `" … "` ist das richtig, das
Anführungszeichen gehört zum Literal und sonst nirgendwohin. Mit ADR 0081 kann `EOL` das Schluss-Delimiter
sein — und dann ist es falsch. Der Zeilenkommentar `_quote _word // _bind C EOL _end` schluckte den Umbruch
und damit die Unit-Grenze; das erste Token der Folgezeile stand danach als Trailing-Token hinter einem
fertigen Ausdruck.

Entschieden: **ein Newline wird nie konsumiert, auch nicht als Schluss-Delimiter.** Ein Umbruch ist eine
Grenze, kein Zeichen, das der Text besitzt — dieselbe Regel, die ADR 0083 in `led_loop` formuliert („was
keiner brauchen kann, bleibt liegen"), hier an der zweiten Stelle, die Terminals konsumiert.

Verworfen: die Unit-Level-Policy so aufweichen, dass ein Restposten *nach* einem Zeilenwechsel generell
erlaubt ist. Das hätte `print X` / Umbruch / `Y` klaglos akzeptiert und die Policy um genau die Schärfe
gebracht, für die sie da ist. Verworfen ebenso ein Sonderfall nur für den Kommentar: `_quote` weiss nicht,
wozu seine Regel dient, und soll es nicht wissen.

Der Inhalt ändert sich dadurch nicht — er wird aus `sep ^ raw` der *inneren* Tokens plus dem `sep` des
Schluss-Delimiters gebaut, und der Umbruch selbst gehörte nie dazu.

## 0085 — `_bindbody`: ein Slot, dessen Ausdehnung Units sind, nicht Präzedenz

- **Ticket:** `T-001` — Paket P4, der Ausstiegspunkt des Sprints, vom User gezogen

ADR 0079 nahm die Unit-Grenze aus dem Lexer, konnte aber „ich stehe auf Body-Ebene" nicht
ausdrücken: ein `{ … }`-Rumpf war ein `_binddefer`-Slot und parste auf demselben `min_prec`, mit
dem der Treiber eine Top-Level-Unit anfängt. ADR 0083 musste sich deshalb mit „irgendein Pattern
wartet noch auf ein Terminal" behelfen — nah genug für P2, aber messbar falsch an zwei Stellen:
ein Kommentar durfte im Block nicht hinter einem Statement stehen, und `- 1` auf eigener Zeile las
sich dort als Subtraktion statt als eigene Unit.

Gewählt: ein **dritter Bind-Modus**. `_bind*` hatte bisher zwei Lesarten — eine Präzedenzfrage
(`Plain`) und dieselbe Präzedenzfrage mit weggeworfenem Ergebnis (`Defer`). `Body` ist die erste,
die *keine* ist: der Slot liest Units, bis das Terminal kommt, das im Pattern hinter ihm steht.
Deshalb wird aus `slot.defer : bool` ein `slot.mode : bindmode`, statt ein zweites Flag danebenzu­
setzen — die drei schliessen einander aus, und ein `bool * bool` hätte einen vierten, sinnlosen
Zustand.

Die tragende Änderung ist aber `pstate.body_floor`. `pending` beantwortete zwei Fragen auf einem
Stack: *welches* Terminal eine umschliessende Regel erwartet (für das `_opt`-Gate,
spec_follow-gate.md P1b) und *ob über dieser Unit überhaupt etwas offen ist* (für den EOL-Default).
Ein Body braucht die erste Antwort und darf die zweite nicht geben. `body_floor` merkt sich die
Tiefe von `pending` beim Beginn der Unit; „nichts offen" heisst jetzt „`pending` nicht tiefer als
der Floor". Verworfen wurde, `pending` im Body einfach zu leeren — das kostete genau die
FOLLOW-Vererbung, die `corpus/follow-gate-slot` festhält.

**Folge:** `parse_unit` ist `body_unit` ohne Stop — Frame 0 und ein Blockrumpf sind buchstäblich
derselbe Leser. Die EOL-Trennerregel fällt aus dem Prelude, sie war der Behelf aus P2.
**Nicht** gefallen ist ADR 0080: der Extent-Scan parst, evaluiert aber nicht, also kann die
Grammatik innerhalb eines Rumpfes weiterhin nicht wachsen. Die Tür ist offen, durchgegangen wird
nicht — `T-004` bleibt ein eigener Sprint.


## 0086 — `_unit` heisst Statement, und ein Statement ist kein Operand

- **Ticket:** keiner — Bugfix beim Durchgehen der Beispiele auf die neue Syntax

ADR 0082 gab `_unit` genau eine Hälfte: eine Restposition nach einem fertigen Parse ist legal,
wo eine markierte Nud-Regel eröffnet. Die andere fehlte. `led_loop` faltete ein fertiges
Statement weiter in den nächsten Operator, die Marke hielt also nur, solange zufällig kein Led
folgte. `examples/brainfck.prs` fiel darüber: `> + .` las sich als `nil + …` statt als drei
Befehle.

Die Kollision BF×ProScript hat den Fehler sichtbar gemacht, ist aber nicht seine Ursache — die
Marke ist auch in einer einzigen Grammatik nur halb eingelöst. Entschieden: eine `_unit`-markierte
Nud-Regel betritt `led_loop` nicht. Ein Statement ist weder Fortsetzung noch Operand, und das ist
genau, was die Marke behauptet.

Was das **nicht** tut: eine Restposition legal machen, an der keine markierte Regel eröffnet.
`/* Notiz */ - 1` war vorher `nil - 1` (RunError) und ist jetzt ein ParseError auf `-`. Aus einer
falschen Lesart wird eine ehrliche Diagnose, kein gültiges Programm — die Unit-Level-Policy aus
0082 bleibt unangetastet.

Umsetzung: `pstate.unit_head`, gesetzt von `nud` beim Verlassen, gelesen und gelöscht von `parse`.
Ein Slot-Parse innerhalb der Regel löscht es, bevor die umschliessende Regel ihr eigenes setzt —
das Feld beschreibt darum immer den innersten fertigen Nud. Verworfen wurde ein Vorab-`peek` in
`parse`: der Nud überspringt selbst noch Zeilenumbrüche, ein Blick davor sieht den falschen Kopf.

## 0087 — Eine wertlose Unit überschreibt das Ergebnisregister nicht

- **Ticket:** keiner — derselbe Bugfix

ADR 0073 nahm die Nil-Sonderregel aus `run` heraus, mit der richtigen Begründung: sie war ein
Schutz für `_store`/`_del`, und nach 0072 liefern die einen Wert. Was 0073 nicht kennen konnte,
ist P4: seit `_bindbody` segmentiert ein Rumpf wie das Top-Level, ein nachgestellter Kommentar
ist dort also eine eigene Unit — und eine, die nichts liefert. Damit beantwortete ein Kommentar
die Frage „was liefert dieses Makro?".

Der Fehler lag still in der Prelude selbst: `AND_M`/`OR_M` enden auf
`RES = not not run OPD   // kanonisieren`, der Zweig lieferte darum nil (`IFRES : nil` in 35
Corpus-Dicts). Tödlich wurde es erst in `FOR_M`/`UNTIL_M`, deren letzte Zeile ebenso einen
Kommentar trägt — `examples/bubblesort.prs` bekam von `until` eine Nil statt einer Sequenz.

Entschieden: der Rumpf nimmt die letzte Unit, die einen Wert *hat* — dieselbe Regel, die
`drive_frame0` seit jeher fährt. Das ist kein Rückschritt hinter 0073, sondern dessen
Neubegründung: der Skip ist nicht mehr ein Schild für Effekt-Ops, sondern die Regel, die eine
wertlose Unit überall stehen lässt. Und sie schliesst die letzte Asymmetrie zwischen Frame 0 und
Rumpf, die P4 fürs Parsen schon beseitigt hatte.

Verworfen: die Beispiele umschreiben (der Fallstrick bliebe, still und in jedem `{ }`) und ein
eigener „kein Wert"-Zustand neben Nil (eine neue Wertsorte für einen Kommentar).
