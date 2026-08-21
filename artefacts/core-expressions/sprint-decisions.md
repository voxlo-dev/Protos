# Decisions — sprint core-expressions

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

## 0071 — Die Kategorie-Trennung fällt: ein Kern-Op ist ein Ausdruck

- **Ticket:** `T-003` — die Frage stand seit ADR 0012 offen, ADR 0023 hat sie 2026-07-26 neu
  gestellt und auf zwei Routen zugespitzt

ADR 0023 liess zwei Wege offen: **(a)** über `T-001` einen mehrzeiligen `{ … }`-Block einführen,
der Units halten kann, und damit die halbe Lücke schliessen, ohne die Kategorien anzurühren; oder
**(b)** die Kategoriegrenze einreissen — `nud` fällt bei einem Kern-Op-Kopf auf `parse_core`
zurück, und `node` bekommt eine `NCore`-Form. Der Backlog hielt beide für gleich gültig und die
Entscheidung für an `T-001` gekettet.

Gewählt ist **(b)**, und in einer schärferen Form als ADR 0023 sie beschrieb: nicht ein
Rückfall von `nud` auf `parse_core`, sondern die Abschaffung von `parse_core`. Der Grund ist ein
Befund, den ADR 0023 noch nicht haben konnte, weil ADR 0065 danach kam: **`arg` ist ein Duplikat
von `node` + `coerce`.** `AName k` in Wertposition ist `coerce TNil (Key k)`, in Targetposition
`coerce TKey (Key k)`; `ACast` ist ein Nud, `AWord` ist der Nud, den `parse.ml` bereits hat,
`AMacro` ist `NBuild`. Liefert `_get X` einen Key statt eines doppelt dereferenzierten Werts,
fallen beide Positionen ohne Zutun richtig heraus. Die zweite Operanden-Auflösung
(`arg_value`/`arg_target`) existiert also nur, weil es eine zweite Kategorie gibt — nicht
umgekehrt. Eine `NCore`-Form wäre die Konservierung genau dieser Redundanz gewesen.

Konsequenzen: `UCore`, `coreop`, `arg` und `parse_core` fallen; `Lex.core_arity`, `consume_arg`,
`is_operand_kw` und `is_block_opener` fallen aus der Segmentierung, womit eine Unit-Grenze
nichts mehr über Aritäten wissen muss. `_input` wird nullstellig. `T-001` und `T-002` bleiben
offen — `_end`-Balancierung und `consume_to_eol` sind unberührt, mehrzeiliges `{ … }` gibt es
danach immer noch nicht. Der Knoten aus ADR 0023/0028 schrumpft von vier Tickets auf zwei,
statt aufzugehen.

## 0072 — Kein Kern-Op schreibt implizit zurück; ein Effekt wird geschrieben

- **Ticket:** `T-027`

konzept §6.1 verlangt, dass jeder Kern-Op sein Ergebnis in das Target seines ersten Operanden
schreibt. Die Regel war keine Designwahl, sondern eine Notwendigkeit: eine Unit liefert nichts
weiter, also musste das Ergebnis irgendwo landen, und die ACC/OP-Idiomatik der Prelude ist
darauf gebaut. Mit ADR 0071 hat ein Kern-Op einen Ort für sein Ergebnis, und die Notwendigkeit
verfällt.

Was bleibt, ist der Preis der Regel, und `T-015` hat ihn dokumentiert: `_len s` ersetzt `s`
durch seine Länge. Die Prelude merkt es nie, weil `lengthof` und `[ ]` vorher in ein TEMP
kopieren — die Zerstörung ist von der Oberfläche aus unsichtbar und trifft ausschliesslich den,
der den Kern von Hand schreibt. Das ist die schlechteste Sorte von Fehler: unsichtbar für die
Testfläche, die es gibt, und sicher für die, die es nicht gibt.

Entschieden: die *Rechner* (`_add` … `_xor`, `_len`, `_nth`, `_typeof`, `_input`, `_read`)
liefern nur noch. Die *Effekt-Ops*, deren Zweck der Effekt ist (`_store`, `_del`, `_setnth`,
`_append`, `_write`, `_print`), behalten ihn und liefern zusätzlich einen Wert. Die Alternative
— nur `_len`/`_nth` entschärfen — wurde verworfen, weil sie aus einer Regel einen Sonderfall
macht: §6.1 gälte dann für sieben Ops und für zwei nicht, ohne dass die Grenze irgendwo
begründbar wäre.

Nicht berührt: ADR 0037 (Wertsemantik mit Structure Sharing). Die Frage war nie, *was* ein Op
konstruiert, sondern ob er es zusätzlich zurückschreibt.

Konsequenz, bewusst akzeptiert: die Schichten 3–7 der Prelude brechen **stumm** — `ACC - OP` in
`EQ_M` rechnet weiter fehlerfrei, das Ergebnis landet nur nirgends. Deshalb steht `T-028`
eigenständig auf dem Board und nicht als Nacharbeit in diesem Ticket.

## 0073 — Ein Makro liefert den Wert seiner letzten Unit

- **Ticket:** none, settled in the sprint planning

`eval.ml`s `run` hält heute fest: `if not (is_nil v) then f.result <- v` — der letzte
*nicht-nil*-Wert gewinnt. Diese Regel ist kein Sprachmerkmal, sie ist eine Schutzmassnahme: sie
existiert, damit `_store` und `_del` das Ergebnisregister nicht klobbern. Nach ADR 0072 liefern
diese Ops einen Wert, und der Schutz greift ins Leere.

Entschieden: die letzte Unit eines Rumpfes bestimmt sein Ergebnis, ohne Nil-Sonderregel. Der
Preis ist der grössere: potenziell ändert sich das Ergebnis *jedes* Makros, weil jedes bisher
eine zufällige letzte Zeile haben durfte. Die Alternative — Effekt-Ops liefern weiter `nil` —
hätte den Diff kleiner gehalten und widerspricht der eigenen Signaturliste des Users
(`_store <key> <value> : value`); sie wurde verworfen, weil sie die Frage „was liefert dieses
Makro?" wieder von der letzten Zeile auf eine Suche rückwärts durch den Rumpf verschiebt.

Konsequenz: die „bare `VAL` = Ergebnis"-Konvention aus `ASSIGN_M` wird überflüssig, und jedes
Makro der Prelude braucht eine bewusst gewählte letzte Zeile. Das fällt mit `T-028` zusammen an.

## 0074 — Inline und benannt sind dasselbe: die Meta-Ebene ist die Ausdrucks-Ebene

- **Ticket:** `T-026`

Der Interpreter hat zwei Leser für einen Tokenstrom: den Pratt-Parser und `build.ml`s eigenen
Cursor, der die Grammatik nicht kennt. Die Doppelung kostet Sprachsubstanz, nicht nur Zeilen —
ein `" foo "` im Pattern ist unschreibbar (`T-007`), und ein `_rule` kann seinen Makro-Operanden
nicht als `{ … }` schreiben, weil beides Grammatik-Regeln sind. Deshalb steht vor jeder Regel in
`brainfck.prs` eine benannte Zwischenstufe.

Entschieden: `_macro`, `_pattern`, `_opt`, `_rep`, `_quote`, `_collect`, die `_bind*`-Familie,
`_rule` und `_ruleright` werden Nuds. `Build.eval_build`, der Meta-Cursor, `UMeta`,
`has_meta_block` und `is_assign_bootstrap` fallen. `PTerm` wird zum String-Element.

**Verhältnis zu ADR 0010.** Danach sind ein inline geschriebenes und ein benanntes Makro
derselbe Pfad: `NBuild`, gebaut bei der ersten Auswertung, memoisiert, mit der Grammatik der
Parse-Stelle als `cap` (ADR 0031). ADR 0010 wird damit **verallgemeinert, nicht gestürzt** — die
dort als „deliberate §4.1 deviation" bezeichnete Ausnahme hört auf, eine Ausnahme zu sein, weil
sie der einzige Weg wird. Die §4.1-Invariante (ein Parse ist rein) bleibt intakt: gebaut wird
bei der Auswertung, nicht beim Parsen.

Was erhalten bleiben *muss*, weil der Bootstrap sonst nicht trägt: `_word` bleibt literal
(ADR 0056) — ein Token, ohne Deref, denn `_read PRS _word examples/proscript.prs` läuft mit
leerer Grammatik. `_bind*` nimmt immer einen Key; die Sorte nennt das Keyword (ADR 0065).
`_ruleright` überlebt als eigene Form. Die statischen Pattern-Prüfungen `check_follow` und
`check_dst_sorts` laufen künftig bei der Auswertung von `_pattern`.

Konsequenz für `T-004`: es gibt danach *eine* Konstruktionsstelle für Makros statt zwei, also
auch nur eine, an der ein gv-versionierter Body-Cache einzubauen wäre. Der `cap`-Freeze und der
unbedingte Cache bleiben trotzdem stehen — `T-004` wird billiger, nicht erledigt. Zweite
Konsequenz: ein `_pattern` ist auswertbar, Grammatik wird zur Laufzeit konstruierbar, was `T-006`
(`_unpack`) näher rückt, ohne es zu entscheiden. Dritte: die BuildError-Population wandert
grossteils nach RunError, die §10-Taxonomie bleibt vierklassig, aber etliche `corpus/*/out.error`
wechseln die Klasse.

## 0075 — Ein nebeneinandergestellter Operand ist ein Atom

- **Ticket:** `T-025`

Sobald ein Kern-Op ein Ausdruck ist (ADR 0071), stehen `A` und `B` in `_add A B` ohne
Trennterminal nebeneinander, und allein die Präzedenz entscheidet, wo der erste endet. Dieselbe
Frage stellen `_pattern`-Elemente und `_rule`-Argumente. Zu klären war eine Zahl, ein Satz, und
ob es derselbe Begriff ist wie `Grammar.slot_prec`.

Vorweg die Entwarnung, die die Frage kleiner macht, als sie aussieht: **Verschachtelung ist
gratis.** `parse` betritt ein Nud unabhängig von `min_prec`, also parsen `_store K _add A B` und
`_len s + 1` in *jeder* Variante korrekt. Offen ist allein die Weite eines *einzelnen* Operanden.

Ein hypothetisches `P` müsste `72 ≤ P < 92` erfüllen: unten, damit `_add A + B C` nicht `A + B`
als ersten Operanden frisst; oben, damit `_append ARR [ CUR ] 0` noch parst. Der Unterschied
zwischen dem strengsten zulässigen Wert und `tightest` ist damit exakt das Band 72–91, und darin
liegen nur `[ ]` (92, knapp darüber) und postfix `++`/`--` (91). Die Frage ist also gar keine
Zahlenwahl, sondern ein Ja/Nein: **darf ein Operand einen Zugriffs- oder Postfix-Operator
mitschlucken?**

Entschieden: **nein** — ein juxtaponierter Operand parst beim `tightest` ceiling, genau ein
Nud-Atom. Drei Gründe. Erstens existiert das Gesetz bereits geschrieben: konzept §3 sagt für das
slot-geführte `_rep`-Element (ADR 0069) genau das, samt Begründung — *„Die Regel-Präzedenz
beschreibt, wie die Regel in ihrem Kontext bindet, und sagt über die Weite ihres Inneren nichts
aus."* Ein Kern-Op-Operand ist derselbe Fall; das Gesetz wird verallgemeinert, nicht erfunden.
Zweitens sind 72 und 92 keine Sprachkonstanten, sondern Zahlen, die `proscript.prs` zur Laufzeit
per `_rule` wählt: sie im Kern zu verdrahten schriebe die Präzedenz-Konvention *eines Programms*
in den Interpreter, gegen ADR 0058. Drittens braucht das Abnahmesignal des Sprints sie nicht —
bei `_rule 3 _pattern " + " _end { … }` sind alle drei Argumente nud-geführt (Zahlliteral,
`_pattern`-Nud, `{ }`-Nud), es läuft kein `led_loop` dazwischen.

Es bleibt bei **einer** Konstante, `Grammar.tightest`; ein zweiter Name für dieselbe Zahl wäre
eine Verschlechterung. `slot_prec` ist der *Slot-Eingang* in dieses Gesetz (`~atom:true`), nicht
das Gesetz — ein Operand ausserhalb eines Patterns hat keinen `rule`-Record und ruft
`parse st Grammar.tightest` direkt.

Preis, bewusst getragen: `_append ARR [ CUR ] 0` ist ab jetzt zu klammern
(`_append ARR ( ARR [ CUR ] ) 0`). Reiner Kern-Code komponiert weiterhin klammerfrei
(`_append ARR _nth ARR CUR 0`), weil Nud-Eintritt gratis ist. Verworfen wurde neben der
Kern-Konstante auch eine zur Laufzeit setzbare Operand-Präzedenz: sie machte die Weite eines
Operanden von der Grammatik-Version abhängig und damit dieselbe Quelle je nach Ladereihenfolge
verschieden lesbar.

## 0076 — Die Bootstrap-Zuweisung `KEY = <meta-block>` fällt

- **Ticket:** `T-026` (P1)

Vor ADR 0074 hatte ein Unit-Dispatch drei Fragen zu beantworten, bevor überhaupt geparst wurde:
ist der Kopf ein Meta-Kopf, trägt `_store`/`_del` einen Meta-Block, oder ist die Unit die
Bootstrap-Form `KEY = <meta-block>` — gültig **nur solange** `=` noch keine Grammatik-Regel ist
(`is_assign_bootstrap`, ADR 0011c). Diese dritte Frage brauchte einen zweiten Leser: sie fragte
die Grammatik, ob `=` schon installiert ist, und wich dem Pratt-Parser aus, solange die Antwort
"nein" lautete — genau die Umgehung, die P1 abschafft. Mit `Build.eval_build` fällt der einzige
Ausführungspfad, der diese Form je bediente.

Entschieden: die Bootstrap-Form fällt ersatzlos. Ein Name, der gebunden werden muss, bevor `=`
existiert, wird `_store NAME _macro … _end` geschrieben — exakt die Form, die
`examples/proscript.prs` an der einzigen Stelle, wo `=` selbst installiert wird (Zeile 10,
`_store ASSIGN_M _macro …`), schon immer benutzt hat. `KEY = <meta-block>` ohne installiertes
`=` wird ein gewöhnlicher ParseError: `KEY` parst als bare `NKey`, `led_loop` findet keine
Led-Regel für `=` (die Grammatik ist leer oder trägt `=` noch nicht) und bricht mit „trailing
token" ab — kein Sonderpfad drumherum.

**Elf `corpus/`-Quellen ohne `+proscript`-Marker** benutzten die sterbende Form, weil ihre
Mini-Präludien selbst kein `=` installieren: `depth-limit`, `grammar-capture`,
`list-expr-element`, `quote-literal`, `quote-reserved`, `quote-whitespace`, `recursion`,
`rep-adjacent-atom`, `rep-trailing`, `sequence-nests-in-itself`, `string-as-chars` — plus die
Test-Präludien in `test/test_protos.ml`. Jedes `X = _macro … _end` wird zu
`_store X _macro … _end`; die erwarteten `out.dict`/`out.trace` ändern sich dabei nicht, weil
beide Formen dasselbe binden.

**Fund während der Umsetzung, im Zug des Pakets behoben:** `examples/proscript.prs` selbst
braucht für die Bootstrap-Form keine Änderung (bestätigt: Zeile 10 schrieb bereits `_store
ASSIGN_M _macro`). Drei `_rule`-Zeilen (86, 88, 237) trugen jedoch einen nachgestellten
`/* … */`-Kommentar ohne ein voranstehendes `;` — eine Form, die nur lief, weil `_rule` bis P1
nachsichtig über `eval_build` dispatcht wurde, das nie prüfte, ob eine Unit vollständig konsumiert
war. Seit P1 ist eine `_rule`-Unit ein gewöhnlicher Ausdruck: `Parse.parse_expr` verlangt volle
Konsumption wie bei jeder anderen Unit, und genau das macht den nachgestellten Kommentar zum
ParseError — nicht ein Fehler dieses Pakets, sondern die Konsequenz, dass es jetzt nur noch einen
Leser gibt. `docs/proscript.md` (Abschnitt „Statement-Trenner `;`") dokumentiert dieselbe Lücke für
Core-Ops bereits seit `patterns-inline`, dort für `//`. Hier bleibt die Form `/* … */`, denn sie
ist ProScript-eigene Grammatik (installiert auf Zeile 1, nicht die Lexer-Form `//`) — die drei
Kommentare ziehen auf ihre eigene Zeile um, exakt das Muster, das T-003 für dieselbe Fehlerklasse
schon gesetzt hat (`84c8f88`/`f344b07`). Layout only, wie dort: gleiche Units, gleiche Semantik.
Davon betroffen war auch `corpus/word-selfload/out.dict` neu zu segnen — dieser Fall liest
`examples/proscript.prs` per `_read` und dumpt seinen Inhalt roh, also spiegelt der Diff exakt
die drei verschobenen Zeilen.

## 0077 — Ein Pattern-Element ist ein Ausdruck

- **Ticket:** `T-026` (P2), `T-007`

ADR 0074/0076 hat den zweiten Leser aus der UNIT-Ebene entfernt: `_macro`/`_pattern`/`_rule`
selbst sind seither Nuds. Was blieb, war der RUMPF eines `_pattern`/`_opt`/`_rep`/`_quote`-Blocks
— `Build.read_pelems` scannte ihn weiterhin token-fuer-token aus einem von `Parse.capture_build`
eingefrorenen Slice, ohne die Grammatik je zu befragen. Das war genau die Einschraenkung, die
ADR 0041 begruendete und ADR 0056 fortschrieb: ein blosses `"foo"` in einem Pattern ist unschreibbar,
weil der Pattern-Leser `"` nicht als Regel kennt — `PTerm` blieb deshalb bestehen, obwohl
ADR 0056 den Wert-Konstruktor `Term` schon abgeschafft hatte.

Entschieden: der Rumpf wird gelesen wie jeder andere Operand auch. `_pattern`/`_opt`/`_rep`/
`_quote` lesen jetzt eine variable Zahl von ELEMENT-Operanden, je einem Nud-Atom (ADR 0075) —
genau die Form, die `NCore` fuer core-op-operanden bereits hat. Gebaut wird bei der Auswertung:
jedes Element ist eine Value-Position (`value_of`, wie jeder andere Operand auch — ein blosser
Key dereferenziert), und ein Helfer `pelem_of_value` entscheidet anhand des WERTS, was das
Element bedeutet — ein String wird `PTerm`, ein `NT` wird `PSlot`, ein `Pat` SPLICED (seine
eigenen Pelems fliessen direkt in die umgebende Liste), alles andere ist ein `RunError` (eine
Wert-Nichtuebereinstimmung, keine Form-Verletzung eines bereits gebauten Patterns). Damit installiert
`_pattern " foo " _end` eine Regel mit Head "foo" (`T-007`): die installierte `"`-Regel liefert
einen String wie jeder andere Wertproduzent, und ein String-Element liest sich seither genau wie
`_word` es immer tat.

Die statischen Form-Pruefungen, die vorher waehrend des Token-Scans liefen (`_rep` braucht
mindestens einen Collect-Slot, ein blosses `_bind*` in `_rep` muss `_collect` sein, `_opt` in
`_rep` darf nur Terminals enthalten, kein verschachteltes `_rep`, kein `_quote` in `_opt`/`_rep`),
laufen jetzt in `eval_core`s eigenen `Opt`/`Rep`-Zweigen, ueber der bereits ausgewerteten
Pelem-Liste — mit denselben Fehlermeldungen, soweit sie nicht an ein konkretes Token gebunden
waren. Eine Ausnahme: die "`_bind* muss _collect sein`"-Meldung nannte frueher das tatsaechlich
gelesene Keyword; da zur Auswertungszeit nur noch `(typ, defer)` des Slots vorliegt, rekonstruiert
`bind_kw_of` das Keyword daraus (eine totale, aber praktisch nur ueber fuenf erreichbare Faelle
gehende Umkehrung von `Build.bind_kw_typ`) statt das Original-Token zu zitieren.

**Verhaeltnis zu ADR 0041/0056.** Beide begruenden ihre Entscheidung (u.a.) damit, dass der
Pattern-Rumpf vom Meta-Cursor gelesen wird und die Grammatik nie sieht — genau dieser Teil faellt
hier. Der Rest beider Entscheidungen steht: `_quote` bleibt eine grammatikgetriebene, nicht
lexikalische Konstruktion (0041), und `PTerm` bleibt als Pattern-Element bestehen, `_word` bleibt
sein Nud (0056) — nur sein PRODUZENT hat sich geaendert. `docs/decisions.md` markiert beide Zeilen
entsprechend, nicht pauschal.

Verworfen: `pelem_of_value`-Fehler als `BuildError` statt `RunError` zu fassen. Die Spec-Logik
(§ Behaviour delta 7 von `spec_meta-as-expressions.md`) unterscheidet scharf: eine Form-Verletzung
eines bereits assemblierten Patterns ist `BuildError` (Auswertungszeit einer bekannten Struktur),
ein Wert, der gar nicht als Element taugt, ist ein `RunError` — dieselbe Unterscheidung, die
`coerce` an jeder anderen Operanden-Position schon trifft.

## 0078 — `_read` behält sein Ziel; `_setnth`/`_append` spalten auf Oberflächen-Semantik

- **Ticket:** `T-028`

ADR 0072 klassifizierte die Kern-Ops in *Rechner* (kein Write-Back) und *Effekt-Ops* (Write-Back
plus Wert) und liess zwei Fragen offen: warum `_read` bei seinem Zielort bleibt, obwohl es sonst
wie ein Rechner aussieht, und wo genau die Grenze zwischen `_setnth` und `_append` verläuft, wenn
beide unter ADR 0037 ohnehin eine neue `IntMap` bauen. P2 hat beide Antworten bereits im Code
verdrahtet (`lib/eval.ml`); diese Entscheidung schreibt die Begründung fest, die der Code selbst
nicht trägt.

**`_read` ist kein Rechner, weil ADR 0061 seinen Zielkey braucht.** `Build.origin` merkt sich, aus
welcher Datei ein Key seinen String bezogen hat, **eingetragen unter dem Zielkey** — `_exec` liest
diese Tabelle, um einen importierten Stream nach seiner Datei statt nach dem Key zu benennen; das
ist die gesamte Fehlermeldungs-Qualität für `import` (konzept.md §6.5). Ohne benannten Zielort gäbe
es nichts, worunter dieser Eintrag stehen könnte. Die rein-funktionale Alternative — `_read` nimmt
nur einen Pfad und liefert den Text, der Aufrufer speichert ihn selbst über `_store` — wurde
verworfen: Zeile 1 jedes Programms läuft mit **leerer Grammatik** (`_read PRS _word
examples/proscript.prs`), also vor jeder `_store`-Regel; die reine Form müsste `_store PRS _read
_word …` heissen, was nicht nur länger ist, sondern die Origin-Information tatsächlich verliert,
weil `store` beim Schreiben eines Keys jeden älteren `Build.origin`-Eintrag für ihn löscht — der
`_read`-eigene Eintrag entstünde und würde im selben Atemzug durch den `_store` wieder ausradiert.
`_read` bleibt deshalb Effekt-Op mit `<target> <path>`-Form, unverändert seit vor diesem Sprint.

**`_setnth`/`_append` trennen an der Oberfläche, nicht an der Implementierung.** Beide bauen unter
ADR 0037 (Wertsemantik, Structure Sharing) in jedem Fall eine frische `IntMap` — wer den Code liest,
findet dort keinen Unterschied. Der Unterschied liegt eine Ebene höher: `_setnth` **mutiert** die
Liste, die man ihm nennt — dieselbe Variable heisst danach dasselbe und hält den geänderten Inhalt,
wie `a[i] = v` in jeder mutierbaren Sprache. `_append` **konstruiert** eine neue, längere Sequenz,
ohne dass irgendeine benannte Variable sich dadurch ändert — wie `xs + [v]` in einer Sprache mit
unveränderlichen Listen. Das ist die Unterscheidung, die zählt: eine Leserin von `_setnth`-Code
erwartet, dass der genannte Name danach den neuen Zustand trägt; eine Leserin von `_append`-Code
erwartet das nicht und weiss, dass sie das Ergebnis selbst binden muss (`s = _append s v`, sichtbar
in `UNTIL_M`, `examples/proscript.prs`). Wer stattdessen den Code prüft und dort keinen
Implementierungsunterschied findet, hat nicht die ADR widerlegt — die Grenze war nie dort gezogen.

**Die uniforme „jeder Op liefert einen Wert"-Regel ist bezahlbar, weil Echo-Unterdrückung Aufgabe
des REPL ist, nicht der Op-Klassifikation.** Delta 4 (ADR 0072) lässt `_print`/`_write`/`_store`
ihren Inhalt liefern statt `Nil` — ohne Gegenmassnahme würde ein REPL `print 1` doppelt zeigen
(einmal als Druck, einmal als `=>`-Echo) und ein `_read` der Prelude die Konsole mit dem ganzen
Dateiinhalt fluten. Die verworfene Alternative: `_print`/`_write` liefern weiterhin `Nil`, exklusiv
unter den Effekt-Ops. Das war ein echter Designfork und keine Kleinigkeit — es hätte die
Konsolen-Störung behoben, aber genau die Ausnahmeklasse wieder eingeführt, die ADR 0073 gerade
abgeschafft hatte (das Result-Register kennt keinen Nil-Sonderfall mehr, damit ein Makro nicht
wieder raten muss, welche seiner Ops „zählen"). Entschieden: kein Op ist ausgenommen; `show` im
REPL (`bin/main.ml`) unterdrückt das `=>`-Echo, wenn das Ergebnis exakt (per Objektidentität) der
Wert ist, den `_print` gerade auf `Eval.printed` gelegt hat, und kappt eine lange `=>`-Zeile. Die
Sprache kennt dafür keinen Sonderfall — Darstellung ist Sache des REPL, nicht der Op-Klasse.
