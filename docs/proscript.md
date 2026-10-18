# ProScript — von oben nach unten gelesen

Protos startet als Dictionary und 22 Kern-Instruktionen. Alles, was man *Syntax* nennen würde — Zuweisung,
Arithmetik, Vergleich, `if`, `while`, `for`, Listen-, String- und Char-Literale, sogar Kommentare — kommt aus
`examples/proscript.prs`, einem gewöhnlichen Protos-Programm (v5, rund 320 Zeilen), das seine Patterns in einer
EBNF-Notation schreibt, die `examples/ebnf.prs` installiert. Dieses Dokument geht beide Dateien der Reihe nach
durch und erklärt, warum jede Schicht dort steht, wo sie steht.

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
_register → Kommentar-Regeln → EBNF laden → rule … prec … run → Block-Literal → unit → Statement-Trenner `;`
                → run → print → Assign → String → Char → Import
                → _typeof-Id-Aliase → Arithmetik/Bitwise → unäres Minus/~/Klammern → Increment
                → Bool-Primitive → While → if / if-else → _isneg → not → Vergleiche (danach _isneg weg)
                → Logik (and/or) → Listen-Literal → Länge → Lesezugriff → Schreibzugriff → for → until
                → `+` auf Sequenzen → UNLOAD_PROSCRIPT
```

Jede Schicht darf nur benutzen, was schon über ihr steht. `<=` darf `_isneg` schreiben, weil die
`_isneg`-Regel bereits installiert ist; `UNTIL_M` darf `while … do` schreiben, weil `while` es ist. Verschiebt
man einen Block nach oben, hört er auf zu funktionieren — nicht mit einem Syntaxfehler, sondern indem er
still eine Grammatik einfriert, der die benötigte Regel fehlt.

Ein Pattern-Rumpf ist ein Ausdruck (ADR 0074), eine Regel schreibt ihn also direkt als `run { … }`. Ein
eigener Name (`WHILE_M`, `FOR_M`, …) steht nur dort, wo der Rumpf **mehr als einen Ausdruck** braucht: `while`,
`if`/`else`, `_isneg`, `and`/`or`, `for`, `until`, `+` auf Sequenzen. Arithmetik, Vergleiche, `not`, `print`,
`import` und die Listen-Regeln stehen inline. Die benannten Rümpfe sind mehrzeilige `{ … }`-Blöcke; nur die
Blockregel selbst kann das nicht, sie *ist* die Regel, die `{ … }` installiert.

**Namen.** Interne Keys sind GROSS und ausgeschrieben (`LEFT`, `CONDITION`, `RESULT`), Makros heißen `X_M`, `_`
hält ein Leerzeichen. Eine Regel-Aktivierung hat ihre Slots für sich, ein `{ … }` und `local` seine Keys
(ADR 0101/0102) — zwei Regeln dürfen also dieselben Namen benutzen, und jede tut das auch. Eine Ausnahme:
eine Regel, die einen **vom Aufrufer genannten** Key schreibt (`=`, `+=` …, `local`, `delete`, `++`/`--`,
`a [ i ] = v`, `for`), löst diesen Key von ihrer eigenen Aktivierung aus auf. Hieße ihr Slot wie die Variable
des Aufrufers, schriebe sie in den Slot. Ihre Slots und Locals tragen deshalb ein `_` davor (`_TARGET`,
`_INDEX`), ein Präfix, das kein Programm benutzt und das nie mit einem (kleingeschriebenen) Kern-Op kollidiert.

Ab der Zeile `rule … prec … run` sieht jede Regel gleich aus:

```
rule ebnf <EBNF-Pattern> end
prec <n> run <Rumpf>
```

Die Ausschnitte unten zeigen sie meist in einer Zeile; die Quelle bricht vor `prec` um, was geht, weil `prec`
ein Terminal ist, das über den Zeilenumbruch gesehen wird (konzept.md §1.3a).

## Präzedenz-Karte

Höher bindet stärker. Bitwise sitzt **über** der Arithmetik, bewusst — das vermeidet Cs `a & 3 == 1`-Falle.

| prec | Regeln |
| --- | --- |
| 100 | `rule … prec … run`, `if … then … else`, `while … do`, `for … in … do` |
| 95 | `/* … */`, `//`, `ebnf … end`, `unit`, `" … "`, `' … '`, `run`, `import`, `input`, `delete` |
| 92 | `a [ i ]` |
| 91 | `++x`, `--x`, `x++`, `x--` |
| 90 | `( … )`, `{ … }`, `[ … ]` |
| 85 | `lengthof`, `typeof`, `toint`, `tofloat`, `tochar`, `readfile` |
| 81 / 80 | `~`, unäres `-`, `until`, `until … step` |
| 72 / 71 / 70 | `&`, `^`, `\|` |
| 61 / 60 | `*` `/` `%`, `+` `-` |
| 50 | `==` `!=` `<` `>` `<=` `>=` (`==`/`!=` elementweise auf Sequenzen) |
| 45 | `a [ i ] = v` |
| 40 | `print`, `writefile … to` |
| 33 | `_isneg` |
| 32 / 31 / 30 | `not`, `and`, `or` |
| 10 | `=`, `+=` `-=` `*=` `/=` `%=` `&=` `\|=` `^=` |
| 5 | `_register` |
| 0 | `;` |

Die Literal-Regeln (95) sind ein Sonderfall: es sind nud-Regeln, deren Head das führende Terminal ist und
deren einziger Slot beidseitig von Terminals eingezäunt ist. Es gibt nichts, womit sie konkurrieren, die Zahl
ist also **inert** — gemessen, nicht angenommen. 95 steht trotzdem da, weil es die Konvention für primäre
Ausdrücke ist.

## `_register` — jede Regel merkt sich

```
_store PROSCRIPT_RULES EMPTY_LIST
_store PROSCRIPT_RULES _append PROSCRIPT_RULES _rule 5 _pattern _word _register _bind RULE _end
_macro
    _store PROSCRIPT_RULES _append PROSCRIPT_RULES RULE
    RULE
_end
```

Ein `_rule` liefert die installierte Regel als Wert (konzept.md §3.1, ADR 0089). `_register` ist ein
Präfix, das diesen Wert an `PROSCRIPT_RULES` anhängt und ihn unverändert weiterreicht — `R = _register _rule …`
hält also dieselbe Regel. `_register` registriert sich selbst als erste; danach stehen nur noch die zwei
Kommentar-Regeln ausdrücklich dahinter. Jede spätere Regel registriert die `rule … prec … run`-Schicht für
sie (siehe unten). Unter ProScript ist `_register` ein reserviertes Wort.

Die Liste ist das, was `UNLOAD_PROSCRIPT` am Dateiende zurücknimmt.

## Kommentare kommen zuerst

```
_register _rule 95 _unit _quote _word /* _bind COMMENT _word */ _end _macro _end
_register _rule 95 _unit _quote _word // _bind COMMENT EOL _end _macro _end
```

**Beide** Kommentarformen sind seit `T-008` Regeln; im Interpreter steht keine mehr. `/*`, `*/` und `//`
sind gewöhnliche Terminals, die diese zwei Zeilen mitbringen. Sie sind gewöhnliche Terminals, die diese Regel
`_quote` (konzept.md §3.4a) reicht der Regel die rohe Spanne zwischen ihren Delimitern. Das Makro ist das
leere `_macro _end` — es wirft den Slot weg und reduziert zu nil, was einen Kommentar zu einem Ausdruck
macht, der zu nichts auswertet.

Der Zeilenkommentar schliesst auf **`EOL`** — dem vorbelegten Schlüssel, der den Zeilenumbruch hält
(konzept.md §1.3a, ADR 0081). Das Eingabeende zählt als Zeilenende (ADR 0088), ein Kommentar in der
letzten Zeile braucht also keinen Umbruch dahinter. Und weil ein Terminal ein Whitespace-Chunk ist, braucht
`//` das Leerzeichen dahinter: `//x` ist ein Wort.

**`_unit`** (ADR 0082) markiert beide Regeln als Statement: sie beenden eine Unit und dürfen eine
beginnen. Darum darf ein Kommentar direkt hinter einem fertigen
Statement stehen, ohne `;`. `X = 1 /* … */` ist zwei Units, kein Trailing-Token.

Das Pattern ist ein **nackter** `_quote` — kein `_pattern … _end`-Wrapper. `_rule <prec>` akzeptiert ein
`_opt`/`_rep`/`_quote` direkt als sein ganzes Pattern (konzept.md §3.2); ein `_quote` installiert, weil sein
öffnendes Terminal der Head ist, ein `_opt`/`_rep` allein könnte es nicht (kein Kopf-Terminal, ADR 0094).

Die Kommentar-Regeln sind die einzigen ProScript-Regeln in Kern-Schreibweise, mit `_word`-Terminals
(`_word /*` … `_word */`): sie stehen vor `ebnf.prs`, damit schon die Banner-Kommentare über dem EBNF-Import
parsen.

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

## EBNF laden

```
_read EBNF _word ebnf.prs
_exec EBNF
```

Bevor ProScript seine erste eigene Syntax-Regel schreibt, holt es sich eine Notation für Patterns:
`examples/ebnf.prs`, ein eigenständiges Programm aus reinen Kern-Befehlen. Es lädt mit und ohne ProScript
(`examples/ebnf-demo.prs` benutzt es ohne) und gehört nicht zum Interpreter (ADR 0098). Seine eigenen
Kommentare (`; …`) sind eine Regel, die es am Anfang installiert und am Ende mit `_unrule` wieder zurücknimmt.

### Die Notation

`ebnf <Elemente> end` ist ein Ausdruck, der einen **Pattern-Wert** liefert — dasselbe, was
`_pattern … _end` liefert, nur in einer Schreibweise, die man lesen kann:

| EBNF | Kern | Bedeutung |
| --- | --- | --- |
| `X` (nacktes Wort) | `_bind X` | Wert-Slot |
| `" x "` oder `' x '` | `x` | Terminal |
| `eol` | `EOL` | Zeilenende als Terminal |
| `( … )` | — | Gruppe, spliced in die umgebende Folge |
| `[ … ]` | `_opt … _end` | optional |
| `{ … }` | `_rep … _end` | null- oder mehrmals |
| `key X` | `_bindkey X` | Slot bindet den Bezeichner (lvalue) |
| `macro X` | `_bindmacro X` | Slot verlangt einen Makro-Wert |
| `char X` | `_bindchar X` | Slot verlangt einen char |
| `defer X` | `_binddefer X` | geparst, aber unausgewertet (konzept.md §3.4b) |
| `body X` | `_bindbody X` | Folge von Units bis zum nächsten Terminal (konzept.md §3.4c) |
| `collect X` | `_collect _bind X` | sammelt jeden Treffer in eine Liste |
| `quote O X C` | `_quote O _bind X C _end` | rohe Spanne zwischen den Terminals `O` und `C` |

`' x '` gibt es, damit ein Terminal `"` schreibbar ist: `' " '`. Die Slot-Sorten-Wörter (`key`, `macro`,
`quote`, …) und `eol` sind innerhalb von `ebnf … end` reserviert.

### Der Scope

`ebnf` ist eine `_quote`-Regel bis zum Wort `end`: sie schneidet den Quelltext roh heraus, ohne ihn zu
parsen. `EBNF_M` legt dann vierzehn Regeln für die Elemente oben über die laufende Grammatik, parst den Text
in `<<ebnf … ebnf>>` geklammert mit `_exec` und nimmt alle vierzehn mit `_unrule` wieder zurück. `( )`, `[ ]`,
`{ }` und `" "` bedeuten EBNF also **nur innerhalb** von `ebnf … end`; als jüngere Regeln überschatten sie dort
ProScripts gleichnamige Regeln (konzept.md §3), ausserhalb gilt wieder die umgebende Grammatik.

Getragen wird das von drei Kern-Eigenschaften der Pattern-Elemente: eine Liste spliced und ein Key-Wert ist
ein Slot (ADR 0095), `_bind* _get X` benennt einen Slot erst zur Auswertungszeit (ADR 0096), und `_bindraw`
liest ein Wort, ohne es zu dereferenzieren. Jede Element-Regel baut so aus den rohen Wörtern genau das
Kern-Element der Tabelle.

## `rule … prec … run` — Regeln definieren

```
_register _rule 100 ebnf " rule " PATTERN " prec " PRECEDENCE " run " macro BODY end
_macro
    _register _rule PRECEDENCE PATTERN BODY
_end
_register _rule 100 ebnf " rule " PATTERN " prec " PRECEDENCE " assoc " " right " " run " macro BODY end
_macro
    _register _ruleright PRECEDENCE PATTERN BODY
_end
```

Die erste Anwendung von `ebnf`, noch in Kern-Schreibweise installiert. `PATTERN` ist ein gewöhnlicher Wert-Slot,
der den Pattern-Wert eines `ebnf … end` nimmt; `BODY` verlangt einen Makro-Wert. Zwei Regeln auf dem Kopf
`rule` bilden eine Gruppe (ADR 0093), die sich hinter der Präzedenz an `assoc` oder `run` scheidet:
`assoc right` installiert über `_ruleright`. Beide Rümpfe stecken die neue Regel in `_register` — jede
ProScript-Regel ab hier landet dadurch in `PROSCRIPT_RULES`, ohne dass sie es selbst schreiben muss.

`run` ist hier ein Terminal der Definition und weiter unten zusätzlich ein Ausdrucks-Präfix
(`run <Makro>`). Das kollidiert nicht: nach `prec 95` ist der Präzedenz-Slot fertig geparst, und `run` ist
keine led-Regel, die ihn verlängern könnte — also greift das Terminal.

## Ausdrucks-Block `{ … }` (Makro-Literal)

```
rule ebnf " { " body BODY " } " end prec 90 run _macro BODY _end
```

`{ … }` ist Zucker für `_macro … _end`: der `body`-Slot liest *Units* bis zu seinem `}` und bindet die Slice
als Makro (konzept.md §3.4c), und das Makro reduziert zu genau diesem Makro — dieselbe Bewegung, die die
Klammer-Regel weiter unten für `( … )` macht. Ein Block ist damit speicher- und übergabefähig: `x = { a + 1 }`
legt ein Makro in `x`, `run x` führt es aus. Diese Regel selbst kann `{ … }` noch nicht für ihren eigenen Rumpf
benutzen — sie *ist* die Regel, die es installiert — und bleibt beim nackten `_macro … _end`.

Er sitzt so früh, weil jede Schicht darunter ihn benutzt: `run { … }` ist die Standardform eines Rumpfs.

**Ein Block ist ein Rumpf, keine Klammer** (ADR 0085). In einem Rumpf hat der Zeilenumbruch nichts über sich,
er beendet also die Unit — ein Statement pro Zeile, ohne `;`, und die Unit-Level-Policy greift darin genau wie
auf Top-Level:

```
if C > 3 then {
    print 100
    print 200 /* Kommentar ohne Trenner, wie auf Top-Level */
    D = 9
    - 1              /* eigene Unit, keine Subtraktion */
    print D
}
```

**Was nicht geht:** ein `{ … }`-Rumpf auf eine Grammatik bauen, die es zur Definitionszeit noch nicht gibt.
Ein `{ … }` wird eifrig geparst, weil sein Ende nur durch Parsen zu finden ist — *ein Rumpf, den man parsen
muss, um sein Ende zu finden, hat eine eingefrorene Grammatik* (ADR 0080). `_macro … _end` ist davon
ausgenommen, weil es rein lexikalisch gefangen wird.

## Unit-Marke `unit`

```
rule ebnf " unit " PATTERN end prec 95 run { _unit PATTERN }
```

Ein Präfix auf einem Pattern-Wert: `rule unit ebnf … end prec … run …` markiert die neue Regel als Statement
(ADR 0082) — sie beendet eine Unit und darf eine beginnen, wie die Kommentar-Regeln. ProScript selbst benutzt
es nicht; es steht für Programme da, die eigene Statement-Regeln schreiben.

## Statement-Trenner `;`

```
rule ebnf FIRST " ; " [ REST ] end prec 0 assoc right run { REST }
```

`a ; b ; c` verkettet Ausdrücke innerhalb *einer* Unit; das Ergebnis ist der letzte, wie Cs Komma-Operator.
Rechtsassoziativ, `a ; b ; c` gruppiert also als `a ; (b ; c)`, und der rechte Slot parst beim `loosest` floor.

Der rechte Operand ist optional (`[ … ]`, konzept.md §3.4), FOLLOW-gegatet auf das Unit-Ende: `a ; b ;` parst,
statt ein ParseError zu sein. Fehlt `REST`, bindet er `Nil`, und die Unit selbst wertet zu `Nil` aus — ein
trailing `;` verwirft den Wert von `a ; b`.

**Wo es nicht funktioniert:** nach einer Core-Op. Eine Core-Op beendet ihre eigene Unit per Arität (konzept.md
§1.4); `; …` dahinter ist eine frische Unit mit nichts zu ihrer Linken. Dieselbe Klasse trifft `_rule`/
`_ruleright`, seit sie selbst Core-Ops sind.

**Wofür `;` da ist:** zwei Statements in *eine Zeile* schreiben — die eine Aufgabe, die kein Zeilenumbruch
übernehmen kann. Und `( … )` ist ein gewöhnlicher Wert-Slot, kein Rumpf — dort trennt nur `;`.

## Makro-als-Ausdruck (`run`)

```
rule ebnf " run " macro MACRO end prec 95 run { _exec MACRO }
```

`run` hebt das Ergebnis-Register eines Makros in Ausdrucksposition — so, wie `a + b` das Ergebnis von `_add`
einfängt. Das macht ein Makro-Resultat komponierbar: `x = run inc`. `MACRO` ist ein `macro`-Slot: `run`
erwartet einen Makro-Wert, und das steht an der Slot-Stelle selbst — Deref plus Tag-Check (konzept.md §3.3,
ADR 0065).

## `print` Expression

```
rule ebnf " print " VALUE end prec 40 run { _print VALUE }
```

Ein dünner Ausdrucks-Wrapper um die Core-Op `_print`, damit `print x` in einem Rumpf oder einer
Statement-Kette stehen kann. `_print` kennt keinen automatischen Zeilenumbruch. prec 40 sitzt über den
Logik-Operatoren, aber unter Arithmetik und Vergleich, sodass `print a + b` und `print a == b` das Erwartete
drucken.

`_print` liefert den gedruckten Wert (ADR 0072) — der REPL unterdrückt das doppelte Echo selbst (siehe
`bin/main.ml`, `show`); die Sprache kennt dafür keinen Sonderfall.

### `input`, `readfile`, `writefile`

```
rule ebnf " input " end prec 95 run { _input }
rule ebnf " readfile " PATH end prec 85 run { _read TEXT PATH ; _del TEXT }
rule ebnf " writefile " TEXT " to " PATH end prec 40 run { _write TEXT PATH }
```

Die übrigen IO-Ops als Ausdrücke; alle drei liefern den Text. `input` ist ein Terminal ohne Slot und liest
eine Zeile als String — eine Zahl daraus macht `toint`/`tofloat`. `_read` braucht einen Zielkey, also liest
`readfile` in den Scratch-Key `TEXT` und räumt ihn mit `_del` wieder weg: `_del` liefert den verdrängten
Wert, also genau den gelesenen Text. Damit geht die Herkunft verloren, die `_read` unter dem Key notiert
(§6.5) — ein per `readfile` gelesener und dann ge-`_exec`-ter Text löst relative Pfade gegen das Verzeichnis
des laufenden Stroms auf, nicht gegen seine eigene Datei. Wer das braucht, nimmt `_read` direkt.
`writefile` hält die Reihenfolge des Kerns (Text vor Pfad); prec 40 wie `print`, sodass `writefile s + t to p`
den ganzen Ausdruck schreibt. Pfade lösen wie bei `_read`/`_write` gegen die Datei des Stroms auf.

## Assign Expr

```
rule ebnf key _TARGET " = " _VALUE end prec 10 assoc right run { _store _get _TARGET _VALUE }
```

Mit `_store` geschrieben statt mit `=`, weil dies die Regel ist, die `=` installiert. `_TARGET` ist ein `key`-Slot,
bindet also den *Bezeichner* statt seines Werts (konzept.md §4.4, §3.3); `_VALUE` ist ein Wert-Slot mit genau
einem Deref. prec 10, nicht 0: prec 0 gehört dem Statement-Trenner, der loser binden muss als alles andere.

Der Rumpf ist ein einziger Ausdruck: `_store` liefert den gespeicherten Wert (ADR 0072), und ein Rumpf
reduziert zum Wert seiner letzten Unit (ADR 0073) — `a = b = 1` funktioniert also mit dieser einen Zeile.

### `delete`

```
rule ebnf " delete " key _NAME end prec 95 run { _del _get _NAME }
```

Das Gegenstück zur Zuweisung: `key`-Slot wie bei `=`, `_get` reicht den Bezeichner an `_del` durch. `_del`
liefert den verdrängten alten Wert, also ist `delete x` zugleich ein letzter Lesezugriff. Ein `local` löscht
es genauso — eine spätere Zuweisung an denselben Namen schreibt dann wieder in den äußeren Scope.

## String-Literal

```
rule ebnf quote ' " ' TEXT ' " ' end prec 95 run { TEXT }
```

Ein `quote`-Slot zwischen zwei `"`-Terminals: `" Hallo Welt "` reicht der Regel die rohe Spanne dazwischen als
String. Das Terminal `"` ist als `' " '` geschrieben, weil es innerhalb von `" … "` nicht stehen kann.

Die Regel steht erst **hinter** `=`: die Terminals in `ebnf … end` sind EBNF-Elemente, nicht ProScript-Strings,
die Regeldefinitionen darüber brauchen sie also nicht. Gebraucht wird sie ab `import` und von jedem Programm.

## Char-Literal

```
rule ebnf quote " ' " TEXT " ' " end prec 95 run { _char TEXT }
```

`' x '` ist ein einzelnes Zeichen: derselbe Quote wie beim String, dessen Inhalt `_char` zum char macht
(konzept.md §2, ADR 0091). Ein Inhalt, der nicht genau ein Zeichen ist, ist ein RunError. Ein char ist
kein int — `_typeof ' a '` ist 7 —, rechnet aber mit: `' a ' + 1` ergibt `b`, weil bei gemischter
Arithmetik der linke Operand die Form bestimmt (konzept.md §1.4).

## Import

```
rule ebnf " import " PATH end prec 95 run { _read IMPORT_TEXT PATH ; _exec IMPORT_TEXT ; _del IMPORT_TEXT }
```

`import " lib.prs "` lädt und treibt eine andere Protos-Quelle. Es gibt keine Kern-Instruktion dafür und
keinen `_load`-Opcode — es ist `_read` komponiert mit `_exec`, weshalb `import` in keiner Zeile OCaml
erscheint. `PATH` ist ein gewöhnlicher Wert-Slot: zum Zeitpunkt dieser Regel ist `" … "` ein ganz normaler,
wertliefernder Ausdruck, `import` bindet also, was auch immer als Ausdruck an seiner Stelle steht.

**`_exec`, nicht `run`.** `run`s Slot verlangt einen Makro-Wert; `_read` liefert einen String. Die Core-Op
`_exec` akzeptiert beides (konzept.md §6.5).

Drei Konsequenzen, die man kennen sollte:

- Die Grammatik, die eine importierte Datei installiert, bleibt installiert. Dict, Grammatik und
  Body-Id-Zähler sind geteilt, nicht gestapelt.
- **Keine Idempotenz.** Zweimal importiert ist zweimal ausgeführt.
- `IMPORT_TEXT` ist ein gewöhnlicher globaler Key, ein verschachtelter Import überschreibt ihn. Harmlos: `_read`
  ist fertig, bevor `_exec` läuft, und `_exec` dereferenziert den Wert einmal, bevor es treibt. Das
  nachgestellte `_del IMPORT_TEXT` ist Hygiene — sonst läge der volle Text jeder importierten Datei für immer im
  Dict.

Ein relativer Pfad löst gegen das Verzeichnis der importierenden Datei auf (ADR 0099). Fehler behalten ihre
Position: ein Token trägt seinen Quellennamen, ein Fehler in einer importierten Datei benennt also diese
Datei und ihre Zeile, nicht die des Importeurs (konzept.md §6.5).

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

Reine Zahlen-Aliase auf die `_typeof`-Id-Tabelle (konzept.md §2, ADR 0067) — SHOUTY geschrieben wie `MINUS_ONE`
weiter unten, weil eine nackte `nil`/`key`/`macro` hier wie ein Sort-Wort läse, obwohl die Pattern-Sprache
keine Sort-Wörter kennt. `T_CHAR` und `T_RULE` sind die Ids der Wertformen char und rule,
`T_SEQ` ist der Stride für rekursive Sequenz-Ids (`16 + <Element-Id>`), `T_STRING` der häufigste konkrete
Fall. Sie stehen so weit oben, weil sie nichts außer Zuweisung brauchen — die einzige Voraussetzung, die
bereits über ihnen installiert ist — und weil jede spätere Schicht sie potenziell zum Debuggen braucht.

`_typeof x` nimmt genau einen Operanden (ADR 0078).

### `typeof`, `toint`, `tofloat`, `tochar`

```
rule ebnf " typeof " VALUE end prec 85 run { _typeof VALUE }
rule ebnf " toint " VALUE end prec 85 run { _int VALUE }
rule ebnf " tofloat " VALUE end prec 85 run { _float VALUE }
rule ebnf " tochar " VALUE end prec 85 run { _char VALUE }
```

Präfix-Wrapper um die Kern-Ops, prec 85 wie `lengthof`: sie binden fester als jede Arithmetik, also wandelt
`toint " 42 " + 1` vor dem Addieren und `tofloat a / b` erzwingt eine Float-Division. Die Semantik ist die
des Kerns (konzept.md §1.4): `toint` trunkiert Richtung Null, macht aus einem char seinen Codepoint und
parst einen String; `tochar` nimmt einen Codepoint oder einen einelementigen String. `typeof` vergleicht man
gegen die Aliase oben (`typeof s == T_STRING`); eine Liste ist `T_SEQ`, unabhängig von ihren Elementen.

## Arithmetik-/Bitwise-Regeln

```
rule ebnf LEFT " + " RIGHT end prec 60 run { _add LEFT RIGHT }
rule ebnf LEFT " - " RIGHT end prec 60 run { _sub LEFT RIGHT }
rule ebnf LEFT " * " RIGHT end prec 61 run { _mul LEFT RIGHT }
rule ebnf LEFT " / " RIGHT end prec 61 run { _div LEFT RIGHT }
rule ebnf LEFT " % " RIGHT end prec 61 run { _mod LEFT RIGHT }
rule ebnf LEFT " | " RIGHT end prec 70 run { _or LEFT RIGHT }
rule ebnf LEFT " ^ " RIGHT end prec 71 run { _xor LEFT RIGHT }
rule ebnf LEFT " & " RIGHT end prec 72 run { _and LEFT RIGHT }
```

Acht Regeln, jede ein einziger Ausdruck über der passenden Core-Op.

`LEFT` und `RIGHT` sind nicht vorbelegt — sie bekommen erst Sort und Wert, wenn eine dieser Regeln sie als
Wert-Slot bindet (konzept.md §3.3, ADR 0065). `_add LEFT RIGHT` **schreibt nirgendwo zurück** (ADR 0072): es
berechnet und liefert, `LEFT`/`RIGHT` bleiben Scratch.

```
_store MINUS_ONE _sub 0 1
rule ebnf " - " VALUE end prec 80 run { _mul VALUE MINUS_ONE }
rule ebnf " ~ " VALUE end prec 81 run { _xor VALUE MINUS_ONE }
rule ebnf " ( " VALUE " ) " end prec 90 run { VALUE }
```

Ein negatives Literal lext nicht — ein Vorzeichen ist eine eigene Regel, kein Teil der Zahl (konzept.md
§1.3) — `MINUS_ONE` muss also aus dem Kern gebaut werden, bevor irgendeine Minus-Regel existiert:
`_sub 0 1` berechnet `-1`, und weil eine Rechen-Op nichts zurückschreibt (ADR 0072), legt `_store` es ab.
Unäres `-` und `~`
sind danach reine Ausdrucksregeln: `-x` ist `x * -1`, `~x` ist `x xor -1` (Zweierkomplement). Die
Klammer-Regel reduziert zu ihrem Inhalt, dieselbe Bewegung wie beim Block-Literal.

## Increment/Decrement

```
rule ebnf " ++ " key _NAME end prec 91 run { _store _get _NAME ( _get _NAME + 1 ) }
rule ebnf " -- " key _NAME end prec 91 run { _store _get _NAME ( _get _NAME - 1 ) }
rule ebnf key _NAME " ++ " end prec 91 run { local _OLD = _get _NAME ; ++ _get _NAME ; _OLD }
rule ebnf key _NAME " -- " end prec 91 run { local _OLD = _get _NAME ; -- _get _NAME ; _OLD }
```

Eine Rechen-Op schreibt nicht zurück (ADR 0072), also speichert `++x` ausdrücklich: `_store` auf `_get _NAME ( _get _NAME + 1 )` — die Klammern sind **Pflicht**, nicht Stil: ein Operand ist genau
ein Nud-Atom (ADR 0075), `_store _get _NAME _get _NAME + 1` würde also nur `_get _NAME` an den `+`-Operanden
übergeben, nicht die ganze Summe.

Postfix (`x++`) merkt sich den alten Wert in einem `local` des Regelrumpfs und liefert ihn nach dem
Inkrement.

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
    CONDITION = run CONDITION
    _whilenot0 CONDITION {
        run BODY
        CONDITION = run CONDITION
   }
}
rule ebnf " while " defer CONDITION " do " macro BODY end prec 100 run WHILE_M
```

Es gibt keine Verzweigungs-Instruktion; `while` ist eine strukturierte Zählschleife über der einzigen
Kern-Primitive dafür, `_whilenot0` (konzept.md §6.1/§6.2). `CONDITION` ist ein `defer`-Slot: die Bedingung wird als
Makro eingefroren und **pro Iteration** neu über `run` aktiviert, statt einmalig ausgewertet zu werden.
`BODY` ist ein eigener Rumpf-Slot, kein geteilter — würde `while` sich einen Slot mit `if` teilen, würde
jede zweite Iteration den falschen Rumpf laden (siehe „Grenzen" unten).

Der Klammer-Kommentar im Bannernamen der Quelle (*„einziger whilenot0 user"*) markiert, dass jede spätere
Schleife (`for`) bewusst **nicht** über `while` geschrieben ist, sondern direkt über `_whilenot0` — sonst
teilten sich verschachtelte Konstrukte dieselben globalen Slots.

## If / If-else — zwei Überladungen von `if`

```
IF_M = {
    RESULT = NIL
    RUNIF = CONDITION
    _whilenot0 RUNIF {
        RUNIF = false
        RESULT = _exec THEN_BODY
    }
    RESULT
}
IF_ELSE_M = {
    RUN_ELSE = true
    RUNIF = CONDITION
    _whilenot0 RUNIF {
        RUNIF = false
        RUN_ELSE = false
        RESULT = _exec THEN_BODY
    }
    _whilenot0 RUN_ELSE {
        RUN_ELSE = false
        RESULT = _exec ELSE_BODY
    }
    RESULT
}
rule ebnf " if " CONDITION " then " macro THEN_BODY end prec 100 run IF_M
rule ebnf " if " CONDITION " then " macro THEN_BODY " else " macro ELSE_BODY end prec 100 run IF_ELSE_M
```

Zwei Regeln auf demselben Kopf `if`: sie bilden eine Gruppe (konzept.md §3, ADR 0093). Bis `then … ` sind
ihre Patterns gleich und werden einmal geparst; dahinter entscheidet ein Token — steht `else`, gilt die
zweite, sonst endet die erste. Der geteilte Rumpf-Slot `THEN_BODY` ist dabei verankert wie vor einem
terminal-geführten `[ … ]`. `else` darf auf der nächsten Zeile stehen, weil ein Terminal über den Umbruch
gesehen werden darf (konzept.md §1.3a).

Beide liefern den Wert des gewählten Zweigs in `RESULT`, als bewusste letzte Zeile — ohne sie reduzierte
das Makro zum `nil` der Schleife davor. Ein `if` ohne `else`, dessen Bedingung falsch ist, liefert `nil`.

Die Makros benutzen `_whilenot0` **direkt**, nicht `while … do`: `while` läuft selbst über `WHILE_M`, das
`CONDITION`/`CONDITION`/`BODY` global teilt — ein `if` im Rumpf eines `while` würde dieselben Slots klobbern, wenn
es dieselbe Maschinerie benutzte. `RUNIF`/`RUN_ELSE` sind eigene Schleifen-Keys, gerade weil die Makros Code
aktivieren (`THEN_BODY`/`ELSE_BODY`), den sie nicht kontrollieren — jede Arithmetik darin darf `CONDITION` verwüsten,
ohne die eigene Schleifenbedingung zu berühren.

## `_isneg`-Helfer (einziger `_whileneg`-Nutzer)

```
ISNEG_M = {
    RESULT = false
    _whileneg VALUE {
        VALUE = 0
        RESULT = true
    }
    RESULT
}
ISNEG_RULE = _rule 33 ebnf " _isneg " VALUE end { run ISNEG_M }
…
_unrule ISNEG_RULE
```

Die Einmal-Schleife als Kontrollstruktur (konzept.md §6.2): der Default `RESULT = false` deckt „Schleife startet
nie" (`VALUE >= 0`), der Rumpf — der `VALUE` sofort auf einen nicht-triggernden Wert setzt, also `break`t — deckt
„Schleife startet einmal" ab. Die **letzte Zeile ist `RESULT`**, bewusst: ohne sie würde `ISNEG_M` zum `nil`
des `_whileneg` davor reduzieren.

Die Regel ist **intern**: sie existiert nur, damit die Vergleiche `<`/`<=`/`>`/`>=` unten sie ohne
Duplikation schreiben können. Sie ist deshalb mit der Core-Op `_rule` installiert statt mit `rule … run`, also
nicht registriert; ihr Wert steht in `ISNEG_RULE`, und
direkt nach den Vergleichen nimmt `_unrule ISNEG_RULE` sie zurück (konzept.md §3.1). Die Vergleichsrümpfe
haben die Grammatik zu ihrer Definitionszeit eingefroren und behalten `_isneg`; ein ProScript-Programm sieht
die Regel nicht.

## `not`-Regel

```
rule ebnf " not " VALUE end prec 32 run { if VALUE then { false } else { true } }
```

Ein einziger Ausdruck über `if`/`else`, das den Wert seines Zweigs liefert.

## Vergleichs-Regeln

```
rule ebnf LEFT " == " RIGHT end prec 50 run { not ( LEFT - RIGHT ) }
rule ebnf LEFT " != " RIGHT end prec 50 run { not not ( LEFT - RIGHT ) }
rule ebnf LEFT " < "  RIGHT end prec 50 run { _isneg ( LEFT - RIGHT ) }
rule ebnf LEFT " >= " RIGHT end prec 50 run { not _isneg ( LEFT - RIGHT ) }
rule ebnf LEFT " <= " RIGHT end prec 50 run { not _isneg ( RIGHT - LEFT ) }
rule ebnf LEFT " > "  RIGHT end prec 50 run { _isneg ( RIGHT - LEFT ) }
```

Alle sechs sind ein einziger Ausdruck, komponiert aus `not`, `_isneg` und der bereits installierten
Arithmetik. `==` ist „Differenz ist null", `!=` dessen
doppelte Negation (kanonisiert nonzero auf `1`), `<` ist „Differenz ist negativ", `>=` dessen Negation.

`<=`/`>` vertauschen die Operanden (`a <= b` ⇔ `b - a >= 0` ⇔ `not _isneg (b - a)`) statt mit einem `±1`-Trick
zu arbeiten — float-sicher. `RIGHT - LEFT` bindet die Slots `LEFT`/`RIGHT` der Subtraktion über Kreuz aus genau diesen
Keys; das ist sicher, weil ein Bind-Schritt alle Operanden liest, bevor er einen Slot schreibt (konzept.md §4.2).

## Logik, kurzschließend

```
AND_M = {
    RESULT = false
    if LEFT then {
        RESULT = not not run RIGHT
    }
    RESULT
}

OR_M = {
    RESULT = true
    if not LEFT then {
        RESULT = not not run RIGHT
    }
    RESULT
}

rule ebnf LEFT " and " defer RIGHT end prec 31 run AND_M
rule ebnf LEFT " or "  defer RIGHT end prec 30 run OR_M
```

`and`/`or` benutzen `if` **als Statement**: sein Wert wird nicht gelesen, `AND_M`/`OR_M` schreiben ihr
Ergebnis selbst in `RESULT` und geben `RESULT` als eigene letzte Zeile zurück — das deckt auch den Fall ab, in dem
der Zweig gar nicht läuft.

Der rechte Operand kommt über einen `defer`-Slot in `RIGHT` (konzept.md §3.4b) und läuft **nur**, wenn der linke die
Antwort offenlässt — echtes Short-Circuit. `not not run RIGHT` kanonisiert einen beliebigen nonzero-Rückgabewert
auf `0`/`1`, bevor er `RESULT` erreicht.

`and`/`or` sind die einzige Stelle in der Datei, an der `if` innerhalb eines anderen mehrzeiligen Makros
aktiviert wird, statt nur an der Oberfläche zu stehen — möglich, weil `AND_M`/`OR_M` `RESULT` und nicht `LEFT` als
eigenen Ergebniskey benutzen und `if`s eigene Scratch-Keys (`RUNIF`/`RUN_ELSE`) davon unberührt bleiben.

## Listen-Literal

```
rule ebnf " [ " [ collect ITEMS { " , " collect ITEMS } ] " ] " end prec 90 run { ITEMS }
```

`collect`-Slots sammeln eine variable Anzahl Werte zu einer `listof nil` (konzept.md §3.4, ADR 0065).
Das Komma ist Pflicht-Trenner (ADR 0068): optional ein erster Wert, dahinter beliebig viele `, Wert`-Paare.
Die EBNF-Klammern `[ ]` und `{ }` stehen hier neben den Terminals `" [ "`/`" ] "` — im Scope sind das zwei
verschiedene Dinge. `[ ]`,
`[ a ]` und `[ a, b ]` sind gültig; `[ a b ]` und `[ a, b, ]` sind ParseErrors. Der Rumpf reduziert zu `ITEMS`
selbst — ein Literal ist ein Ausdruck mit einem Wert, nicht nur eine Deponierung.

## Listen-Länge

```
rule ebnf " lengthof " SEQUENCE end prec 85 run { _len SEQUENCE }
```

`_len` ist ein Rechner (ADR 0072) und berührt `SEQUENCE` nicht.

`SEQUENCE` ist ein Wert-Slot (nil), kein `collect` (listof nil): Präzision gehört dorthin, wo eine Sequenz
*gebaut* wird, nicht wo sie gelesen wird (konzept.md §1.4/§4.4, ADR 0063/0064). `lengthof " abc "` funktioniert
deshalb genauso wie `lengthof [ 1 2 3 ]` — ein String ist der char-Fall der Sequenz.

## Listen-Lesezugriff

```
rule ebnf SEQUENCE " [ " INDEX " ] " end prec 92 run { _nth SEQUENCE INDEX }
```

`_nth` ist ebenfalls ein Rechner, `SEQUENCE` bleibt unangetastet. Die
Präzedenz (92) muss stärker binden als jeder Operator, sonst faltete `a [ j ] > a [ j + 1 ]` falsch, weil `>`
ebenfalls bei 50 steht und `RIGHT` nur `a` bände.

## Listen-Schreibzugriff `a [ i ] = v`

```
rule ebnf key _NAME " [ " INDEX " ] " " = " _VALUE end prec 45 run { _setnth _get _NAME INDEX _VALUE ; _VALUE }
```

`_setnth` ist der eine Rechner-artige Op, der seinen Write-Back **behält** (ADR 0078): es mutiert die
*benannte* Liste, im Unterschied zu `_append`, das nur eine neue konstruiert (siehe „Iteration" unten). Genau
deshalb braucht dieser Rumpf die zweite Zeile `; _VALUE`: `_setnth` selbst liefert nicht den neuen Wert,
sondern den **alten, verdrängten** (ADR 0072/0078) — würde der Rumpf beim `_setnth`
enden, gäbe `a [ i ] = v` also den vorherigen Inhalt von `a[i]` zurück statt `v`. Das nackte `_VALUE` am
Ende ist deshalb kein Stil, sondern die einzige Stelle, an der der neue Wert überhaupt noch verfügbar ist.

`_NAME` ist ein `key`-Slot: der Setter braucht ein **lvalue**, weil `_setnth` in den Namen zurückschreibt.
Getter und Setter sind zwei Überladungen der led-Regel auf `[` (konzept.md §3, ADR 0093): bis `]` gleich,
dann entscheidet `=`. Die Gruppe faltet mit ihrer höchsten Präzedenz, der des Getters (92); wählt sie den
Setter (45) in einem Kontext, der fester bindet, ist das ein ParseError. Weil `=` als Terminal über einen
Umbruch gesehen wird, setzt eine Zeile, die mit `=` beginnt, ein vorangehendes `a [ i ]` fort.

## Iteration `for … in … do`

```
FOR_M = {
    _INDEX = 0
    ITREM = lengthof _SEQUENCE
    _whilenot0 ITREM {
        _ELEMENT = _SEQUENCE [ _INDEX ]
        _store _get _NAME _ELEMENT
        run _BODY
        ++ _INDEX
        -- ITREM
    }
    _SEQUENCE
}
rule ebnf " for " key _NAME " in " _SEQUENCE " do " macro _BODY end prec 100 run FOR_M
```

Kein neuer Opcode: eine Zählschleife aus `_whilenot0` plus den beiden Zugriffsregeln direkt darüber, dieselbe
Bewegung wie bei `if`. `ITREM` zählt die Restlänge herunter *und* ist der Schleifen-Key. `_store _get _NAME
_ELEMENT`, nicht `_NAME = …`: `_NAME` ist key-typisiert und hält den *Namen* der Laufvariable, eine Zuweisung
bände `_NAME` selbst statt in den benannten Key zu schreiben.

**Deliberate letzte Zeile: `_SEQUENCE`.** Der Quell-Kommentar sagt es direkt — ohne sie würde `for` unter ADR 0073
zum `Nil` der `_whilenot0`-Schleife reduzieren; die bewusste letzte Zeile lässt `for` stattdessen zu seiner
eigenen Sequenz reduzieren, komponierbar wie jedes andere Listen-Literal.

`_whilenot0`, nicht `while … do`: `while` teilt sich `CONDITION`/`CONDITION`/`BODY` global über `WHILE_M`, ein
`while` im `for`-Rumpf wäre sonst mit `for`s eigener Schleife verschränkt.

## `until`-Ausdruck

```
UNTIL_M = {
    RANGE = [ ]
    UCUR = START
    while UCUR < LIMIT do {
        RANGE = _append RANGE UCUR
        ++ UCUR
    }
    RANGE
}
rule ebnf START " until " LIMIT end prec 80 run UNTIL_M
```

Diese Schicht ist vollständig in *Oberflächen*-Protos geschrieben (`[ ]`, `while … do`, `<`, `++`,
`_append`), jedes Stück davon installiert von einer Zeile weiter oben, und muss deshalb so spät stehen.

**`RANGE = _append RANGE UCUR`, nicht `_append RANGE UCUR` allein** — die zweite konkrete Illustration der
Rechner/Effekt-Op-Spaltung (ADR 0078): `_append` konstruiert eine *neue*, um eins längere Sequenz, schreibt sie
aber nirgends zurück; das Ergebnis wird explizit zugewiesen, genau wie `MINUS_ONE` weiter oben.

`1 until 5` baut `[ 1 2 3 4 ]` — halboffen, wie Kotlins. `START`/`LIMIT` sind Wert-Slots (nil); `RANGE` ist
reiner Rumpf-Scratch.

### `until … step`

```
rule ebnf START " until " LIMIT " step " STEP end prec 80 run UNTIL_STEP_M
```

Eine zweite Überladung mit gemeinsamem Präfix, wie `if … then` / `if … then … else`. Ein positiver Schritt
zählt aufwärts, solange `START < LIMIT`, ein negativer abwärts, solange `START > LIMIT` — `10 until 0 step - 3`
baut `[ 10 7 4 1 ]`, die Grenze bleibt in beide Richtungen ausgeschlossen. Ein Schritt gegen die Richtung
liefert die leere Liste, Float-Schritte gehen. Schritt `0` liefe endlos und ist deshalb ein RunError: der
Rumpf `_exec`t den undefinierten Key `until_step_must_not_be_zero`, derselbe Trick wie bei `define` ohne
Terminal. `for i in 0 until n step 2 do` ist damit die gezählte Schleife mit Schrittweite.

## `+` auf Sequenzen

```
PLUS_M = {
    PLBOTH = _mul _div _typeof LEFT 16 _div _typeof RIGHT 16
    PLSCAL = 1
    RESULT = 0
    _whilenot0 PLBOTH { … RESULT = LEFT, dann jedes Element von RIGHT per _append … }
    _whilenot0 PLSCAL { PLSCAL = 0 ; RESULT = _add LEFT RIGHT }
    RESULT
}
rule ebnf LEFT " + " RIGHT end prec 60 run PLUS_M
```

Ein zweites `+` mit derselben Form wie das arithmetische: gleiche Form ist Neudefinition, es überschattet
das alte (konzept.md §3). Sind beide Operanden Sequenzen — `_typeof` ab 16, geteilt durch 16 also ≥ 1 —,
hängt es die Elemente von `b` an `a` an, jedes in `a`s Element-Tag koerziert: `" ab " + " cd "` ist `abcd`,
`" ab " + [ 33 ]` ist `ab!`. Sonst rechnet es mit `_add`. Sequenz plus Skalar ist ein RunError.

Die Regel steht **nach** `for` und `until`, damit deren eingefangene Grammatik das numerische `+` behält,
und ihr Rumpf benutzt nur Kern-Ops: keine Regel mit eigenen Slot-Keys, die eine äussere Aktivierung
klobbern könnte.

## `==` / `!=` auf Sequenzen

```
rule ebnf LEFT " == " RIGHT end prec 50 run { run EQUAL_M }
rule ebnf LEFT " != " RIGHT end prec 50 run { not run EQUAL_M }
```

Überschattet die Vergleiche von oben, wie `+`. Zwei Sequenzen sind gleich, wenn sie gleich lang sind und
Element für Element gleich — `" abc " == " abc "` ist wahr, `[ 1 , [ 2 ] ] == [ 1 , [ 2 ] ]` auch. Sequenz
gegen Skalar ist ungleich, kein Fehler. Zwei Skalare vergleicht es numerisch über `tofloat a - b`: so ist
`3 == 3.0` wahr, ein char gleich seinem Codepoint, und char gegen char läuft nicht in den
char-Bereichsfehler, den ein reines `_sub` bei einem negativen Ergebnis wirft.

Die Regeln stehen **vor** `EQUAL_M`, und ihr Rumpf ist `{ run EQUAL_M }` statt `run EQUAL_M`: der Key wird erst zur
Laufzeit aufgelöst, und `EQUAL_M` parst danach mit dem neuen `==`. Dadurch vergleicht es verschachtelte
Elemente rekursiv. Alles, was über dieser Stelle steht, behält das numerische `==`; was darunter steht und
jede Benutzerzeile bekommen das neue — es kostet pro Vergleich eine Makro-Aktivierung.

## Verbundzuweisung `a += b`

```
COMPOUND_M = { … baut aus OPERATOR den Quelltext einer Regel und _exec't ihn … }
for OPERATOR in [ " + " , " - " , " * " , " / " , " % " , " & " , " | " , " ^ " ] do {
    run COMPOUND_M
}
```

Je Operator entsteht beim Laden eine Regel der Form

```
rule ebnf key _TARGET " += " _VALUE end
prec 10 assoc right run { _store _get _TARGET ( _get _TARGET + _VALUE ) }
```

als Quelltext gebaut und ge-`_exec`t, wie bei `define` (gleiche Helfer `TERMINAL_M`, `_`). `+=` ist ein
einziges Token, weil der Lexer nur an Leerraum trennt — `a += b` braucht also keinen Trick mit einem
Operator-Slot. Gebaut wird zur Ladezeit, nicht pro Aufruf: jede Regel ist danach so schnell wie eine
handgeschriebene.

prec 10 und rechtsassoziativ wie `=`: die rechte Seite ist ein ganzer Ausdruck (`a *= 2 + 1` multipliziert
mit 3), das Ergebnis ist der gespeicherte Wert, `b = a += 10` kettet. Die Regeln parsen ihren Rumpf erst
beim `_exec`, also mit dem Sequenz-`+` von oben — `s += " x "` hängt an einen String an, `l += 5` an eine
Liste. Wie `++` braucht das Ziel einen Key; `a [ i ] += v` geht nicht (T-014).

## Entladen: `UNLOAD_PROSCRIPT`

```
UNLOAD_PROSCRIPT = {
    RULE = 0
    UNN = _len PROSCRIPT_RULES
    _whilenot0 UNN {
        _unrule _nth PROSCRIPT_RULES RULE
        RULE = _add RULE 1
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
| `if` in `if` | ✅ | braucht nichts nach `_exec THEN_BODY`; `RUNIF`/`RUN_ELSE` sind nach jedem `if` beweisbar 0 |
| `if` in `while` | ✅ | `while` hat sein eigenes `BODY` |
| `for` in `while` | ✅ | `for` fasst `_BODY` an, nicht `CONDITION`/`BODY` des `while` |
| `while` in `for` | ✅ | Spiegelbild des obigen |
| `while` in `while` | ❌ | das innere überschreibt `CONDITION`/`BODY`, die das äußere je Iteration noch braucht |
| `for` in `for` | ❌ | `_INDEX`/`ITREM`/`_ELEMENT`/`_SEQUENCE` sind globales Scratch |

Die allgemeine Auflösung wären frame-lokale Slot-Keys (Makro-Hygiene, konzept.md §5.4); bis dahin gilt die
Faustregel: ein Schleifen-Konstrukt pro Verschachtelungsebene, `for` und `while` dürfen frei gemischt werden.

**Skalare haben Länge 1.** `for x in 5 do …` läuft genau eine Iteration und scheitert dann an `_nth`.
Dokumentiert, nicht abgefangen.

**`while` braucht seinen eigenen Rumpf-Slot.** Teilte es sich `THEN_BODY` mit `if`, führte die Schleife ab der
zweiten Runde den if-Zweig statt ihres eigenen Rumpfes aus und terminierte nicht — der Rumpf-Slot heißt
deshalb `BODY`, nicht `THEN_BODY`. Dieselbe Falle trifft jedes neue Konstrukt, das einen existierenden
Slot-Key wiederverwendet.

**Ein Kopf, viele Regeln — solange der Parser sie unterscheiden kann.** Regeln auf demselben Token
koexistieren, wenn ein Token sie trennt (`if`, `[`). Eine neue Regel, die das nicht tut, überschattet die
alte still, bis `_unrule` sie zurücknimmt. Eine Sprache, die einen ProScript-Kopf anders belegen will,
entlädt ProScript besser vorher (`UNLOAD_PROSCRIPT`).

**`ebnf … end` ist eine Zeile und kennt kein `end` im Inneren.** Der Scope fängt roh bis zum ersten Wort
`end`, ein Terminal `" end "` beendet ihn also. Eine Wahl zwischen Elementen gibt es nicht, nur zwischen ganzen
Regeln (`T-044`), und ein `{ … }` darf nur Terminals tragen oder iteriert nur auf seinem führenden Terminal
(ADR 0097). Scheitert das Parsen mitten im Scope, bleiben seine vierzehn Regeln installiert.

**`//` braucht sein Leerzeichen.** Ein Terminal ist ein Whitespace-Chunk — `//x` ist ein Wort, kein
Kommentar. Dieselbe Regel gilt für `" "` und `" + "`.
