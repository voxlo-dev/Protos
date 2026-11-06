# ProScript — von oben nach unten gelesen

Protos startet als Dictionary und 28 Kern-Instruktionen. Alles, was man *Syntax* nennen würde — Zuweisung,
Arithmetik, Vergleich, `if`, `while`, `for`, Blöcke mit `local`, Funktionen, Listen-, String- und Char-Literale,
sogar Kommentare — kommt aus `examples/proscript.prs`, einem gewöhnlichen Protos-Programm (v6, rund 470 Zeilen), das seine Patterns in einer
EBNF-Notation schreibt, die `examples/ebnf.prs` installiert, und seine Zahlenliterale aus `examples/numbers.prs`
importiert, das sie in der Regex-Notation von `examples/regex.prs` schreibt. Dieses Dokument geht die vier Dateien der Reihe nach durch und erklärt, warum jede Schicht dort steht, wo sie steht.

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
_register → Kommentar-Regeln → EBNF laden → Token-Gruppen → rule … prec … run → Block `{ … }` → run
                → delete → String → Char → Statement-Trenner `;` → unit → print/input/readfile/writefile
                → Assign → local → Import → _typeof-Id-Aliase → typeof/tochar
                → Arithmetik/Bitwise/Shifts → unäres Minus/~/Klammern → Increment → Bool-Primitive → While
                → if / if-else → _isneg → not → Vergleiche (danach _isneg weg) → Logik (and/or)
                → Listen-Literal → Länge → Lesezugriff → numbers.prs (Zahlen, toint/tofloat)
                → for → `+` auf Sequenzen → `==`/`!=` auf Sequenzen → Verbundzuweisung → until → Funktionen
                → UNLOAD_PROSCRIPT
```

Jede Schicht darf nur benutzen, was schon über ihr steht. `<=` darf `_isneg` schreiben, weil die
`_isneg`-Regel bereits installiert ist; `UNTIL_M` darf `while … do` schreiben, weil `while` es ist. Verschiebt
man einen Block nach oben, hört er auf zu funktionieren — nicht mit einem Syntaxfehler, sondern indem er
still eine Grammatik einfriert, der die benötigte Regel fehlt.

Ein Pattern-Rumpf ist ein Ausdruck (ADR 0074), eine Regel schreibt ihn also direkt als `run { … }`. Ein
eigener Name (`WHILE_M`, `FOR_M`, …) steht nur dort, wo der Rumpf **mehr als einen Ausdruck** braucht: `while`,
`if`/`else`, `_isneg`, `and`/`or`, `for`, `+` und `==` auf Sequenzen, `+=`, `until`, `define`.
Arithmetik, Vergleiche, `not`, `print`, `import` und die Listen-Regeln stehen inline. Die benannten Rümpfe sind
mehrzeilige `{ … }`-Blöcke; nur zwei Regeln bleiben beim nackten `_macro … _end`: die Blockregel selbst, die
`{ … }` erst installiert, und `local`, dessen Deklaration ein Block verschlucken würde.

**Namen.** Interne Keys sind GROSS (`A`/`B`, `COND`, `RES`), Makros heißen `X_M`. Eine Regel-Aktivierung hat ihre Slots für sich, ein `{ … }` und `local` seine Keys
(ADR 0101/0102) — zwei Regeln dürfen also dieselben Namen benutzen, und jede tut das auch. Eine Ausnahme:
eine Regel, die einen **vom Aufrufer genannten** Key schreibt (`=`, `+=` …, `local`, `delete`, `++`/`--`,
`a[i] = v`, `for`), löst diesen Key von ihrer eigenen Aktivierung aus auf. Hieße ihr Slot wie die Variable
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
| 100 | `rule … prec … run`, `if … then … else`, `while … do`, `for … in … do`, `define` |
| 95 | `/* … */`, `//`, `ebnf … end`, `unit`, `"…"`, `'…'`, `run` (und jede Funktion), `local`, `import`, `input`, `delete` |
| 92 | `a[i]` |
| 91 | `++x`, `--x`, `x++`, `x--` |
| 90 | `( … )`, `{ … }`, `[ … ]` |
| 85 | `lengthof`, `typeof`, `toint`, `tofloat`, `tochar`, `readfile` |
| 81 / 80 | `~`, unäres `-`, `until`, `until … step` |
| 73 | `<<`, `>>` |
| 72 / 71 / 70 | `&`, `^`, `\|` |
| 61 / 60 | `*` `/` `%`, `+` `-` |
| 50 | `==` `!=` `<` `>` `<=` `>=` (`==`/`!=` elementweise auf Sequenzen) |
| 45 | `a[i] = v` |
| 40 | `print`, `writefile … to` |
| 33 | `_isneg` |
| 32 / 31 / 30 | `not`, `and`, `or` |
| 10 | `=`, `+=` `-=` `*=` `/=` `%=` `&=` `\|=` `^=` |
| 5 | `_register` |
| 0 | `;` |

Die Quote-Regeln (95) sind ein Sonderfall: es sind nud-Regeln, deren Head das führende Terminal ist und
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

**Beide** Kommentarformen sind Regeln; im Interpreter steht keine. `/*`, `*/` und `//` sind gewöhnliche
Terminals, die diese zwei Zeilen mitbringen, und `_quote` (konzept.md §3.4a) reicht der Regel die rohe Spanne
zwischen ihren Delimitern. Das Makro ist das
leere `_macro _end` — es wirft den Slot weg und reduziert zu nil, was einen Kommentar zu einem Ausdruck
macht, der zu nichts auswertet.

Der Zeilenkommentar schliesst auf **`EOL`** — dem vorbelegten Schlüssel, der den Zeilenumbruch hält
(konzept.md §1.3a, ADR 0081). Das Eingabeende zählt als Zeilenende (ADR 0088), ein Kommentar in der
letzten Zeile braucht also keinen Umbruch dahinter. Vor den Token-Gruppen ist ein Terminal ein
Whitespace-Chunk, und `//` braucht dort das Leerzeichen dahinter; danach gehört `/` zur Operatorgruppe, und
`//x` ist ein Kommentar.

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
erlaubt, wo ein Ausdruck stehen darf, und ihr Text *wird tokenisiert*. Darum kann der Tokenizer nicht
scheitern: `0044)` in einem Kommentar ist ein Wort und kein Ladefehler (konzept.md §1.3).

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
_del EBNF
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
| `"x"` oder `'x'` | `x` | Terminal |
| `eol` | `EOL` | Zeilenende als Terminal |
| `( … )` | — | Gruppe, spliced in die umgebende Folge |
| `[ … ]` | `_opt … _end` | optional |
| `{ … }` | `_rep … _end` | null- oder mehrmals, auch verschachtelt |
| `a b \| c` | `_alt _pattern a b _end c _end` | Alternative. Eine Folge bindet stärker als `\|`, gilt in Folge, Gruppe, Option und Wiederholung |
| `place X` | `_bindplace X` | Slot bindet einen Platz (lvalue) |
| `raw X` | `_bindraw X` | Slot bindet den Knoten unausgewertet |
| `macro X` | `_bindmacro X` | Slot verlangt einen Makro-Wert |
| `char X` | `_bindchar X` | Slot verlangt einen char |
| `defer X` | `_binddefer X` | geparst, aber unausgewertet (konzept.md §3.4b) |
| `body X` | `_bindbody X` | Folge von Units bis zum nächsten Terminal (konzept.md §3.4c) |
| `collect X` | `_collect _bind X` | sammelt jeden Treffer in eine Liste |
| `quote O X C` | `_quote O _bind X C _end` | rohe Spanne zwischen den Terminals `O` und `C` |

`'x'` gibt es, damit ein Terminal `"` schreibbar ist: `'"'`. Die Slot-Sorten-Wörter (`place`, `raw`, `macro`,
`quote`, …), `eol` und `|` sind innerhalb von `ebnf … end` reserviert.

Grenzen von `|`. Sie stammen aus dem Kern-`_alt` (konzept.md §3.4) und aus den Regeln für
Wiederholungen:
- Ein Zweig beginnt mit einem Terminal, einem Slot oder ist leer.
- Ein Zweig, der mit `[ ]`, `{ }` oder einer Gruppe mit eigenem `|` beginnt, wird abgelehnt.
  `( ( a | b ) x | c )` muss deshalb als `( a x | b x | c )` geschrieben werden.
- Höchstens ein Zweig beginnt mit einem Slot, also scheitert `( A | B )`.
- Ein Slot in einer Wiederholung heißt `collect X`.
- Eine Alternative ganz oben kann keine Regel anführen. Sie gehört hinter ein Terminal oder in
  eine Gruppe.

### Der Scope

`ebnf` ist eine `_quote`-Regel bis zum Wort `end`: sie schneidet den Quelltext roh heraus, ohne ihn zu
parsen. `EBNF_M` legt dann vierzehn Regeln für die Elemente oben über die laufende Grammatik, parst den Text
in `ebnf_seq … ebnf_seq_end` geklammert mit `_exec` und nimmt alle vierzehn mit `_unrule` wieder zurück. `( )`, `[ ]`,
`{ }` und `" "` bedeuten EBNF also **nur innerhalb** von `ebnf … end`; als jüngere Regeln überschatten sie dort
ProScripts gleichnamige Regeln (konzept.md §3), ausserhalb gilt wieder die umgebende Grammatik.

Getragen wird das von drei Kern-Eigenschaften der Pattern-Elemente: eine Liste spliced und ein Key-Wert ist
ein Slot (ADR 0095), `_bind* _get X` benennt einen Slot erst zur Auswertungszeit (ADR 0096), und `_bindraw`
liest ein Wort, ohne es zu dereferenzieren. Jede Element-Regel baut so aus den rohen Wörtern genau das
Kern-Element der Tabelle.

## Regex laden

```
_read REGEX _word regex.prs
_exec REGEX
_del REGEX
```

Die zweite Notation, für die Ebene unter dem Token: `examples/regex.prs` baut Patterns aus regulären
Ausdrücken, wie `ebnf.prs` sie aus EBNF baut. Es ist ebenfalls reiner Kern, lädt mit und ohne ProScript und
nimmt seine `;`-Kommentar-Regel am Ende zurück. Sein erster Nutzer ist `numbers.prs` (unten). Wie `ebnf.prs` steht
es vor den Token-Gruppen, unter denen seine Kern-Schreibweise zerfiele. Beide Dateitexte werden nach dem
Laden gelöscht, denn gebraucht werden nur die Keys, die sie anlegen.

### Die Notation

`regex <Ausdruck> end` liefert einen Pattern-Wert. Er taugt für `_lexrule`/`_lexsplit`, und für `_rule`, wenn
er keine Zeichenklasse enthält. Leerraum zählt nicht, auch kein Zeilenende, darum darf ein Ausdruck über
mehrere Zeilen laufen.

| Regex | Kern | Bedeutung |
| --- | --- | --- |
| `c` (auch eine Ziffer) | `_word c` | das Zeichen |
| `\c` | `_word c` | das Zeichen, auch ein Metazeichen oder `\ ` (Leerzeichen) |
| `\n` `\t` `\r` | `_word …` | Zeilenende, Tab, Wagenrücklauf |
| `\d` `\w` `\s` | `_chars …` | Ziffer, Wortzeichen `[A-Za-z0-9_]`, Leerraum (Space, Tab, Zeilenende, Wagenrücklauf) |
| `[a-z_]` | `_chars "…_abc…z"` | ein Zeichen der Klasse; Bereiche, Escapes, `-` am Rand und `^` nicht vorn sind wörtlich, `]` heißt `\]` |
| `[^…]` | `_notchars "…"` | ein Nicht-Leerraum-Zeichen ausserhalb der Klasse |
| `.` | `_notchars " "` | jedes Nicht-Leerraum-Zeichen |
| `X?` `X*` `X+` | `_opt X _end`, `_rep X _end`, `X _rep X _end` | Quantor auf das Element davor |
| `( … )` | — | Gruppe, spliced |
| `a \| b c \|` | `_alt a \| b c \| ε _end` | Alternativen in Quellreihenfolge, ein leerer Zweig ist das leere Pattern |
| `(?<NAME> …)` | `_cap NAME …` | Capture für die Aktion der Regel |
| `{NAME}` | der Wert von `NAME` | ein gespeichertes Pattern, gelesen beim Aufruf von `regex` |

Grenzen:
- Ein benannter Teil unter `*` oder `+` ist der `_cap`-in-`_rep`-BuildError der Installation.
- Ein Quantor ohne Element davor ist ein RunError.
- Es gibt keine Rückreferenzen, kein Lookaround, keine Lazy-Quantoren, kein `{n,m}` und keine Anker:
  eine lexikalische Regel ist regulär, und sie matcht ohnehin ab einer Token-Position.
- Das Wort `end` kann nicht im Ausdruck stehen. Ein fehlerhafter Ausdruck bricht den Lauf ab, und die
  Regeln des Aufrufs bleiben dann installiert.

### Der Scope

`regex` ist eine `_quote`-Regel bis `end`, wie `ebnf`. `RX_M` klammert den Text als `( … )` und macht dabei aus
jedem Zeilenende ein Leerzeichen. Für diesen einen Aufruf legt es dann über die laufende Grammatik:

- zwei `_lexsplit`-Regeln (ADR 0132): jedes Nicht-Leerraum-Zeichen ist ein Token, und `\` mit dem Zeichen
  danach ist eines;
- Nud-Regeln für `(`, `[`, `{`, `.`, `?`, `*`, `+` und `|`;
- je eine Literal-Nud für jedes übrige ASCII-Satzzeichen. Als jüngere Regeln überschatten sie ProScripts
  `-`, `"`, `!` und die anderen auf demselben Kopf.

Dann `_exec`t es den Text und nimmt alle Regeln mit `_unrule` zurück, die jüngste zuerst. Die Splits sind die
jüngsten claimenden Regeln und gewinnen jede Position. Das Neu-Chunken der treibenden Quellen beim
Installieren und beim Zurücknehmen (ADR 0118) stellt deren Tokens wieder her.

### Die Faltung

Ein `_rep`-Element ohne Terminal dahinter parst als genau ein Atom (ADR 0075). Darum faltet in einer Gruppe
nie eine Led-Regel, und ProScripts Infix-`+` `*` `|` stören nicht. Jedes Atom wird zu einem Wert, und
`RX_SEQ_M` liest die Werte der Gruppe nach `_typeof`, mit einer Liste von Makros je Typ-Id als Weiche (ADR 0140):

- **Pattern:** ein Buchstabe (die Aktion des Zeichen-Splits), `.`, `[…]`, `( … )` oder `{NAME}`. Es wird das
  offene Element. Die Aktion liefert ein Pattern statt des Zeichens, denn ihren eigenen Rohtext zurückzugeben
  hiesse ablehnen (ADR 0133).
- **String:** ein Escape (die Aktion des Escape-Splits) oder ein Satzzeichen. Ein Zeichen wird `_pattern S _end`,
  mehrere (`\d`) werden `_chars S`.
- **int:** eine Ziffer. Der Kern liest `digit+` als Zahl, auch unter den Splits.
- **Makro:** die Quantoren und `|`. Es läuft und baut das offene Element um, oder es schliesst den Zweig.

Eine Gruppe ist eine eigene Regel `( _rep _collect _bind RX_GX _end )`. Ihre Elemente sind beim Aufruf schon
ausgewertet, innere Gruppen also schon gefaltet, und `RX_GRP_M` faltet die Liste mit demselben `RX_SEQ_M`.
Weil `)` folgen muss, läuft eine Gruppe über Zeilenenden (ADR 0147).

Eine Klasse liest ihren Rohtext mit einem Parse-`_cap` (ADR 0138), denn `(` oder `+` sind in ihr wörtlich.
`RX_CLS_M` übergeht dann ungeschützten Leerraum, liest `^` vorn als Verneinung, löst Escapes auf und füllt
Bereiche zu einem `_chars`/`_notchars`.

## Token-Gruppen

```
_store OPERATOR_CHARS _word +-*/=%&|<>!^~
_store PUNCTUATION_CHARS _word "'.()[]{},;:
_register _lexsplit _pattern _chars OPERATOR_CHARS _rep _chars OPERATOR_CHARS _end _end NIL
_register _lexsplit _chars PUNCTUATION_CHARS NIL
```

Die beiden Zeichenmengen liegen in Keys, weil `define` sein Pattern mit denselben Klassen zerlegt (unten,
„Funktionen").

Ab hier trennen nicht nur Leerzeichen Tokens (konzept.md §1.3, ADR 0116): Operatorzeichen laufen zu einem Token
zusammen (`<=`, `++`, `+=`, `//`), Satzzeichen sind je ein eigenes Token. `f(x)`, `ARR[CUR] = 1`, `"Hallo Welt"`
und `a<=b` brauchen damit keine Leerzeichen. Beide Deklarationen sind Regelwerte, `_register` hängt sie an
`PROSCRIPT_RULES`, und `UNLOAD_PROSCRIPT` nimmt sie mit zurück.

Die Gruppen stehen **nach** den Notations-Importen (ADR 0121): `ebnf.prs` und `regex.prs` sind in
Kern-Schreibweise ohne Gruppen geschrieben und zerfielen unter ihnen. Jede Zeile wird unter den Gruppen davor gelesen — darum darf die zweite
`"` und `'` als blosse Zeichen nennen. Ändert eine Unit die Gruppen, wird der ungelesene Rest dieser Datei neu
gechunkt (ADR 0118); bereits gelesene Makro-Rümpfe behalten ihr Chunking.

Ab hier schreibt ProScript seine Strings und Terminals ohne Polster: `"rule"`, der leere String `""`. Der
`_quote` schneidet nur noch ein Leerzeichen ab, das das Chunking als Trenner brauchte (ADR 0119) — mit `"` als
Einzelzeichen also keines, `" "` ist ein Space.

## `rule … prec … run` — Regeln definieren

```
_register _rule 100 ebnf "rule" PATTERN "prec" PRECEDENCE "run" macro BODY end
_macro
    _register _rule PRECEDENCE PATTERN BODY
_end
_register _rule 100 ebnf "rule" PATTERN "prec" PRECEDENCE "assoc" "right" "run" macro BODY end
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

## Ausdrucks-Block `{ … }` (Makro-Literal, eigener Scope)

```
rule ebnf "{" body BODY "}" end prec 90 run _macro _scope BODY _end
```

`{ … }` ist Zucker für ein `_scope`-Makro: der `body`-Slot findet sein `}` per Token-Bilanz und bindet die Slice
als Makro (konzept.md §3.4c), `_scope` macht daraus die Kopie, die bei jedem Lauf einen frischen Scope öffnet
(konzept.md §5.4, ADR 0102/0105). Ein Block ist damit speicher- und übergabefähig: `x = { a + 1 }` legt ein
Makro in `x`, `run x` führt es aus. Diese Regel selbst kann `{ … }` noch nicht für ihren eigenen Rumpf
benutzen — sie *ist* die Regel, die es installiert — und bleibt beim nackten `_macro … _end`.

Er sitzt so früh, weil jede Schicht darunter ihn benutzt: `run { … }` ist die Standardform eines Rumpfs.

**Jeder Block ist ein Scope.** `local x = v` deklariert `x` im innersten Block, und `x` verfällt mit ihm. Ein
nicht deklarierter Write geht nach aussen: in ein äusseres `local` gleichen Namens, sonst ins Dict. Ein Block,
der über einen Slot an eine Regel geht (`if … then { … }`), läuft **an seiner Aufrufstelle** (ADR 0104): er
sieht die Variablen um ihn herum, nicht die Slots von `if`. Ein gespeicherter Block wie `WHILE_M` läuft dagegen
in der Aktivierung, die ihn ruft — als Regel-Rumpf also mit den Slots seiner Regel. Weil jede Aktivierung ihre
Slots für sich hat, schachteln alle Konstrukte dieser Datei frei, in sich selbst und ineinander.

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

**Ein Block parst, während er läuft** (konzept.md §5.2, ADR 0108/0110). Beim Lesen zählt der `body`-Slot nur
`{` und `}`; die Units darin parsen erst bei der Aktivierung, jede unter der Grammatik des Blocks plus dem, was
seine eigenen Zeilen davor installiert haben. Eine Funktion, die ein `define` weiter oben im selben Block anlegt,
ist darum ab der nächsten Zeile rufbar. Ein Syntaxfehler im Block meldet sich bei seinem ersten Lauf, nicht an
der Zeile, die ihn liest.

## Makro-als-Ausdruck (`run`)

```
rule ebnf "run" MACRO end prec 95 run { _exec MACRO }
```

`run` hebt das Ergebnis-Register eines Makros in Ausdrucksposition — so, wie `a + b` das Ergebnis von `_add`
einfängt. Das macht ein Makro-Resultat komponierbar: `x = run inc`. `MACRO` ist ein gewöhnlicher Wert-Slot,
kein `macro`-Slot: `_exec` nimmt ein Makro wie einen String (konzept.md §6.5), also treibt `run SOURCE` auch
gebauten Quelltext — `+=` nutzt das. Ein Fehler (weder Makro noch String) meldet `_exec`.

## `delete`

```
rule ebnf "delete" place _NAME end prec 95 run { _del _get _NAME }
```

Das Gegenstück zur Zuweisung: `place`-Slot wie bei `=` (ein Platz mit Pfad ist ein RunError), `_get` reicht den Bezeichner an `_del` durch. `_del`
liefert den verdrängten alten Wert, also ist `delete x` zugleich ein letzter Lesezugriff. Ein `local` löscht
es genauso — eine spätere Zuweisung an denselben Namen schreibt dann wieder in den äußeren Scope.

## String-Literal

```
rule ebnf quote '"' TEXT '"' end prec 95 run { TEXT }
```

Ein `quote`-Slot zwischen zwei `"`-Terminals: `"Hallo Welt"` reicht der Regel die rohe Spanne dazwischen
verbatim als String. Das Terminal `"` ist als `'"'` geschrieben, weil es innerhalb von `"…"` nicht stehen kann.

Die Regel steht erst **hinter** `=`: die Terminals in `ebnf … end` sind EBNF-Elemente, nicht ProScript-Strings,
die Regeldefinitionen darüber brauchen sie also nicht. Gebraucht wird sie ab `import` und von jedem Programm.

## Char-Literal

```
rule ebnf quote "'" TEXT "'" end prec 95 run { _char TEXT }
```

`'x'` ist ein einzelnes Zeichen: derselbe Quote wie beim String, dessen Inhalt `_char` zum char macht
(konzept.md §2, ADR 0091). Ein Inhalt, der nicht genau ein Zeichen ist, ist ein RunError. Ein char ist
kein int — `_typeof 'a'` ist 7 —, rechnet aber mit: `'a' + 1` ergibt `b`, weil bei gemischter
Arithmetik der linke Operand die Form bestimmt (konzept.md §1.4).

## Statement-Trenner `;`

```
rule ebnf FIRST ";" [ REST ] end prec 0 assoc right run { REST }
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

## Unit-Marke `unit`

```
rule ebnf "unit" PATTERN end prec 95 run { _unit PATTERN }
```

Ein Präfix auf einem Pattern-Wert: `rule unit ebnf … end prec … run …` markiert die neue Regel als Statement
(ADR 0082) — sie beendet eine Unit und darf eine beginnen, wie die Kommentar-Regeln. ProScript selbst benutzt
es nicht; es steht für Programme da, die eigene Statement-Regeln schreiben.

## `print` Expression

```
rule ebnf "print" VALUE end prec 40 run { _print VALUE }
```

Ein dünner Ausdrucks-Wrapper um die Core-Op `_print`, damit `print x` in einem Rumpf oder einer
Statement-Kette stehen kann. `_print` kennt keinen automatischen Zeilenumbruch. prec 40 sitzt über den
Logik-Operatoren, aber unter Arithmetik und Vergleich, sodass `print a + b` und `print a == b` das Erwartete
drucken.

`_print` liefert den gedruckten Wert (ADR 0072) — der REPL unterdrückt das doppelte Echo selbst (siehe
`bin/main.ml`, `show`); die Sprache kennt dafür keinen Sonderfall.

### `input`, `readfile`, `writefile`

```
rule ebnf "input" end prec 95 run { _input }
rule ebnf "readfile" PATH end prec 85 run { _local TEXT NIL; _read TEXT PATH }
rule ebnf "writefile" TEXT "to" PATH end prec 40 run { _write TEXT PATH }
```

Die übrigen IO-Ops als Ausdrücke; alle drei liefern den Text. `input` ist ein Terminal ohne Slot und liest
eine Zeile als String — eine Zahl daraus macht `toint`/`tofloat`. `_read` braucht einen Zielkey, also
deklariert `readfile` einen `TEXT` im Scope seines Rumpfs und liest hinein; der Key verfällt mit dem Rumpf.
Die Herkunft, die `_read` nur für einen Dict-Key notiert (konzept.md §6.5), geht dabei verloren — ein per
`readfile` gelesener und dann getriebener Text löst relative Pfade gegen das Verzeichnis des laufenden Stroms
auf, nicht gegen seine eigene Datei. Wer das braucht, nimmt `_read` direkt (wie `import`).
`writefile` hält die Reihenfolge des Kerns (Text vor Pfad); prec 40 wie `print`, sodass `writefile s + t to p`
den ganzen Ausdruck schreibt. Pfade lösen wie bei `_read`/`_write` gegen die Datei des Stroms auf.

## Assign Expr

```
rule ebnf place _TARGET "=" _VALUE end prec 10 assoc right run { _store _get _TARGET _VALUE }
```

Mit `_store` geschrieben statt mit `=`, weil dies die Regel ist, die `=` installiert. `_TARGET` ist ein `place`-Slot,
bindet also den *Platz* statt seines Werts — einen Bezeichner oder einen Zugriff wie `a[i]` (konzept.md §4.4, §3.3); `_VALUE` ist ein Wert-Slot mit genau
einem Deref. prec 10, nicht 0: prec 0 gehört dem Statement-Trenner, der loser binden muss als alles andere.

Der Rumpf ist ein einziger Ausdruck: `_store` liefert den gespeicherten Wert (ADR 0072), und ein Rumpf
reduziert zum Wert seiner letzten Unit (ADR 0073) — `a = b = 1` funktioniert also mit dieser einen Zeile.

## `local` — Deklaration

```
rule ebnf "local" place _NAME [ "=" _VALUE ] end
prec 10 assoc right run _macro
    _local _get _NAME _VALUE
_end
```

`local x = v` ist eine Regel: der Slot `_NAME` endet an seinem Anker `=`, obwohl `=` auch die Zuweisung ist
(konzept.md §3, ADR 0126). `_local` liest `v`, bevor es deklariert, also liest `local x = x + 1` das äussere
`x`. Ohne `= v` bindet `_VALUE` `Nil`, und `local x` deklariert `x` als `NIL`. Der Rumpf ist ein rohes
`_macro … _end`, kein Block: ein `{ … }` öffnete einen eigenen Scope, und die Deklaration verfiele mit ihm.
Ausserhalb jedes Blocks schreibt `local` ins Dict.

## Import

```
rule ebnf "import" PATH end prec 95 run { _read IMPORT_TEXT PATH; _exec IMPORT_TEXT; delete IMPORT_TEXT }
```

`import "lib.prs"` lädt und treibt eine andere Protos-Quelle. Es gibt keine Kern-Instruktion dafür und
keinen `_load`-Opcode — es ist `_read` komponiert mit `_exec`, weshalb `import` in keiner Zeile OCaml
erscheint. `PATH` ist ein gewöhnlicher Wert-Slot: zum Zeitpunkt dieser Regel ist `"…"` ein ganz normaler,
wertliefernder Ausdruck, `import` bindet also, was auch immer als Ausdruck an seiner Stelle steht.

**`_exec IMPORT_TEXT`, nicht `run IMPORT_TEXT`.** `run` bekäme über seinen Wert-Slot nur den String; `_read`
merkt sich die Herkunftsdatei aber am *Key*, und nur `_exec` auf den Key treibt den Text unter dem Namen seiner
Datei — sonst lösen relative Pfade in der importierten Datei falsch auf. Aus demselben Grund ist `IMPORT_TEXT`
ein Dict-Key und kein `local`: die Herkunft notiert `_read` nur dort.

Drei Konsequenzen, die man kennen sollte:

- Die Grammatik, die eine importierte Datei installiert, bleibt installiert. Dict, Grammatik und
  Body-Id-Zähler sind geteilt, nicht gestapelt; getriebener Text sieht keine Namensräume (konzept.md §6.5).
- **Keine Idempotenz.** Zweimal importiert ist zweimal ausgeführt.
- Ein verschachtelter Import überschreibt `IMPORT_TEXT`. Harmlos: `_read` ist fertig, bevor `_exec` läuft, und
  `_exec` dereferenziert den Wert einmal, bevor es treibt. Das nachgestellte `delete IMPORT_TEXT` ist Hygiene —
  sonst läge der volle Text jeder importierten Datei für immer im Dict.

Ein relativer Pfad löst gegen das Verzeichnis der importierenden Datei auf (ADR 0099). Fehler behalten ihre
Position: ein Token trägt seinen Quellennamen, ein Fehler in einer importierten Datei benennt also diese
Datei und ihre Zeile, nicht die des Importeurs (konzept.md §6.5).

## `_typeof`-Id-Aliase

```
T_NIL     = 0
T_PLACE   = 1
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
weiter unten, weil eine nackte `nil`/`place`/`macro` hier wie ein Sort-Wort läse, obwohl die Pattern-Sprache
keine Sort-Wörter kennt. `T_CHAR` und `T_RULE` sind die Ids der Wertformen char und rule,
`T_SEQ` ist der Stride für rekursive Sequenz-Ids (`16 + <Element-Id>`), `T_STRING` der häufigste konkrete
Fall. Sie stehen so weit oben, weil sie nichts außer Zuweisung brauchen — die einzige Voraussetzung, die
bereits über ihnen installiert ist — und weil jede spätere Schicht sie potenziell zum Debuggen braucht.

`_typeof x` nimmt genau einen Operanden (ADR 0078).

### `typeof`, `tochar`

```
rule ebnf "typeof" VALUE end prec 85 run { _typeof VALUE }
rule ebnf "tochar" VALUE end prec 85 run { _char VALUE }
```

Präfix-Wrapper um die Kern-Ops, prec 85 wie `lengthof`: sie binden fester als jede Arithmetik. `tochar` nimmt
einen Codepoint oder einen einelementigen String (konzept.md §1.4). `typeof` vergleicht man gegen die Aliase
oben (`typeof s == T_STRING`); eine Liste ist `T_SEQ`, unabhängig von ihren Elementen. `toint`/`tofloat`
lesen Text und brauchen dafür `if`, `while` und Vergleiche — sie kommen mit `numbers.prs`.

## Arithmetik-/Bitwise-Regeln

```
rule ebnf A "+" B end prec 60 run { _add A B }
rule ebnf A "-" B end prec 60 run { _sub A B }
rule ebnf A "*" B end prec 61 run { _mul A B }
rule ebnf A "/" B end prec 61 run { _div A B }
rule ebnf A "%" B end prec 61 run { _mod A B }
rule ebnf A "|" B end prec 70 run { _or A B }
rule ebnf A "^" B end prec 71 run { _xor A B }
rule ebnf A "&" B end prec 72 run { _and A B }
rule ebnf A "<<" B end prec 73 run { _lshift A B }
rule ebnf A ">>" B end prec 73 run { _rshift A B }
```

Zehn Regeln, jede ein einziger Ausdruck über der passenden Core-Op. Die Shifts sitzen eins über `&`, damit
`X >> 4 & 15` erst schiebt und dann maskiert; `>>` ist arithmetisch, die Weite 0..62 (konzept.md §1.4).
`numbers.prs` setzt damit Hex- und Binärziffern zusammen.

`A` und `B` sind nicht vorbelegt — sie bekommen erst Sort und Wert, wenn eine dieser Regeln sie als
Wert-Slot bindet (konzept.md §3.3, ADR 0065). `_add A B` **schreibt nirgendwo zurück** (ADR 0072): es
berechnet und liefert. `A`/`B` leben im Slot-Namensraum der Aktivierung und verfallen mit ihr.

```
MINUS_ONE = _sub 0 1
rule ebnf "-" X end prec 80 run { _mul X MINUS_ONE }
rule ebnf "~" X end prec 81 run { _xor X MINUS_ONE }
rule ebnf "(" X ")" end prec 90 run { X }
```

Ein negatives Literal lext nicht — ein Vorzeichen ist eine eigene Regel, kein Teil der Zahl (konzept.md
§1.3) — `MINUS_ONE` muss also aus dem Kern gebaut werden, bevor irgendeine Minus-Regel existiert:
`_sub 0 1` berechnet `-1`.
Unäres `-` und `~`
sind danach reine Ausdrucksregeln: `-x` ist `x * -1`, `~x` ist `x xor -1` (Zweierkomplement). Die
Klammer-Regel reduziert zu ihrem Inhalt, dieselbe Bewegung wie beim Block-Literal.

## Increment/Decrement

```
rule ebnf "++" place _NAME end prec 91 run { _store _get _NAME (_get _NAME + 1) }
rule ebnf "--" place _NAME end prec 91 run { _store _get _NAME (_get _NAME - 1) }
rule ebnf place _NAME "++" end prec 91 run { local _OLD = _get _NAME ; ++ _get _NAME ; _OLD }
rule ebnf place _NAME "--" end prec 91 run { local _OLD = _get _NAME ; -- _get _NAME ; _OLD }
```

Eine Rechen-Op schreibt nicht zurück (ADR 0072), also speichert `++x` ausdrücklich: `_store` auf `_get _NAME (_get _NAME + 1)` — die Klammern sind **Pflicht**, nicht Stil: ein Operand ist genau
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
    local GO_ON = run COND
    _whilenot0 GO_ON {
        run BODY
        GO_ON = run COND
    }
}
rule ebnf "while" defer COND "do" macro BODY end prec 100 run WHILE_M
```

Es gibt keine Verzweigungs-Instruktion; `while` ist eine strukturierte Schleife über der einzigen
Kern-Primitive dafür, `_whilenot0` (konzept.md §6.1/§6.2). `COND` ist ein `defer`-Slot: die Bedingung wird als
Makro eingefroren und **pro Iteration** neu über `run` aktiviert, statt einmalig ausgewertet zu werden.
`_whilenot0` braucht einen Key, keinen Ausdruck, also hält der `local GO_ON` das Ergebnis.

Bedingung und Rumpf laufen an ihrer Aufrufstelle (ADR 0104): `while i < n do { … }` liest das `i` des
Aufrufers und schreibt dorthin, nicht in `WHILE_M`. Jede spätere Schleife der Datei — `if`, `for`, `until`,
`EQUAL_M` — baut auf `while` auf.

## If / If-else — zwei Überladungen von `if`

```
IF_M = {
    local RES = NIL
    while COND do {
        COND = false
        RES = run THEN_BODY
    }
    RES
}
IF_ELSE_M = {
    local RES = NIL
    local RUN_ELSE = true
    if COND then {
        RUN_ELSE = false
        RES = run THEN_BODY
    }
    if RUN_ELSE then {
        RES = run ELSE_BODY
    }
    RES
}
rule ebnf "if" COND "then" macro THEN_BODY end prec 100 run IF_M
rule ebnf "if" COND "then" macro THEN_BODY "else" macro ELSE_BODY end prec 100 run IF_ELSE_M
```

`if` ist `while` als **Einmal-Schalter** (konzept.md §6.2): der Rumpf setzt `IF_M`s eigenen Slot `COND` auf
`false` und läuft damit genau einmal, wenn die Bedingung wahr war. `IF_ELSE_M` steht schon auf `if` und
merkt sich in `RUN_ELSE`, ob der erste Zweig lief.

Zwei Regeln auf demselben Kopf `if`: sie bilden eine Gruppe (konzept.md §3, ADR 0093). Bis `then … ` sind
ihre Patterns gleich und werden einmal geparst; dahinter entscheidet ein Token — steht `else`, gilt die
zweite, sonst endet die erste. Der geteilte Rumpf-Slot `THEN_BODY` ist dabei verankert wie vor einem
terminal-geführten `[ … ]`. `else` darf auf der nächsten Zeile stehen, weil ein Terminal über den Umbruch
gesehen werden darf (konzept.md §1.3a).

Beide liefern den Wert des gewählten Zweigs in `RES`, als bewusste letzte Zeile — ohne sie reduzierte
das Makro zum `nil` der Schleife davor. Ein `if` ohne `else`, dessen Bedingung falsch ist, liefert `nil`.

## `_isneg`-Helfer (einziger `_whileneg`-Nutzer)

```
ISNEG_M = {
    local RES = false
    _whileneg VALUE {
        VALUE = 0
        RES = true
    }
    RES
}
ISNEG_RULE = _rule 33 ebnf "_isneg" VALUE end { run ISNEG_M }
…
_unrule ISNEG_RULE
```

Die Einmal-Schleife als Kontrollstruktur (konzept.md §6.2): der Default `RES = false` deckt „Schleife startet
nie" (`VALUE >= 0`), der Rumpf — der `VALUE` sofort auf einen nicht-triggernden Wert setzt, also `break`t — deckt
„Schleife startet einmal" ab. Die **letzte Zeile ist `RES`**, bewusst: ohne sie würde `ISNEG_M` zum `nil`
des `_whileneg` davor reduzieren.

Die Regel ist **intern**: sie existiert nur, damit die Vergleiche `<`/`<=`/`>`/`>=` unten sie ohne
Duplikation schreiben können. Sie ist deshalb mit der Core-Op `_rule` installiert statt mit `rule … run`, also
nicht registriert; ihr Wert steht in `ISNEG_RULE`, und
direkt nach den Vergleichen nimmt `_unrule ISNEG_RULE` sie zurück (konzept.md §3.1). Die Vergleichsrümpfe
haben die Grammatik zu ihrer Definitionszeit eingefroren und behalten `_isneg`; ein ProScript-Programm sieht
die Regel nicht.

## `not`-Regel

```
rule ebnf "not" VALUE end prec 32 run { if VALUE then { false } else { true } }
```

Ein einziger Ausdruck über `if`/`else`, das den Wert seines Zweigs liefert.

## Vergleichs-Regeln

```
rule ebnf A "==" B end prec 50 run { not (0 + A - B) }
rule ebnf A "!=" B end prec 50 run { not not (0 + A - B) }
rule ebnf A "<"  B end prec 50 run { _isneg (0 + A - B) }
rule ebnf A ">=" B end prec 50 run { not _isneg (0 + A - B) }
rule ebnf A "<=" B end prec 50 run { not _isneg (0 + B - A) }
rule ebnf A ">"  B end prec 50 run { _isneg (0 + B - A) }
```

Alle sechs sind ein einziger Ausdruck, komponiert aus `not`, `_isneg` und der bereits installierten
Arithmetik. `==` ist „Differenz ist null", `!=` dessen
doppelte Negation (kanonisiert nonzero auf `1`), `<` ist „Differenz ist negativ", `>=` dessen Negation.

**`0 +` vorn** macht die Differenz zum int, wenn links ein char steht: bei gemischter Arithmetik bestimmt der
linke Operand die Form (konzept.md §1.4, ADR 0091), `'a' - 'b'` wäre also ein negativer char und damit ein
RunError. So vergleicht `C >= '0'` char gegen char, wie `numbers.prs` es Zeichen für Zeichen tut.

`<=`/`>` vertauschen die Operanden (`a <= b` ⇔ `b - a >= 0` ⇔ `not _isneg (b - a)`) statt mit einem `±1`-Trick
zu arbeiten — float-sicher. `B - A` bindet die Slots `A`/`B` der Subtraktion über Kreuz aus genau diesen
Keys; das ist sicher, weil ein Bind-Schritt alle Operanden liest, bevor er einen Slot schreibt (konzept.md §4.2).

## Logik, kurzschließend

```
AND_M = {
    local RES = false
    if A then {
        RES = not not run B
    }
    RES
}

OR_M = {
    local RES = true
    if not A then {
        RES = not not run B
    }
    RES
}

rule ebnf A "and" defer B end prec 31 run AND_M
rule ebnf A "or"  defer B end prec 30 run OR_M
```

`and`/`or` benutzen `if` **als Statement**: sein Wert wird nicht gelesen, `AND_M`/`OR_M` schreiben ihr
Ergebnis selbst in `RES` und geben `RES` als eigene letzte Zeile zurück — das deckt auch den Fall ab, in dem
der Zweig gar nicht läuft.

Der rechte Operand kommt über einen `defer`-Slot in `B` (konzept.md §3.4b) und läuft **nur**, wenn der linke die
Antwort offenlässt — echtes Short-Circuit. `not not run B` kanonisiert einen beliebigen nonzero-Rückgabewert
auf `0`/`1`, bevor er `RES` erreicht.

## Listen-Literal

```
rule ebnf "[" [collect ITEMS { "," collect ITEMS }] "]" end prec 90 run { ITEMS }
```

`collect`-Slots sammeln eine variable Anzahl Werte zu einer `listof nil` (konzept.md §3.4, ADR 0065).
Das Komma ist Pflicht-Trenner (ADR 0068): optional ein erster Wert, dahinter beliebig viele `, Wert`-Paare.
Die EBNF-Klammern `[ ]` und `{ }` stehen hier neben den Terminals `"["`/`"]"` — im Scope sind das zwei
verschiedene Dinge. `[]`, `[a]` und `[a, b]` sind gültig; `[a b]` und `[a, b,]` sind ParseErrors. Der Rumpf reduziert zu `ITEMS`
selbst — ein Literal ist ein Ausdruck mit einem Wert, nicht nur eine Deponierung.

## Listen-Länge

```
rule ebnf "lengthof" SEQ end prec 85 run { _len SEQ }
```

`_len` ist ein Rechner (ADR 0072) und berührt `SEQ` nicht.

`SEQ` ist ein Wert-Slot (nil), kein `collect` (listof nil): Präzision gehört dorthin, wo eine Sequenz
*gebaut* wird, nicht wo sie gelesen wird (konzept.md §1.4/§4.4, ADR 0063/0064). `lengthof "abc"` funktioniert
deshalb genauso wie `lengthof [1, 2, 3]` — ein String ist der char-Fall der Sequenz.

## Listen-Lesezugriff

```
rule ebnf raw SEQ "[" INDEX "]" end prec 92 run { _nth SEQ INDEX }
```

`_nth` ist ebenfalls ein Rechner, `SEQ` bleibt unangetastet. `SEQ` ist ein `raw`-Slot: ein Bezeichner
kommt als Platz an, eine Liste als Wert. Auf einem Platz liest `_nth` nichts, sondern verlängert dessen
Pfad (konzept.md §4.4, ADR 0128) — `m[i][j]` ist der Platz `m` mit Pfad `[i, j]`, eine Wertposition liest
ihn durch. Darum gibt es keinen eigenen Setter: `a[i] = v`, `a[i] += v`, `a[i]++` und `m[i][j] = v` sind
die gewöhnlichen Schreiber auf diesem Platz. `=` steht bei 10, also schreibt `print (a[0] = 5)` mit Klammern.
Die
Präzedenz (92) muss stärker binden als jeder Operator, sonst faltete `a[j] > a[j + 1]` falsch, weil `>`
ebenfalls bei 50 steht und `B` nur `a` bände.

## Zahlenliterale: `numbers.prs`

```
import "numbers.prs"
```

Der Kern liest nur `digit+` als Zahl (konzept.md §1.3, ADR 0123); jedes andere ziffernbeginnende Wort —
`3.14`, `1e-5`, `0xFF`, `0b1010`, `1_000` — wäre ein Wort. `numbers.prs` macht Zahlen daraus, mit einer
**lexikalischen Regel** in der Notation von `regex.prs` (ADR 0129, 0133):

```
NUM_DECS = regex \d+ (_\d+)* end
NUMBER_RULE = _register _lexrule regex (?<NUM_ALL>
      0 [xX] _? (?<NUM_HEX> {NUM_HEXS})
    | 0 [bB] _? (?<NUM_BIN> {NUM_BINS})
    | (?<NUM_INT> {NUM_DECS}) ( \. (?<NUM_FRAC> {NUM_DECS}) )? ( [eE] (?<NUM_ESIGN> [+-])? (?<NUM_EXP> {NUM_DECS}) )?
) end _macro run NUM_LIT_M _end
```

Die Regel bestimmt, wie weit ein Zahlentoken reicht: `_` steht nur zwischen Ziffern oder direkt nach dem
Präfix. Ihre Captures geben der Aktion die Teile statt des Rohtexts. Die Aktion `NUM_LIT_M` läuft **beim
Parsen**, wenn das Token in Nud-Position steht, und einmal pro Text. `NUM_RADIX_M` setzt Hex und Binär mit
`<<`/`|` zusammen. `NUM_MANT_M` und `NUM_EXP_M` bauen Mantisse und Exponent und daraus das Float über
`_float M E` (konzept.md §1.4). Läuft ein int über, liefert die Aktion den Rohtext zurück: sie lehnt ab, und das
Token bleibt ein Wort. Eine Float-Mantisse ist bis `max_int` exakt; weitere Ziffern werden abgeschnitten, nicht
gerundet. Die Aktion muss rein sein, denn ihr Ergebnis wird pro Text gemerkt. `NUMBER_PARSE_M` liest einen
String mit derselben Regel über `_lexmatch`, nach Leerraum und Vorzeichen am Rand.

`toint`/`tofloat` stehen in derselben Datei, weil sie denselben Parser brauchen:

```
rule ebnf "toint" VALUE end prec 85 run { … ein String geht durch NUMBER_PARSE_M … _int RES }
rule ebnf "tofloat" VALUE end prec 85 run { … ein String geht durch NUMBER_PARSE_M … _float RES 0 }
```

Ein String darf ein Vorzeichen und Leerraum am Rand tragen (`toint "-42"`, `tofloat " 1.5 "`); ist er keine
Zahl — für `toint` keine ganze —, `_exec`t die Regel einen undefinierten Key, ein RunError. Jeden anderen Wert
bekommt der Kern-Builder: `toint` trunkiert Richtung Null und macht aus einem char seinen Codepoint, `tofloat`
ist `_float X 0`. prec 85, also wandelt `toint "42" + 1` vor dem Addieren, und `tofloat a / b` erzwingt eine
Float-Division.

Die Datei steht **hier**, weil ihr Parser `if`, `while`, die Vergleiche und den Lesezugriff `[ ]` braucht; davor
schreibt ProScript kein Zahlenliteral jenseits von `digit+`.

## Iteration `for … in … do`

```
FOR_LOOP_M = {
    local _INDEX = 0
    local _LENGTH = lengthof _SEQ
    while _INDEX < _LENGTH do {
        local _ELEM = _SEQ[_INDEX]
        _store _get _NAME _ELEM
        run _BODY
        ++_INDEX
    }
    _SEQ
}
FOR_M = _macro
    _local _get _NAME NIL
    run FOR_LOOP_M
_end
rule ebnf "for" place _NAME "in" _SEQ "do" macro _BODY end prec 100 run FOR_M
```

Kein neuer Opcode: eine Zählschleife aus `while` plus den beiden Zugriffsregeln direkt darüber. `_store _get
_NAME _ELEM`, nicht `_NAME = …`: `_NAME` ist place-typisiert und hält den *Namen* der Laufvariable, eine
Zuweisung bände `_NAME` selbst statt in den benannten Key zu schreiben.

**Die Laufvariable ist ein Local des umgebenden Scopes.** `FOR_M` ist wie `local` ein roher Rumpf: sein
`_local` deklariert sie im innersten Scope des Aufrufers. Ein Local in einem Block wäre falsch, denn den sähe
der Schleifenrumpf nicht: er ist über einen Makro-Slot gebunden und läuft an seiner Aufrufstelle (konzept.md
§5.3, ADR 0104). In einer Funktion oder einem Block bleibt `i` also dort, hält nach der Schleife das letzte
Element und lässt ein äusseres `i` unberührt; auf Top-Level gibt es keinen Scope, dort landet es im Dict wie
jede Top-Level-Zuweisung. Die Schleife selbst ist der Block `FOR_LOOP_M`, dessen `_store` die Variable in
diesem Local trifft. Slots und Locals tragen das `_`-Präfix, damit eine Laufvariable namens `INDEX` nicht
den eigenen Zähler trifft.

**Bewusste letzte Zeile: `_SEQ`.** Ohne sie reduzierte `for` zum `nil` der Schleife; so reduziert es zu seiner
eigenen Sequenz, komponierbar wie jedes andere Listen-Literal.

## `+` auf Sequenzen

```
PLUS_M = {
    local RES = NIL
    if typeof A >= T_SEQ then {
        RES = A
        if typeof B >= T_SEQ then {
            for ITEM in B do { RES = _append RES ITEM }
        } else {
            RES = _append RES B
        }
    } else {
        RES = _add A B
    }
    RES
}
rule ebnf A "+" B end prec 60 run PLUS_M
```

Ein zweites `+` mit derselben Form wie das arithmetische: gleiche Form ist Neudefinition, es überschattet
das alte (konzept.md §3). Was es tut, entscheidet der **linke** Operand:

| links | rechts | Ergebnis |
| --- | --- | --- |
| Sequenz | Sequenz | `b`s Elemente einzeln angehängt: `"ab" + "cd"` ist `abcd`, `"ab" + [33]` ist `ab!` |
| Sequenz | Wert | ein Element angehängt: `[1] + 2` ist `[1, 2]`, `"ab" + 'c'` ist `abc` |
| Wert | beliebig | numerisch über das alte `+`: `1 + "a"` ist ein RunError |

Ein angehängtes Element wird in `a`s Element-Tag koerziert, darum wird `33` zu `!`. Die Regel steht **nach**
`for`, damit dessen eingefangene Grammatik das numerische `+` behält. `PLUS_M` selbst sähe in einem `A + B`
seine eigene Regel (jeder Regel-Rumpf sieht sich selbst, konzept.md §3.2, ADR 0113) und rekursierte; der
numerische Fall schreibt darum `_add A B`.

## `==` / `!=` auf Sequenzen

```
rule ebnf A "==" B end prec 50 run { run EQUAL_M }
rule ebnf A "!=" B end prec 50 run { not run EQUAL_M }
```

Überschattet die Vergleiche von oben, wie `+`. Zwei Sequenzen sind gleich, wenn sie gleich lang sind und
Element für Element gleich — `"abc" == "abc"` ist wahr, `[1, [2]] == [1, [2]]` auch. Sequenz
gegen Skalar ist ungleich, kein Fehler. Zwei Skalare vergleicht es numerisch über `not _sub (_add 0 A) B` —
dieselbe `0 +`-Bewegung wie oben, in Kern-Ops, weil `+` hier schon das Sequenz-`+` ist: so ist `3 == 3.0`
wahr, ein char gleich seinem Codepoint, char gegen char läuft nicht in den char-Bereichsfehler, und zwei ints
über 2^53 vergleichen exakt, ohne Umweg über ein Float.

Die Regeln stehen **vor** `EQUAL_M`, und ihr Rumpf ist `{ run EQUAL_M }` statt `run EQUAL_M`: der Key wird erst zur
Laufzeit aufgelöst, und `EQUAL_M` parst danach mit dem neuen `==`. Dadurch vergleicht es verschachtelte
Elemente rekursiv. Alles, was über dieser Stelle steht, behält das numerische `==`; was darunter steht und
jede Benutzerzeile bekommen das neue — es kostet pro Vergleich eine Makro-Aktivierung.

## Verbundzuweisung `a += b`

```
COMPOUND_M = { … baut aus OPERATOR den Quelltext einer Regel und _exec't ihn … }
for OPERATOR in ["+", "-", "*", "/", "%", "&", "|", "^"] do {
    run COMPOUND_M
}
```

Je Operator entsteht beim Laden eine Regel der Form

```
rule ebnf place _TARGET "+=" _VALUE end
prec 10 assoc right run { _store _get _TARGET (_get _TARGET + _VALUE) }
```

als Quelltext gebaut und ge-`_exec`t. `+=` ist ein einziges Token, weil `+` und `=` dieselbe Token-Gruppe
teilen — `a += b` braucht also keinen Trick mit einem Operator-Slot. Gebaut wird zur Ladezeit, nicht pro Aufruf: jede Regel ist danach so schnell wie eine
handgeschriebene.

prec 10 und rechtsassoziativ wie `=`: die rechte Seite ist ein ganzer Ausdruck (`a *= 2 + 1` multipliziert
mit 3), das Ergebnis ist der gespeicherte Wert, `b = a += 10` kettet. Die Regeln parsen ihren Rumpf erst
beim `_exec`, also mit dem Sequenz-`+` von oben — `s += "x"` hängt an einen String an, `l += 5` an eine
Liste. Das Ziel ist ein Place, also schreibt `a[i] += v` durch den Getter (konzept.md §4.4).

## `until`-Ausdruck

```
UNTIL_M = {
    local RANGE = []
    while START < LIMIT do {
        RANGE += START++
    }
    RANGE
}
rule ebnf START "until" LIMIT end prec 80 run UNTIL_M
```

`1 until 5` baut `[1, 2, 3, 4]` — halboffen, wie Kotlins. Die Schicht ist vollständig in *Oberflächen*-Protos
geschrieben (`[]`, `while … do`, `<`, `++`, `+=` mit dem Sequenz-`+`), jedes Stück davon installiert von
einer Zeile weiter oben, und muss deshalb so spät stehen. `START++` zählt den eigenen Slot hoch; `RANGE += x`
hängt `x` als ein Element an.

### `until … step`

```
rule ebnf START "until" LIMIT "step" STEP end prec 80 run UNTIL_STEP_M
```

Eine zweite Überladung mit gemeinsamem Präfix, wie `if … then` / `if … then … else`. Ein positiver Schritt
zählt aufwärts, solange `START < LIMIT`, ein negativer abwärts, solange `START > LIMIT` — `10 until 0 step -3`
baut `[10, 7, 4, 1]`, die Grenze bleibt in beide Richtungen ausgeschlossen. Ein Schritt gegen die Richtung
liefert die leere Liste, Float-Schritte gehen. Schritt `0` liefe endlos und ist deshalb ein RunError: der
Rumpf `_exec`t den undefinierten Key `until_step_must_not_be_zero`, derselbe Trick wie bei `define` ohne
Terminal. `for i in 0 until n step 2 do` ist damit die gezählte Schleife mit Schrittweite.

## Funktionen: `define`, `run`

```
define fac N = { if N <= 1 then { 1 } else { N * (run fac (N - 1)) } }
define A max B = { if A > B then { A } else { B } }
print run fac 5        // 120
print run 3 max 7      // 7
```

Eine Funktion ist eine Regel (ADR 0103/0106). `define <Pattern> = { <Rumpf> }` liest das Pattern roh über
einen `quote`-Slot und den Rumpf als gewöhnlichen Block über einen `body`-Slot. Wörter mit Grossbuchstabe vorn
(`A`–`Z`) sind **Parameter**, alle anderen **Terminals**. `WORDS_M` zerlegt das Pattern in Tokens, so wie
ein Aufruf gechunkt wird (ADR 0135): erst an Leerraum, dann jedes Wort per `_lexmatch` über `TOKEN_SPLIT` in
Operator-Lauf, einzelnes Satzzeichen oder sonstigen Lauf. `define X plus(Y)` ergibt also `X` `plus` `(` `Y` `)`.
`TOKEN_SPLIT` wird im selben Block angelegt und wieder entfernt — installiert chunkte es schon den
Quelltext dahinter. Der Schnitt kennt nur ProScripts Gruppen, nicht eigene `tokengroup`-Regeln eines Programms
und keine Zahlliterale wie `3.14`. `CALL_PATTERN_M` baut daraus die Elementliste der Aufrufregel — Parameter als `_bind _get WORD`, denn `_get`
auf einem String liefert den Key dieses Namens. `DEFINE_M` installiert die Regel direkt auf dem Block:

```
DEFINE_M = {
    local SOURCE = PATTERN
    local ELEMENTS = run CALL_PATTERN_M
    _rule 95 _pattern ELEMENTS _end _scope BODY
}
```

Es entsteht kein Quelltext und kein Dict-Key, und `define` liefert die installierte Regel. **Rekursion** braucht
nichts weiter: jeder Regel-Rumpf sieht seine eigene Regel (konzept.md §3.2, ADR 0113), `fac` parst also den
Aufruf `run fac …` in seinem Rumpf. Sonst sieht der Rumpf die Grammatik der `define`-Zeile — eine später
installierte Regel nicht.

**Aufruf.** `run fac 5`, `run 3 max 7`, `run clamp 12 from 0 to 9`. Jede Funktion ist eine nud in der Gruppe von
`run` (prec 95), neben `run M` (ADR 0093). Ein Funktionsname ist nur hinter `run` ein Terminal und bleibt sonst
als Key frei. Ein Pattern ohne Parameter ist ein Getter: `define answer = { 42 }`, `run answer`.

**Rumpf.** Der Block läuft als Regel-Rumpf in der Aktivierung der Regel, sieht also deren Slots — die
Parameter. Jede Aktivierung hat ihre Slots für sich, eine Rekursion braucht deshalb keinen Rettungskey. Eigener
Zustand gehört in ein `local`. Der Scope ist dynamisch: ein Rumpf liest die Locals seines Aufrufers, ein nicht
deklarierter Write geht nach aussen.

**Lokale Hilfsfunktionen.** Weil ein Block während seines Laufs parst (oben, „Ausdrucks-Block"), darf ein Rumpf
eine Funktion definieren und ab der nächsten Zeile rufen:

```
define sumto N = {
    local H = define tri K = { if K == 0 then { 0 } else { K + run tri (K - 1) } }
    local R = run tri N
    _unrule H
    R
}
```

Die Grammatik ist global (konzept.md §3.1, ADR 0109): ohne `_unrule` bliebe `tri` nach dem Lauf installiert. Das
Aufräumen ist Handarbeit — ein RunError vor dem `_unrule` lässt die Regel stehen. Nach dem `_unrule` parsen die
folgenden Zeilen keinen Aufruf von `tri` mehr. Rekursiert die äussere Funktion, definiert jede Ebene ihren Helfer
neu und überschattet den der Ebene darüber; jedes `_unrule` entfernt nur die eigene Regel, die Ebene darüber
sieht danach wieder ihre. Die Zeilen nach einem `define` parsen bei jedem Lauf neu, ein Block ohne
Grammatik-Änderung nur einmal (konzept.md §5.2).

**Gegenseitige Rekursion** läuft über gespeicherte Blöcke statt über `define` (ADR 0115): `run KEY` liest den
Key erst beim Aufruf, zwei Blöcke dürfen sich also gegenseitig rufen, auch wenn der zweite beim Lesen des
ersten noch nicht existiert.

```
ISODD_M = { if N == 0 then { false } else { N = N - 1; run ISEVEN_M } }
ISEVEN_M = { if N == 0 then { true } else { N = N - 1; run ISODD_M } }
```

**Fehler.** Ein Pattern ohne Terminal (`define A B = …`) installiert nichts: `CALL_PATTERN_M` `_exec`t den
undefinierten Key `define_pattern_needs_a_terminal`, ein RunError — zwei slot-geführte Reste überschatteten
sonst `run M`. Ruft ein Rumpf eine Funktion, die es nicht gibt, ist das ein ParseError beim ersten Aufruf,
nicht an der `define`-Zeile.

Die Schicht steht am Ende, weil `WORDS_M`, `TOKENS_M` und `CALL_PATTERN_M` `+=`, `for`, `while` und Vergleiche brauchen. `DEFINE_M`
installiert mit `_rule`, nicht `_register` (ADR 0114): `PROSCRIPT_RULES` hält nur ProScripts eigene Syntax.

## Entladen: `UNLOAD_PROSCRIPT`

```
UNLOAD_PROSCRIPT = {
    _local IDX 0
    _local CNT _len PROSCRIPT_RULES
    _whilenot0 CNT _macro
        _unrule _nth PROSCRIPT_RULES IDX
        _store IDX _add IDX 1
        _store CNT _sub CNT 1
    _end
}
```

`_exec UNLOAD_PROSCRIPT` nimmt jede mit `_register` installierte Regel zurück, die Token-Gruppen und
die Zahlenregel aus `numbers.prs` eingeschlossen; danach gilt wieder nur der Kern, Kommentare eingeschlossen. Mit
`define` installierte Funktionen bleiben und laufen weiter auf ihrer eingefangenen Grammatik. Gedacht für ein
Programm, das eine eigene Sprache auf einem Kopf installieren will, den ProScript belegt. Für die Token-Gruppen
reicht Überschatten: `brainfck.prs` deklariert `tokensingle "+-<>.,[]"` als jüngere Gruppe und liest
`+++[>+<-]` Zeichen für Zeichen (ADR 0121).

Die Schleife steht in **Kernsyntax**. Eine Entfernung erreicht jeden laufenden Rumpf (konzept.md §3.1) — ein
ProScript-`for` verlöre mitten in der Schleife das `run` aus seinem eigenen `WHILE_M`-Frame. Kern-Ops hängen an
keiner Regel.

## Grenzen, ehrlich benannt

**Die Laufvariable von `for` überlebt die Schleife bis zum Ende ihres Scopes**, und auf Top-Level steht sie im
Dict. Ein echter Schleifen-Scope bräuchte einen Kern-Weg, einen Rumpf mit Aufrufstelle unter einem
zusätzlichen Scope laufen zu lassen. Auch eine leere Schleife deklariert die Variable (mit `nil`).

**Ein berechneter Key trifft einen Slot gleichen Namens.** Die Auflösung ist dynamisch (konzept.md §5.4): eine
Regel, die einen vom Aufrufer genannten Key schreibt, sähe einen eigenen Slot dieses Namens zuerst. Darum das
`_`-Präfix dieser Regeln (oben, „Namen").

**Skalare haben Länge 1.** `for x in 5 do …` läuft genau eine Iteration und scheitert dann an `_nth`.
Dokumentiert, nicht abgefangen.

**Ein Funktionsaufruf als Operand braucht Klammern.** Der letzte Slot eines Aufrufs parst bei `loosest`:
`(run fib (N - 1)) + (run fib (N - 2))`. Ein slot-geführter Aufruf nimmt ohne Klammern keinen Aufruf
als erstes Argument (ADR 0106).

**`=` kann in einem Funktions-Pattern kein Terminal sein** — es beendet das Pattern. Andere Operatoren
dürfen Terminals sein: ein Slot endet an seinem Anker, auch wenn er led ist (`define clamp X between LO and HI`).

**Ein Kopf, viele Regeln — solange der Parser sie unterscheiden kann.** Regeln auf demselben Token
koexistieren, wenn ein Token sie trennt (`if`, `[`, `run`). Eine neue Regel, die das nicht tut, überschattet die
alte still, bis `_unrule` sie zurücknimmt. Eine Sprache, die einen ProScript-Kopf anders belegen will,
entlädt ProScript besser vorher (`UNLOAD_PROSCRIPT`).

**`ebnf … end` ist eine Zeile und kennt kein `end` im Inneren.** Der Scope fängt roh bis zum ersten Wort
`end`, ein Terminal `"end"` beendet ihn also. Ein `{ … }` darf nur Terminals tragen oder iteriert nur auf seinem führenden Terminal
(ADR 0097). Scheitert das Parsen mitten im Scope, bleiben seine vierzehn Regeln installiert.

**Operatorzeichen laufen zusammen.** Benachbarte Zeichen der Operatorgruppe sind ein Token: `a<-b` ist `a`,
`<-`, `b`, keine Subtraktion eines Negativen. Ein Leerzeichen trennt. Ein `*/` im Kommentartext beendet den
Kommentar — Quotes schachteln nicht.

**Ein `}` in einem String kippt den Block.** Der `body`-Slot zählt Tokens, ohne zu parsen (ADR 0110): ein
`"}"` in einem `{ … }` schliesst den Block zu früh. Ein solcher String steht ausserhalb des Blocks in einem
Key.
