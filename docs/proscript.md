# ProScript — von oben nach unten gelesen

Protos startet als Dictionary und 22 Kern-Instruktionen. Alles, was man *Syntax* nennen würde — Zuweisung,
Arithmetik, Vergleich, `if`, `while`, `for`, Listen-, String- und Char-Literale, sogar Kommentare — kommt aus
`examples/proscript.prs`, einem gewöhnlichen Protos-Programm (v5, rund 240 Zeilen). Dieses Dokument geht diese
Datei der Reihe nach durch und erklärt, warum jede Schicht dort steht, wo sie steht.

Am besten neben der Quelle lesen. Die Abschnittsüberschriften entsprechen den Banner-Kommentaren der Quelle.

**Geladen wird mit zwei Zeilen Kern** — der Interpreter hat keinen Schalter für ProScript, weil die Sprache es
selbst kann:

```
_read PRS _word proscript.prs
_exec PRS
```

`_word <token>` macht das möglich, bevor irgendeine Grammatik existiert: `"…"` ist selbst eine Regel, die
weiter unten in genau dieser Datei installiert wird — der Loader kann sie also nicht benutzen, um seinen
eigenen Pfad zu benennen. Der Pfad löst gegen das Verzeichnis der ladenden Datei auf (ADR 0099) — so
schreibt ein Programm in `examples/` ihn, und so lädt ProScript seinerseits `ebnf.prs`.

## Die eine Regel, die die Reihenfolge festlegt

Ein Makro **friert die Grammatik ein, wie sie zur Definitionszeit war** (konzept.md §5.1, Capture an der
Definitionsstelle). Ein Rumpf, der Oberflächensyntax benutzt, muss deshalb *nach* der Regel stehen, die
diese Syntax installiert. Diese einzige Bedingung diktiert die gesamte Anordnung der Datei:

```
_register → Kommentar-Regeln → String → Char → Block-Literal → Statement-Trenner `;` → run → print
                → Assign → Import
                → _typeof-Id-Aliase → Arithmetik/Bitwise → unäres Minus/~/Klammern → Increment
                → Bool-Primitive → While → if / if-else → _isneg → not → Vergleiche (danach _isneg weg)
                → Logik (and/or) → Listen-Literal → Länge → Lesezugriff → Schreibzugriff → for → until
                → `+` auf Sequenzen → UNLOAD_PROSCRIPT
```

Jede Schicht darf nur benutzen, was schon über ihr steht. `<=` darf `_isneg` schreiben, weil die
`_isneg`-Regel bereits installiert ist; `UNTIL_M` darf `while … do` schreiben, weil `while` es ist. Verschiebt
man einen Block nach oben, hört er auf zu funktionieren — nicht mit einem Syntaxfehler, sondern indem er
still eine Grammatik einfriert, der die benötigte Regel fehlt.

Seit `T-026`/`T-007` (ADR 0074, ADR 0077) gibt es dabei **keine zwei Baustufen mehr**. Die v4-Prelude baute
für jede Regel zuerst ein benanntes Zwischenmakro (`ADD_M = _macro … _end`) und referenzierte es dann aus
`_rule`; ein Pattern-Rumpf ist seit ADR 0074 selbst ein Ausdruck, `_rule` kann ihn also direkt als `{ … }`
schreiben. Ein eigener Name bleibt nur dort stehen, wo der Rumpf **mehr als einen Ausdruck** braucht: `while`,
`if`/`else`, `_isneg`, `not`, `and`/`or`, `for`, `until`. Arithmetik, Vergleiche, `print`, `import`, die
Listen-Regeln stehen inline. Der Name ist seit `_bindbody` (ADR 0085) das Einzige, was diese Gruppe noch
braucht — ihre Rümpfe stehen als mehrzeiliges `{ … }` da, nicht mehr als `_macro … _end`; nur die
Blockregel selbst kann das nicht, sie *ist* die Regel, die `{ … }` installiert.

## Präzedenz-Karte

Höher bindet stärker. Bitwise sitzt **über** der Arithmetik, bewusst — das vermeidet Cs `a & 3 == 1`-Falle.

| prec | Regeln |
| --- | --- |
| 100 | `if … then … else`, `while … do`, `for … in … do` |
| 95 | `/* … */`, `" … "`, `' … '`, `run`, `import` |
| 92 | `a [ i ]` |
| 91 | `++x`, `--x`, `x++`, `x--` |
| 90 | `( … )`, `{ … }`, `[ … ]` |
| 85 | `lengthof` |
| 81 / 80 | `~`, unäres `-`, `until` |
| 72 / 71 / 70 | `&`, `^`, `\|` |
| 61 / 60 | `*` `/` `%`, `+` `-` |
| 50 | `==` `!=` `<` `>` `<=` `>=` |
| 45 | `a [ i ] = v` |
| 40 | `print` |
| 33 | `_isneg` |
| 32 / 31 / 30 | `not`, `and`, `or` |
| 10 | `=` |
| 5 | `_register` |
| 0 | `;` |

Die Literal-Regeln (95) sind ein Sonderfall: es sind nud-Regeln, deren Head das führende Terminal ist und
deren einziger Slot beidseitig von Terminals eingezäunt ist. Es gibt nichts, womit sie konkurrieren, die Zahl
ist also **inert** — gemessen, nicht angenommen. 95 steht trotzdem da, weil es die Konvention für primäre
Ausdrücke ist.

## `_register` — jede Regel merkt sich

```
_store PROSCRIPT_RULES EMPTY_LIST
_store PROSCRIPT_RULES _append PROSCRIPT_RULES _rule 5 _pattern _word _register _bind REGRULE _end _macro
    _store PROSCRIPT_RULES _append PROSCRIPT_RULES REGRULE
    REGRULE
_end
```

Ein `_rule` liefert die installierte Regel als Wert (konzept.md §3.1, ADR 0089). `_register` ist ein
Präfix, das diesen Wert an `PROSCRIPT_RULES` anhängt und ihn unverändert weiterreicht — `R = _register _rule …`
hält also dieselbe Regel. Jede ProScript-Regel darunter steht hinter `_register`; die Ausschnitte in diesem
Dokument lassen es der Lesbarkeit halber weg. `_register` registriert sich selbst als erste: es ist die
einzige Regel, die in Kern-Schreibweise installiert wird, `_word` inklusive. Unter ProScript ist
`_register` damit ein reserviertes Wort.

Die Liste ist das, was `UNLOAD_PROSCRIPT` am Dateiende zurücknimmt.

## Kommentare kommen zuerst

```
_rule 95 _unit _quote _word /* _bind CMT _word */ _end _macro _end
_rule 95 _unit _quote _word // _bind LCMT EOL _end _macro _end
```

**Beide** Kommentarformen sind seit `T-008` Regeln; im Interpreter steht keine mehr. `/*`, `*/` und `//`
sind gewöhnliche Terminals, die diese zwei Zeilen mitbringen. Sie sind gewöhnliche Terminals, die diese Regel
`_quote` (konzept.md §3.4a) reicht der Regel die rohe Spanne zwischen ihren Delimitern. Das Makro ist das
leere `_macro _end` — es wirft den Slot weg und reduziert zu nil, was einen Kommentar zu einem Ausdruck
macht, der zu nichts auswertet. Inline geschrieben, weil noch keine einzige Regel existiert, deren Rumpf
sich für ein benanntes Zwischenmakro lohnte.

Der Zeilenkommentar schliesst auf **`EOL`** — dem vorbelegten Schlüssel, der den Zeilenumbruch hält
(konzept.md §1.3a, ADR 0081). Das Eingabeende zählt als Zeilenende (ADR 0088), ein Kommentar in der
letzten Zeile braucht also keinen Umbruch dahinter. Und weil ein Terminal ein Whitespace-Chunk ist, braucht
`//` das Leerzeichen dahinter: `//x` ist ein Wort.

**`_unit`** (ADR 0082) markiert beide Regeln als Statement: sie beenden eine Unit und dürfen eine
beginnen. Das ist der Grund, warum in dieser Datei elf `;` verschwunden sind — ein Kommentar darf jetzt
direkt hinter einem fertigen Statement stehen. `X = 1 /* … */` ist zwei Units, kein Trailing-Token.

Das Pattern ist ein **nackter** `_quote` — kein `_pattern … _end`-Wrapper. `_rule <prec>` akzeptiert ein
`_opt`/`_rep`/`_quote` direkt als sein ganzes Pattern (konzept.md §3.2); ein `_quote` installiert, weil sein
öffnendes Terminal der Head ist, ein `_opt`/`_rep` allein könnte es nicht (kein Kopf-Terminal, ADR 0094).

Das Terminal ist noch `_word`-geschrieben (`_word /*` … `_word */`), nicht `" … "`: die Regel, die `"…"` zu
einem gewöhnlichen String-Ausdruck macht, kommt erst in der **nächsten** Zeile. Dieselbe
Henne-Ei-Einschränkung trifft die String-Regel selbst — sie ist die letzte Stelle im ganzen File, die noch
`_word` für ein Terminal braucht.

Die zwei Formen unterscheiden sich jetzt nur noch in ihrem Schluss-Delimiter, und beide sind **Ausdrücke**:
erlaubt, wo ein Ausdruck stehen darf, und ihr Text *wird tokenisiert*. Letzteres ist keine Kuriosität mehr,
sondern der Normalfall — deshalb musste `T-012` mit `T-008` zusammen landen: `0044)` in einem Kommentar ist
seither ein Wort und kein Ladefehler (konzept.md §1.3).

Seit `_bindbody` (ADR 0085) gilt das auch **innerhalb eines `{ … }`**: ein Block ist ein Rumpf, die
Unit-Level-Policy greift darin. In einem `( … )` nicht — das ist ein Wert-Slot, dort trennt `;`.

Genau daraus fielen zwei Nachzügler, beide an den Kommentarregeln aufgehängt. Erstens: ein `_unit`-Statement
darf nicht zum linken Operanden werden, sonst faltet `/* … */ - 1` zu `nil - 1` statt anzuecken (ADR 0086).
Zweitens: ein Kommentar liefert nichts, und ein Rumpf nimmt darum die letzte Unit, die einen Wert *hat*
(ADR 0087, konzept.md §4.3) — vorher tötete das `// kanonisieren` am Ende von `AND_M`/`OR_M` still den
Zweigwert, und `FOR_M`/`UNTIL_M` lieferten aus demselben Grund nil statt ihrer Sequenz. Ein nachgestellter
Kommentar ist damit überall folgenlos, was er sein soll.

## String-Literal

```
_rule 95 _quote _word " _bind STR _word " _end _macro STR _end
```

`"` ist ein Terminal, das diese Regel mitbringt, genau wie `/*` und `//`. String-Literale müssen so früh installiert
werden, dass jede spätere Zeile der Datei — und jedes ProScript-Programm — sie nutzen kann. Auch hier ist der
Rumpf noch das nackte `_macro STR _end`: `{ STR }` gibt es erst ab der nächsten Regel.

**Ab hier ändert sich die Terminal-Schreibweise für den Rest der Datei.** Jede folgende Regel schreibt ihre
Schlüsselwörter und Zeichen als `" while "`, `" + "`, `" [ "` — gewöhnliche String-*Ausdrücke*, die über
*diese* Regel geparst werden, nicht mehr als `_word`-Operanden. Möglich macht das ADR 0077 (`T-007`): ein
Pattern-Rumpf ist eine Folge von Operanden wie jeder andere auch, und ein Operand-*Wert* entscheidet über sein
Pattern-Element — ein String wird zum Terminal (`PTerm`), eine Regel-Referenz zum Slot. `_word` bleibt nur an
zwei Stellen nötig: hier und in den Kommentar-Regeln darüber, weil die String-Regel zum Zeitpunkt ihrer
eigenen Installation noch nicht existiert — und beim `_read PRS _word …`-Bootstrap ganz oben, der mit leerer Grammatik
läuft.

## Char-Literal

```
_rule 95 _quote _word ' _bind CSTR _word ' _end _macro _char CSTR _end
```

`' x '` ist ein einzelnes Zeichen: derselbe Quote wie beim String, dessen Inhalt `_char` zum char macht
(konzept.md §2, ADR 0091). Ein Inhalt, der nicht genau ein Zeichen ist, ist ein RunError. Ein char ist
kein int — `_typeof ' a '` ist 7 —, rechnet aber mit: `' a ' + 1` ergibt `b`, weil bei gemischter
Arithmetik der linke Operand die Form bestimmt (konzept.md §1.4).

## Ausdrucks-Block `{ … }` (Makro-Literal)

```
_rule 90 _pattern " { " _bindbody BLOCK_M " } " _end _macro BLOCK_M _end
```

`{ … }` ist Zucker für `_macro … _end`: der `_bindbody`-Slot liest *Units* bis zu seinem `}` und bindet
die Slice als Makro (konzept.md §3.4c), und das Makro reduziert zu genau diesem Makro — dieselbe Bewegung, die die Klammer-Regel
weiter unten für `( … )` macht. Ein Block ist damit speicher- und übergabefähig: `x = { a + 1 }` legt ein
Makro in `x`, `run x` führt es aus. Auch diese Regel selbst kann `{ … }` noch nicht für ihren eigenen Rumpf
benutzen — sie *ist* die Regel, die es installiert — und bleibt beim nackten `_macro … _end`.

Er sitzt so früh, weil fast jede Schicht darunter ihn benutzt: von `;` bis `until` ist `{ … }` die
Standardform für einen einzeiligen Rumpf.

**Ein Block ist ein Rumpf, keine Klammer** (ADR 0085). Das ist der ganze Unterschied zwischen
`_bindbody` und dem `_binddefer`, das hier bis P4 stand: in einem Rumpf hat der Zeilenumbruch nichts über
sich, er beendet also die Unit — ein Statement pro Zeile, ohne `;`, und die Unit-Level-Policy greift darin
genau wie auf Top-Level:

```
if C > 3 then {
    print 100
    print 200 /* Kommentar ohne Trenner, wie auf Top-Level */
    D = 9
    - 1              /* eigene Unit, keine Subtraktion */
    print D
}
```

**Was nicht geht:** eine Regel *definieren*, deren Rumpf ein `{ … }` ist, und darin auf eine Grammatik
bauen, die es zur Definitionszeit noch nicht gibt. Ein `{ … }`-Rumpf wird eifrig geparst, weil sein Ende
nur durch Parsen zu finden ist — daraus folgt das Gesetz, das dieser Sprint ausspricht: *ein Rumpf, den man
parsen muss, um sein Ende zu finden, hat eine eingefrorene Grammatik* (ADR 0080). `_macro … _end` ist davon
ausgenommen, weil es rein lexikalisch gefangen wird. Deshalb steht ein benanntes `_macro … _end` weiterhin
dort, wo ein Rumpf mehr braucht als einen Ausdruck: bei `while`, `if`/`else`, `_isneg`, `not`, `and`/`or`,
`for`, `until`.

## Statement-Trenner `;`

```
_ruleright 0 _pattern _bind STMT " ; " _opt _bind STMTREST _end _end { STMTREST }
```

`a ; b ; c` verkettet Ausdrücke innerhalb *einer* Unit; das Ergebnis ist der letzte, wie Cs Komma-Operator.
Rechtsassoziativ, `a ; b ; c` gruppiert also als `a ; (b ; c)`, und der rechte Slot parst beim `loosest` floor.
Er ist der erste Nutzer der `{ … }`-Sugar von oben — folgerichtig direkt darunter platziert.

Der rechte Operand steht in einem `_opt` (konzept.md §3.4), FOLLOW-gegatet auf das Unit-Ende: `a ; b ;` parst,
statt ein ParseError zu sein. Fehlt `STMTREST`, bindet `_opt` `Nil`, und die Unit selbst wertet zu `Nil`
aus — ein trailing `;` verwirft den Wert von `a ; b`.

**Wo es nicht funktioniert:** nach einer Core-Op. Eine Core-Op beendet ihre eigene Unit per Arität (konzept.md
§1.4); `; …` dahinter ist eine frische Unit mit nichts zu ihrer Linken. Dieselbe Klasse trifft `_rule`/
`_ruleright`, seit sie selbst Core-Ops sind.

**Wofür `;` bleibt.** Elf Vorkommen sind mit `T-008` aus dieser Datei verschwunden — die, die nur einen
Kommentar von seinem Statement trennten. Was bleibt, ist die eine Aufgabe, die kein Zeilenumbruch
übernehmen kann: zwei Statements in *eine Zeile* schreiben. Und `( … )` ist ein gewöhnlicher Wert-Slot,
kein Rumpf — dort trennt weiterhin nur `;`.

Zwischenzeitlich (P2) stand hier eine zweite Trennerregel mit `EOL` als Terminal. Sie war der Behelf,
solange „Rumpf" kein struktureller Zustand war, und ist mit `_bindbody` weggefallen. Dass `EOL` als
Terminal schreibbar ist, bleibt (konzept.md §2, ADR 0081) — es braucht in dieser Datei nur niemand mehr.

## Makro-als-Ausdruck (`run`)

```
_rule 95 _pattern " run " _bindmacro RUNMACRO _end { _exec RUNMACRO }
```

`run` hebt das Ergebnis-Register eines Makros in Ausdrucksposition — so, wie `a + b` das Ergebnis von `_add`
einfängt. Das macht ein Makro-Resultat komponierbar: `x = run inc`. Nötig, weil `_exec` eine Core-Op ist und
Core-Op-Operanden flach sind und nicht komponieren — `x = _exec inc` ist keine gültige Syntax; Komposition ist
bewusst Aufgabe der Grammatik-Schicht.

`RUNMACRO` trägt `_bindmacro` statt des generischen `_bind`: `run` erwartet einen Makro-Wert, und diese
Keyword sagt das an der Slot-Stelle selbst — Deref plus Tag-Check, statt einer separaten Deklaration
(konzept.md §3.3, ADR 0065). Das Schlüsselwort heißt `run`, nicht mehr `exec` — reine Namenswahl, keine
Semantikänderung.

## `print` Expression

```
_rule 40 _pattern " print " _bind PRINT _end { _print PRINT }
```

Ein dünner Ausdrucks-Wrapper um die Core-Op `_print`, damit `print x` in einem Rumpf oder einer
Statement-Kette stehen kann. Heißt `print`, nicht mehr `println` — `_print` selbst kannte nie einen
automatischen Zeilenumbruch, der alte Name war irreführend. prec 40 sitzt über den Logik-Operatoren, aber
unter Arithmetik und Vergleich, sodass `print a + b` und `print a == b` das Erwartete drucken.

Seit ADR 0072 liefert `_print` den gedruckten Wert statt `Nil` — der REPL unterdrückt das doppelte Echo
selbst (siehe `bin/main.ml`, `show`); die Sprache kennt dafür keinen Sonderfall.

## Assign Expr

```
_ruleright 10 _pattern _bindkey VAR " = " _bind VAL _end { _store _get VAR VAL }
```

Mit `_store` geschrieben statt mit `=`, weil `=` noch nicht existiert — dies ist die Regel, die es installiert.
`VAR` trägt `_bindkey`, bindet also den *Bezeichner* statt seines Werts (konzept.md §4.4, §3.3); `VAL` trägt
`_bind`, der Default-Sort mit genau einem Deref. prec 10, nicht 0: prec 0 gehört dem Statement-Trenner, der
loser binden muss als alles andere.

Der Rumpf ist ein einziger Ausdruck: `_store _get VAR VAL`. Vor ADR 0072/0073 brauchte die Zuweisung eine
zweite Zeile — ein nacktes `VAL` — um überhaupt einen Wert zu liefern, weil `_store` `Nil` ergab. Seit
`_store` selbst den gespeicherten Wert liefert (ADR 0072) und der Rumpf ohnehin zum Wert seiner letzten (hier:
einzigen) Unit reduziert (ADR 0073), macht `a = b = 1` bereits diese eine Zeile — keine Ergebniszeile mehr
nötig.

## Import

```
_rule 95 _pattern " import " _bind STR _end { _read IMPSRC STR ; _exec IMPSRC ; _del IMPSRC }
```

`import " lib.prs "` lädt und treibt eine andere Protos-Quelle. Es gibt keine Kern-Instruktion dafür und
keinen `_load`-Opcode — es ist `_read` komponiert mit `_exec`, weshalb `import` in keiner Zeile OCaml
erscheint.

**`STR` ist ein gewöhnlicher `_bind`-Slot, kein `_quote`.** Das ist der sichtbare Lohn von ADR 0074/0077: zum
Zeitpunkt dieser Regel ist `"…"` längst eine ganz normale, wertliefernde Expression-Regel (siehe oben) — der
Pfad wird also nicht mehr über einen eigenen `_quote`-Mechanismus aus dem Pattern herausgeschnitten, sondern
einfach als Sub-Ausdruck geparst und gebunden, exakt wie jeder andere Operand. `import` selbst weiß nichts von
Anführungszeichen; es bindet, was auch immer als Ausdruck an seiner Stelle steht.

**`_exec`, nicht `run`.** `run`s Slot ist `_bindmacro` und verlangt einen Makro-Wert; `_read` liefert einen
String. Die Core-Op `_exec` akzeptiert beides (konzept.md §6.5), `run` also nicht — deshalb steht hier die
rohe Core-Op.

**Der Pfad ist beim Aufruf ein String, kein Key.** Anders als der Bootstrap (`_read PRS _word …`), der mit
leerer Grammatik läuft und deshalb den Pfad als rohes Token lesen muss, läuft `import` mit voller Grammatik
und bindet den Pfad ganz normal als Wert.

Drei Konsequenzen, die man kennen sollte:

- Die Grammatik, die eine importierte Datei installiert, bleibt installiert. Dict, Grammatik und
  Body-Id-Zähler sind geteilt, nicht gestapelt.
- **Keine Idempotenz.** Zweimal importiert ist zweimal ausgeführt.
- `IMPSRC` ist ein gewöhnlicher globaler Key, ein verschachtelter Import überschreibt ihn. Harmlos: `_read`
  ist fertig, bevor `_exec` läuft, und `_exec` dereferenziert den Wert einmal, bevor es treibt. Das
  nachgestellte `_del IMPSRC` ist Hygiene — sonst läge der volle Text jeder importierten Datei für immer im
  Dict.

Fehler behalten ihre Position: ein Token trägt seinen Quellennamen, ein Fehler in einer importierten Datei
benennt also diese Datei und ihre Zeile, nicht die des Importeurs (konzept.md §6.5). Das funktioniert nur,
weil `_read` seinen Zielkey weiterhin trägt (siehe unten, ADR 0078) und `Build.origin` darüber den Dateinamen
statt des Keys anzeigen kann.

## `_typeof`-Id-Aliase

```
T_NIL     = 0
T_KEY     = 1
T_MACRO   = 2
T_PATTERN = 3
T_BINDING = 4
T_INT     = 5
T_FLOAT   = 6
T_CHAR    = 7
T_RULE    = 8
T_SEQ     = 16
T_STRING  = 23
```

Reine Zahlen-Aliase auf die `_typeof`-Id-Tabelle (konzept.md §2, ADR 0067) — SHOUTY geschrieben wie `NEGONE`
weiter unten, weil eine nackte `nil`/`key`/`macro` hier wie ein Sort-Wort läse, obwohl die Pattern-Sprache
keine Sort-Wörter kennt. `T_CHAR` und `T_RULE` sind die Ids der Wertformen char und rule,
`T_SEQ` ist der Stride für rekursive Sequenz-Ids (`16 + <Element-Id>`), `T_STRING` der häufigste konkrete
Fall. Sie stehen so weit oben, weil sie nichts außer Zuweisung brauchen — die einzige Voraussetzung, die
bereits über ihnen installiert ist — und weil jede spätere Schicht sie potenziell zum Debuggen braucht.

`_typeof x` selbst nimmt seit ADR 0078/`T-027` nur noch **einen** Operanden (`_typeof <value>`, vorher
`_typeof <target> <value>`): der Zielort war ein Rechner-Op, der nie etwas zurückschrieb, das Ausräumen des
Ziels macht ihn also nur ehrlich.

## Arithmetik-/Bitwise-Regeln

```
_rule 60 _pattern _bind ACC " + " _bind OP _end { _add ACC OP }
_rule 60 _pattern _bind ACC " - " _bind OP _end { _sub ACC OP }
_rule 61 _pattern _bind ACC " * " _bind OP _end { _mul ACC OP }
_rule 61 _pattern _bind ACC " / " _bind OP _end { _div ACC OP }
_rule 61 _pattern _bind ACC " % " _bind OP _end { _mod ACC OP }
_rule 70 _pattern _bind ACC " | " _bind OP _end { _or ACC OP }
_rule 71 _pattern _bind ACC " ^ " _bind OP _end { _xor ACC OP }
_rule 72 _pattern _bind ACC " & " _bind OP _end { _and ACC OP }
```

Acht Regeln, jede ein einziger Ausdruck — kein `ADD_M` mehr davor. Die v4-Prelude brauchte den Umweg, weil ein
Pattern-Rumpf keine Expression war (§9-Vorgänger); seit ADR 0074 ist er das, also entfällt die
Zwischenstation, deren einzige Aufgabe „eine Core-Op in Ausdrucksform bringen" war.

`ACC` und `OP` sind nicht vorbelegt — sie bekommen erst Sort und Wert, wenn eine dieser Regeln sie mit `_bind`
bindet (konzept.md §3.3, ADR 0065). `_add ACC OP` **schreibt nirgendwo zurück** (ADR 0072): es berechnet und
liefert, `ACC`/`OP` bleiben Scratch, wie sie es immer waren, nur ohne den Seiteneffekt, der früher denselben
Wert zusätzlich in `ACC` ablegte.

```
_store NEGONE _sub 0 1
_rule 80 _pattern " - " _bind ACC _end { _mul ACC NEGONE }
_rule 81 _pattern " ~ " _bind ACC _end { _xor ACC NEGONE }
_rule 90 _pattern " ( " _bind ACC " ) " _end { ACC }
```

Ein negatives Literal lext nicht — ein Vorzeichen ist eine eigene Regel, kein Teil der Zahl (konzept.md
§1.3) — `NEGONE` muss also aus dem Kern gebaut werden, bevor irgendeine Minus-Regel existiert:
`_sub 0 1` berechnet `-1`, und weil eine Rechen-Op nichts zurückschreibt (ADR 0072), legt `_store` es ab.
Unäres `-` und `~`
sind danach reine Ausdrucksregeln: `-x` ist `x * -1`, `~x` ist `x xor -1` (Zweierkomplement). Die
Klammer-Regel reduziert zu ihrem Inhalt, dieselbe Bewegung wie beim Block-Literal.

## Increment/Decrement

```
_rule 91 _pattern " ++ " _bindkey VAR _end { _store _get VAR ( _get VAR + 1 ) }
_rule 91 _pattern " -- " _bindkey VAR _end { _store _get VAR ( _get VAR - 1 ) }
_rule 91 _pattern _bindkey VAR " ++ " _end { _store TEMP _get VAR ; ++ _get VAR ; TEMP }
_rule 91 _pattern _bindkey VAR " -- " _end { _store TEMP _get VAR ; -- _get VAR ; TEMP }
```

Der zweite Ort, an dem der Wegfall des Write-Backs eine explizite Zeile erzwingt, und der Kommentar in der
Quelle sagt es direkt: *„calculators do not write back any more, so store explicitly"*. `++x` ist jetzt
`_store` auf `_get VAR ( _get VAR + 1 )` — die Klammern sind **Pflicht**, nicht Stil: ein Operand ist genau
ein Nud-Atom (ADR 0075), `_store _get VAR _get VAR + 1` würde also nur `_get VAR` an den `+`-Operanden
übergeben, nicht die ganze Summe.

Postfix (`x++`) benutzt `_store TEMP …`, nicht `TEMP = …`: die `=`-Regel bindet in ihrem eigenen Pattern
ebenfalls einen `_bindkey VAR`, und der Name `VAR` ist hier bereits durch das Increment selbst belegt — ein
`=` an dieser Stelle würde also denselben Slot-Key doppelt binden und ihn sich selbst überschreiben. `_store`
umgeht das, weil es keinen eigenen `VAR`-Slot mitbringt.

Präfix und Postfix teilen sich prec 91 und je ein Token (`++`, `--`) konfliktfrei — nud und led sind getrennte
Tabellen, die Rolle folgt aus `pattern[0]`.

## Bool-Primitive

```
true = 1
false = 0
```

Nur die zwei Konstanten; die Einmal-Schleifen-Logik, die `true`/`false` beim Testen produziert, gehört den
Regeln `_isneg`/`not` weiter unten — hierher gehört nur das Vokabular, das jede von ihnen bereits als Default
braucht.

## While-Schleife (einziger `_whilenot0`-Nutzer)

```
WHILE_M = {
    ACC = run EVAL_M
    _whilenot0 ACC {
        run WBODY_M
        ACC = run EVAL_M
   }
}
_rule 100 _pattern " while " _binddefer EVAL_M " do " _bindmacro WBODY_M _end WHILE_M
```

Es gibt keine Verzweigungs-Instruktion; `while` ist eine strukturierte Zählschleife über der einzigen
Kern-Primitive dafür, `_whilenot0` (konzept.md §6.1/§6.2). `EVAL_M` ist `_binddefer`: die Bedingung wird als
Makro eingefroren und **pro Iteration** neu über `run` aktiviert, statt einmalig ausgewertet zu werden.
`WBODY_M` ist ein eigener Rumpf-Slot, kein geteilter — würde `while` sich einen Slot mit `if` teilen, würde
jede zweite Iteration den falschen Rumpf laden (siehe „Grenzen" unten).

Der Klammer-Kommentar im Bannernamen der Quelle (*„einziger whilenot0 user"*) markiert, dass jede spätere
Schleife (`for`) bewusst **nicht** über `while` geschrieben ist, sondern direkt über `_whilenot0` — sonst
teilten sich verschachtelte Konstrukte dieselben globalen Slots.

## If / If-else — zwei Überladungen von `if`

```
IF_M = {
    IFRES = NIL
    RUNIF = ACC
    _whilenot0 RUNIF {
        RUNIF = false
        IFRES = _exec TRUE_M
    }
    IFRES
}
IF_ELSE_M = {
    RUNELSE = true
    RUNIF = ACC
    _whilenot0 RUNIF {
        RUNIF = false
        RUNELSE = false
        IFRES = _exec TRUE_M
    }
    _whilenot0 RUNELSE {
        RUNELSE = false
        IFRES = _exec FALSE_M
    }
    IFRES
}
_rule 100 _pattern " if " _bind ACC " then " _bindmacro TRUE_M _end IF_M
_rule 100 _pattern " if " _bind ACC " then " _bindmacro TRUE_M " else " _bindmacro FALSE_M _end IF_ELSE_M
```

Zwei Regeln auf demselben Kopf `if`: sie bilden eine Gruppe (konzept.md §3, ADR 0093). Bis `then … ` sind
ihre Patterns gleich und werden einmal geparst; dahinter entscheidet ein Token — steht `else`, gilt die
zweite, sonst endet die erste. Der geteilte Rumpf-Slot `TRUE_M` ist dabei verankert wie vor einem
terminal-geführten `_opt`. `else` darf auf der nächsten Zeile stehen, weil ein Terminal über den Umbruch
gesehen werden darf (konzept.md §1.3a).

Beide liefern den Wert des gewählten Zweigs in `IFRES`, als bewusste letzte Zeile — ohne sie reduzierte
das Makro zum `nil` der Schleife davor. Ein `if` ohne `else`, dessen Bedingung falsch ist, liefert `nil`.

Die Makros benutzen `_whilenot0` **direkt**, nicht `while … do`: `while` läuft selbst über `WHILE_M`, das
`ACC`/`EVAL_M`/`WBODY_M` global teilt — ein `if` im Rumpf eines `while` würde dieselben Slots klobbern, wenn
es dieselbe Maschinerie benutzte. `RUNIF`/`RUNELSE` sind eigene Schleifen-Keys, gerade weil die Makros Code
aktivieren (`TRUE_M`/`FALSE_M`), den sie nicht kontrollieren — jede Arithmetik darin darf `ACC` verwüsten,
ohne die eigene Schleifenbedingung zu berühren.

## `_isneg`-Helfer (einziger `_whileneg`-Nutzer)

```
ISNEG_M = {
    RES = false
    _whileneg ACC {
        ACC = 0
        RES = true
    }
    RES
}
ISNEG_R = _rule 33 _pattern " _isneg " _bind ACC _end { run ISNEG_M }
…
_unrule ISNEG_R
```

Die Einmal-Schleife als Kontrollstruktur (konzept.md §6.2): der Default `RES = false` deckt „Schleife startet
nie" (`ACC >= 0`), der Rumpf — der `ACC` sofort auf einen nicht-triggernden Wert setzt, also `break`t — deckt
„Schleife startet einmal" ab. Die **letzte Zeile ist `RES`**, bewusst: ohne sie würde `ISNEG_M` zum `nil`
des `_whileneg` davor reduzieren.

Die Regel ist **intern**: sie existiert nur, damit die Vergleiche `<`/`<=`/`>`/`>=` unten sie ohne
Duplikation schreiben können. Sie steht deshalb nicht hinter `_register`, sondern ihr Wert in `ISNEG_R`, und
direkt nach den Vergleichen nimmt `_unrule ISNEG_R` sie zurück (konzept.md §3.1). Die Vergleichsrümpfe
haben die Grammatik zu ihrer Definitionszeit eingefroren und behalten `_isneg`; ein ProScript-Programm sieht
die Regel nicht.

## `not`-Regel

```
_rule 32 _pattern " not " _bind ACC _end { if ACC then { false } else { true } }
```

Ein einziger Ausdruck über `if`/`else`, das den Wert seines Zweigs liefert.

## Vergleichs-Regeln

```
_rule 50 _pattern _bind ACC " == " _bind OP _end { not ( ACC - OP ) }
_rule 50 _pattern _bind ACC " != " _bind OP _end { not not ( ACC - OP ) }
_rule 50 _pattern _bind ACC " < "  _bind OP _end { _isneg ( ACC - OP ) }
_rule 50 _pattern _bind ACC " >= " _bind OP _end { not _isneg ( ACC - OP ) }
_rule 50 _pattern _bind ACC " <= " _bind OP _end { not _isneg ( OP - ACC ) }
_rule 50 _pattern _bind ACC " > "  _bind OP _end { _isneg ( OP - ACC ) }
```

Alle sechs sind jetzt ein einziger Ausdruck, komponiert aus `not`, `_isneg` und der bereits installierten
Arithmetik — kein `EQ_M`/`GT_M`/`LE_M` mit eigenem Rumpf mehr. `==` ist „Differenz ist null", `!=` dessen
doppelte Negation (kanonisiert nonzero auf `1`), `<` ist „Differenz ist negativ", `>=` dessen Negation.

`<=`/`>` vertauschen die Operanden (`a <= b` ⇔ `b - a >= 0` ⇔ `not _isneg (b - a)`) statt mit einem `±1`-Trick
zu arbeiten — float-sicher. `OP - ACC` bindet die Slots `ACC`/`OP` der Subtraktion über Kreuz aus genau diesen
Keys; das ist sicher, weil ein Bind-Schritt alle Operanden liest, bevor er einen Slot schreibt (konzept.md §4.2).

## Logik, kurzschließend

```
AND_M = {
    RES = false
    if ACC then {
        RES = not not run OPD
    }
    RES
}

OR_M = {
    RES = true
    if not ACC then {
        RES = not not run OPD
    }
    RES
}

_rule 31 _pattern _bind ACC " and " _binddefer OPD _end AND_M
_rule 30 _pattern _bind ACC " or "  _binddefer OPD _end OR_M
```

`and`/`or` benutzen `if` **als Statement**: sein Wert wird nicht gelesen, `AND_M`/`OR_M` schreiben ihr
Ergebnis selbst in `RES` und geben `RES` als eigene letzte Zeile zurück — das deckt auch den Fall ab, in dem
der Zweig gar nicht läuft.

Der rechte Operand kommt über `_binddefer` in `OPD` (konzept.md §3.4b) und läuft **nur**, wenn der linke die
Antwort offenlässt — echtes Short-Circuit. `not not run OPD` kanonisiert einen beliebigen nonzero-Rückgabewert
auf `0`/`1`, bevor er `RES` erreicht.

`and`/`or` sind die einzige Stelle in der Datei, an der `if` innerhalb eines anderen mehrzeiligen Makros
aktiviert wird, statt nur an der Oberfläche zu stehen — möglich, weil `AND_M`/`OR_M` `RES` und nicht `ACC` als
eigenen Ergebniskey benutzen und `if`s eigene Scratch-Keys (`RUNIF`/`RUNELSE`) davon unberührt bleiben.

## Listen-Literal

```
_rule 90 _pattern " [ " _opt _collect _bind LIST _end _rep " , " _collect _bind LIST _end " ] " _end { LIST }
```

`_rep`/`_collect _bind` sammeln eine variable Anzahl Werte zu einer `listof nil` (konzept.md §3.4, ADR 0065).
Das Komma ist Pflicht-Trenner (ADR 0068): ein optionaler führender Wert, gefolgt von `, Wert`-Paaren. `[ ]`,
`[ a ]` und `[ a, b ]` sind gültig; `[ a b ]` und `[ a, b, ]` sind ParseErrors. Der Rumpf reduziert zu `LIST`
selbst — ein Literal ist ein Ausdruck mit einem Wert, nicht nur eine Deponierung.

## Listen-Länge

```
_rule 85 _pattern " lengthof " _bind LSEQ _end { _len LSEQ }
```

**Kein Scratch-Key mehr nötig, und aus einem anderen Grund als früher.** In der v4-Prelude überschrieb `_len`
seinen ersten Operanden mit der Länge (Write-Back); harmlos war das nur, weil ein Slot eine *Kopie* des
gebundenen Werts hält (konzept.md §2, Wertsemantik) — `LSEQ` verwüstete sich selbst, ließ aber das `a` des
Aufrufers unberührt. Seit ADR 0072 ist die Frage gegenstandslos: `_len` ist ein Rechner, er berührt `LSEQ`
überhaupt nicht mehr, egal ob Slot oder nicht.

`LSEQ` ist `_bind` (nil), nicht `_collect _bind` (listof nil): Präzision gehört dorthin, wo eine Sequenz
*gebaut* wird, nicht wo sie gelesen wird (konzept.md §1.4/§4.4, ADR 0063/0064). `lengthof " abc "` funktioniert
deshalb genauso wie `lengthof [ 1 2 3 ]` — ein String ist der char-Fall der Sequenz.

## Listen-Lesezugriff

```
_rule 92 _pattern _bind LSEQ " [ " _bind LIST_INDEX " ] " _end { _nth LSEQ LIST_INDEX }
```

Dieselbe Begründung wie `lengthof`: `_nth` ist seit ADR 0072 ein Rechner, `LSEQ` bleibt unangetastet. Die
Präzedenz (92) muss stärker binden als jeder Operator, sonst faltete `a [ j ] > a [ j + 1 ]` falsch, weil `>`
ebenfalls bei 50 steht und `OP` nur `a` bände.

## Listen-Schreibzugriff `a [ i ] = v`

```
_rule 45 _pattern _bindkey LIST_VAR " [ " _bind LIST_INDEX " ] " " = " _bind LIST_VAL _end { _setnth _get LIST_VAR LIST_INDEX LIST_VAL ; LIST_VAL }
```

`_setnth` ist der eine Rechner-artige Op, der seinen Write-Back **behält** (ADR 0078): es mutiert die
*benannte* Liste, im Unterschied zu `_append`, das nur eine neue konstruiert (siehe „Iteration" unten). Genau
deshalb braucht dieser Rumpf jetzt zwingend die zweite Zeile `; LIST_VAL`: `_setnth` selbst liefert seit
ADR 0072/0078 nicht mehr den neuen Wert, sondern den **alten, verdrängten** — würde der Rumpf beim `_setnth`
enden, gäbe `a [ i ] = v` also den vorherigen Inhalt von `a[i]` zurück statt `v`. Das nackte `LIST_VAL` am
Ende ist deshalb kein Stil, sondern die einzige Stelle, an der der neue Wert überhaupt noch verfügbar ist.

`LIST_VAR` trägt `_bindkey`: der Setter braucht ein **lvalue**, weil `_setnth` in den Namen zurückschreibt.
Getter und Setter sind zwei Überladungen der led-Regel auf `[` (konzept.md §3, ADR 0093): bis `]` gleich,
dann entscheidet `=`. Die Gruppe faltet mit ihrer höchsten Präzedenz, der des Getters (92); wählt sie den
Setter (45) in einem Kontext, der fester bindet, ist das ein ParseError. Weil `=` als Terminal über einen
Umbruch gesehen wird, setzt eine Zeile, die mit `=` beginnt, ein vorangehendes `a [ i ]` fort.

## Iteration `for … in … do`

```
FOR_M = {
    ITID = 0
    ITREM = lengthof ITSEQ
    _whilenot0 ITREM {
        ITCUR = ITSEQ [ ITID ]
        _store _get ITVAR ITCUR
        run ITBODY
        ++ ITID
        -- ITREM
    }
    ITSEQ
}
_rule 100 _pattern " for " _bindkey ITVAR " in " _bind ITSEQ " do " _bindmacro ITBODY _end FOR_M
```

Kein neuer Opcode: eine Zählschleife aus `_whilenot0` plus den beiden Zugriffsregeln direkt darüber, dieselbe
Bewegung wie bei `if`. `ITREM` zählt die Restlänge herunter *und* ist der Schleifen-Key. `_store _get ITVAR
ITCUR`, nicht `ITVAR = …`: `ITVAR` ist key-typisiert und hält den *Namen* der Laufvariable, eine Zuweisung
bände `ITVAR` selbst statt in den benannten Key zu schreiben.

**Deliberate letzte Zeile: `ITSEQ`.** Der Quell-Kommentar sagt es direkt — ohne sie würde `for` unter ADR 0073
zum `Nil` der `_whilenot0`-Schleife reduzieren; die bewusste letzte Zeile lässt `for` stattdessen zu seiner
eigenen Sequenz reduzieren, komponierbar wie jedes andere Listen-Literal.

`_whilenot0`, nicht `while … do`: `while` teilt sich `ACC`/`EVAL_M`/`WBODY_M` global über `WHILE_M`, ein
`while` im `for`-Rumpf wäre sonst mit `for`s eigener Schleife verschränkt.

## `until`-Ausdruck

```
UNTIL_M = {
    USEQ = [ ]
    UCUR = FROM
    while UCUR < TO do {
        USEQ = _append USEQ UCUR
        ++ UCUR
    }
    USEQ
}
_rule 80 _pattern _bind FROM " until " _bind TO _end UNTIL_M
```

Diese Schicht ist vollständig in *Oberflächen*-Protos geschrieben (`[ ]`, `while … do`, `<`, `++`,
`_append`), jedes Stück davon installiert von einer Zeile weiter oben, und muss deshalb so spät stehen.

**`USEQ = _append USEQ UCUR`, nicht `_append USEQ UCUR` allein** — die zweite konkrete Illustration der
Rechner/Effekt-Op-Spaltung (ADR 0078): `_append` konstruiert eine *neue*, um eins längere Sequenz, schreibt sie
aber nirgends zurück. Die v4-Prelude verließ sich auf den Write-Back, um `USEQ` in-place wachsen zu lassen;
hier muss das Ergebnis explizit re-assigned werden, genau wie `NEGONE` weiter oben.

`1 until 5` baut `[ 1 2 3 4 ]` — halboffen, wie Kotlins. `FROM`/`TO` bleiben `_bind` (nil); `USEQ` selbst
trägt keine Bind-Keyword, reiner Rumpf-Scratch.

## `+` auf Sequenzen

```
PLUS_M = {
    PLBOTH = _mul _div _typeof PLA 16 _div _typeof PLB 16
    PLSCAL = 1
    PLRES = 0
    _whilenot0 PLBOTH { … PLRES = PLA, dann jedes Element von PLB per _append … }
    _whilenot0 PLSCAL { PLSCAL = 0 ; PLRES = _add PLA PLB }
    PLRES
}
_rule 60 _pattern _bind PLA " + " _bind PLB _end PLUS_M
```

Ein zweites `+` mit derselben Form wie das arithmetische: gleiche Form ist Neudefinition, es überschattet
das alte (konzept.md §3). Sind beide Operanden Sequenzen — `_typeof` ab 16, geteilt durch 16 also ≥ 1 —,
hängt es die Elemente von `b` an `a` an, jedes in `a`s Element-Tag koerziert: `" ab " + " cd "` ist `abcd`,
`" ab " + [ 33 ]` ist `ab!`. Sonst rechnet es mit `_add`. Sequenz plus Skalar ist ein RunError.

Die Regel steht **nach** `for` und `until`, damit deren eingefangene Grammatik das numerische `+` behält,
und ihr Rumpf benutzt nur Kern-Ops: keine Regel mit eigenen Slot-Keys, die eine äussere Aktivierung
klobbern könnte.

## Entladen: `UNLOAD_PROSCRIPT`

```
UNLOAD_PROSCRIPT = {
    UNI = 0
    UNN = _len PROSCRIPT_RULES
    _whilenot0 UNN {
        _unrule _nth PROSCRIPT_RULES UNI
        UNI = _add UNI 1
        UNN = _sub UNN 1
    }
}
```

`_exec UNLOAD_PROSCRIPT` nimmt jede mit `_register` installierte Regel zurück; danach gilt wieder nur der
Kern, Kommentare eingeschlossen. Gedacht für ein Programm, das eine eigene Sprache auf einem Kopf
installieren will, den ProScript belegt — etwa ein Brainfuck-Interpreter, dessen Regeln sonst mit `+`,
`[` oder `<` kollidieren und überschattet würden.

## Grenzen, ehrlich benannt

**Verschachtelung.** Eine Regel, deren Makro einen Slot-Key über die Aktivierung fremden Codes hinweg braucht,
verschachtelt nicht. Die Keys sind global, die innere Aktivierung überschreibt sie:

| Konstrukt | verschachtelt? | warum |
| --- | --- | --- |
| `if` in `if` | ✅ | braucht nichts nach `_exec TRUE_M`; `RUNIF`/`RUNELSE` sind nach jedem `if` beweisbar 0 |
| `if` in `while` | ✅ | `while` hat sein eigenes `WBODY_M` |
| `for` in `while` | ✅ | `for` fasst `ITBODY` an, nicht `EVAL_M`/`WBODY_M` des `while` |
| `while` in `for` | ✅ | Spiegelbild des obigen |
| `while` in `while` | ❌ | das innere überschreibt `EVAL_M`/`WBODY_M`, die das äußere je Iteration noch braucht |
| `for` in `for` | ❌ | `ITID`/`ITREM`/`ITCUR`/`ITSEQ` sind globales Scratch |

Die allgemeine Auflösung wären frame-lokale Slot-Keys (Makro-Hygiene, konzept.md §5.4); bis dahin gilt die
Faustregel: ein Schleifen-Konstrukt pro Verschachtelungsebene, `for` und `while` dürfen frei gemischt werden.

**Skalare haben Länge 1.** `for x in 5 do …` läuft genau eine Iteration und scheitert dann an `_nth`.
Dokumentiert, nicht abgefangen.

**`while` braucht seinen eigenen Rumpf-Slot.** Teilte es sich `TRUE_M` mit `if`, führte die Schleife ab der
zweiten Runde den if-Zweig statt ihres eigenen Rumpfes aus und terminierte nicht — der Rumpf-Slot heißt
deshalb `WBODY_M`, nicht `TRUE_M`. Dieselbe Falle trifft jedes neue Konstrukt, das einen existierenden
Slot-Key wiederverwendet.

**Ein Kopf, viele Regeln — solange der Parser sie unterscheiden kann.** Regeln auf demselben Token
koexistieren, wenn ein Token sie trennt (`if`, `[`). Eine neue Regel, die das nicht tut, überschattet die
alte still, bis `_unrule` sie zurücknimmt. Eine Sprache, die einen ProScript-Kopf anders belegen will,
entlädt ProScript besser vorher (`UNLOAD_PROSCRIPT`).

**`//` braucht sein Leerzeichen.** Ein Terminal ist ein Whitespace-Chunk — `//x` ist ein Wort, kein
Kommentar. Dieselbe Regel gilt für `" "` und `" + "`.
