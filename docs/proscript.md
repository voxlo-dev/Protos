# ProScript — von oben nach unten gelesen

<!-- CONTRACT (bindend):
  - ZWECK: eine geführte Lesung von `examples/proscript.prs` — jede Schicht in Quellreihenfolge, mit
    der Begründung, die die Quelle selbst nicht tragen kann. ProScript ist der Beweis, dass die
    Oberflächensprache gewachsen und nicht eingebaut ist; diese Datei erklärt diesen Beweis.
  - ProScript ist ABGELEITET vom Konzept, keine zweite Wahrheitsquelle. Semantik lebt in
    `konzept.md`. Bei Widerspruch gewinnt konzept.md — diese Datei nachziehen.
  - Die Reihenfolge trägt. Abschnitte MÜSSEN der Quellreihenfolge von `proscript.prs` folgen, weil die
    Reihenfolge das Argument IST (Capture an der Definitionsstelle, konzept.md §5.1).
  - Codeblöcke sind aus der Quelle zitiert. Verbatim halten, hier nicht „verbessern".
-->

Protos startet als Dictionary und 21 Kern-Instruktionen. Alles, was man *Syntax* nennen würde — Zuweisung,
Arithmetik, Vergleich, `if`, `while`, `for`, Listen- und String-Literale, sogar Kommentare — kommt aus
`examples/proscript.prs`, einem gewöhnlichen Protos-Programm. Dieses Dokument geht diese Datei der Reihe nach
durch und erklärt, warum jede Schicht dort steht, wo sie steht.

Am besten neben der Quelle lesen. Die Abschnittsüberschriften entsprechen den Banner-Kommentaren der Quelle.

**Geladen wird mit zwei Zeilen Kern** — der Interpreter hat keinen Schalter für ProScript, weil die Sprache es
selbst kann:

```
_read PRS _word examples/proscript.prs
_exec PRS
```

`_word <token>` macht das möglich, bevor irgendeine Grammatik existiert: `"…"` ist selbst eine Regel, die
weiter unten in genau dieser Datei installiert wird — der Loader kann sie also nicht benutzen, um seinen
eigenen Pfad zu benennen. Pfade lösen gegen das Arbeitsverzeichnis auf, Beispiele laufen also aus dem
Repo-Wurzelverzeichnis.

## Die eine Regel, die die Reihenfolge festlegt

Ein Makro **friert die Grammatik ein, wie sie zur Definitionszeit war** (konzept.md §5.1, Capture an der
Definitionsstelle). Ein Makro, dessen Rumpf Oberflächensyntax benutzt, muss deshalb *nach* der Regel stehen,
die diese Syntax installiert. Diese einzige Bedingung diktiert die gesamte Anordnung der Datei:

```
Kommentar-Regel → Zuweisung → Block-Literal → Trenner → String → exec → import → print
                → Arithmetik-Makros → Arithmetik-Regeln → Increment
                → Bool-Primitive → Vergleichs-Makros → Vergleichs-Regeln
                → Logik → Conditionals → Listen-Literal → Zugriff → for → until
```

Jede Schicht darf nur benutzen, was schon über ihr steht. `EQ_M` darf `ACC - OP` schreiben, weil die
`-`-Regel bereits installiert ist; `UNTIL_M` darf `while … do` schreiben, weil `while` es ist. Verschiebt man
einen Block nach oben, hört er auf zu funktionieren — nicht mit einem Syntaxfehler, sondern indem er still
eine Grammatik einfriert, der die benötigte Regel fehlt.

## Präzedenz-Karte

Höher bindet stärker. Bitwise sitzt **über** der Arithmetik, bewusst — das vermeidet Cs `a & 3 == 1`-Falle.

| prec | Regeln |
| --- | --- |
| 100 | `if … then … else`, `while … do`, `for … in … do` |
| 95 | `" … "`, `/* … */`, `exec`, `import` |
| 92 | `a [ i ]` |
| 91 | `++x`, `--x`, `x++`, `x--` |
| 90 | `( … )`, `{ … }`, `[ … ]` |
| 85 | `lengthof` |
| 81 / 80 | `~`, unäres `-`, `until` |
| 72 / 71 / 70 | `&`, `^`, `\|` |
| 61 / 60 | `*` `/` `%`, `+` `-` |
| 50 | `==` `!=` `<` `>` `<=` `>=` |
| 45 | `a ( i ) = v` |
| 40 | `print` |
| 32 / 31 / 30 | `not`, `and`, `or` |
| 10 | `=` |
| 0 | `;` |

Die Literal-Regeln (95) sind ein Sonderfall: beide sind nud-Regeln, deren Head das führende Terminal ist und
deren einziger Slot beidseitig von Terminals eingezäunt ist. Es gibt nichts, womit sie konkurrieren, die Zahl
ist also **inert** — gemessen, nicht angenommen. 95 steht trotzdem da, weil es die Konvention für primäre
Ausdrücke ist.

## Kommentare kommen zuerst

```
_rule 95 _quote _word /* _bind CMT _word */ _end   _macro _end
```

`/*` und `*/` stehen in keiner Zeile des Interpreters. Sie sind gewöhnliche Terminals, die diese Regel
mitbringt, und `_quote` (konzept.md §3.4a) reicht der Regel die rohe Spanne dazwischen. Das Makro ist das leere
`_macro _end` — es wirft den Slot weg und reduziert zu nil, was einen Kommentar zu einem Ausdruck macht, der
zu nichts auswertet. Inline geschrieben, weil ein benanntes `nop` vor dieser Regel definiert sein müsste, also
bevor `=` existiert.

Das Pattern ist ein **nackter** `_quote` — kein `_pattern … _end`-Wrapper. `_rule <prec>` akzeptiert ein
`_opt`/`_rep`/`_quote` direkt als sein ganzes Pattern (§3.1); ein `_quote` installiert, weil sein öffnendes
Terminal der Head ist, ein `_opt`/`_rep` allein könnte es nicht (kein Head-Terminal, `T-023`).

Die zwei Kommentarformen sind nicht austauschbar, und die Aufteilung ist bewusst:

- `//` wird auf der Chunking-Ebene verworfen, bevor Tokens existieren. Es ist positionslos — überall erlaubt,
  auch mitten im Block und nach einer Core-Op. Diese eine Form kennt der Tokenizer noch (konzept.md §1.3).
- `/* … */` ist ein **Ausdruck**. Es ist nur dort erlaubt, wo ein Ausdruck stehen darf, ist einzeilig, und sein
  Text *wird tokenisiert* — ein Chunk darin, der mit einer Ziffer beginnt, muss also eine gültige Zahl sein.

## Zuweisung

```
_store ASSIGN_M _macro _store _get VAR VAL VAL _end
_ruleright 10 _pattern _bindkey VAR _word = _bind VAL _end   ASSIGN_M
```

Mit `_store` geschrieben statt mit `=`, weil `=` noch nicht existiert — dies ist die Regel, die es installiert.
`VAR` trägt `_bindkey`, bindet also den *Bezeichner* statt seines Werts (konzept.md §4.4, §3.3); `VAL` trägt
`_bind`, der Default-Sort mit genau einem Deref — keine Deklaration nötig, der Sort kommt aus der Keyword an
der Slot-Stelle selbst (ADR 0065). Das nackte `VAL` am Ende des Rumpfs ist das Ergebnis — das macht die
Zuweisung zu einem Ausdruck und lässt `a = b = 1` funktionieren.

prec 10, nicht 0: prec 0 gehört dem Statement-Trenner, der loser binden muss als alles andere.

## Block-Literal `{ … }`

```
BLOCKLIT_M = _macro BLOCK_M _end
_rule 90   _pattern _word { _binddefer BLOCK_M _word } _end   BLOCKLIT_M
```

`{ e }` ist Zucker für `_macro e _end`: der `_binddefer`-Slot parst `e` normal und bindet die Slice als Makro
(konzept.md §3.4b), und das Makro reduziert zu genau diesem Makro — dieselbe Bewegung, die `IDENT_M` für
Klammern macht. Ein Block ist damit speicher- und übergabefähig: `x = { a ++ }` legt ein Makro in `x`, `exec x`
führt es aus.

Weil dem Slot `}` als Terminal folgt, parst er beim `loosest` floor — Zuweisungen passen hinein
(`{ a = 1 + 1 }`).

Er sitzt so früh, weil die Schichten darunter ihn benutzen: `SEQ_M`, `STR_M` und `LIST_M` sind alle als
`{ SLOT }` statt `_macro SLOT _end` geschrieben.

**Grenze:** genau ein Ausdruck. Core-Ops (`_print 100`) sind Units, keine Ausdrücke, und mehrzeilige Rümpfe
scheitern an der rein lexikalischen Segmentierung — für die bleibt `_macro … _end` die Form.

## Statement-Trenner `;`

```
SEQ_M = { STMTREST }
_ruleright 0 _pattern _bind STMT _word ; _opt _bind STMTREST _end _end   SEQ_M
```

`a ; b ; c` verkettet Ausdrücke innerhalb *einer* Unit; das Ergebnis ist der letzte, wie Cs Komma-Operator.
Rechtsassoziativ, `a ; b ; c` gruppiert also als `a ; (b ; c)`, und der rechte Slot parst beim `loosest` floor.

Der rechte Operand steht in einem `_opt` (konzept.md §3.4), FOLLOW-gegatet auf das Unit-Ende: `a ; b ;` parst
jetzt, statt ein ParseError zu sein. Fehlt `STMTREST`, bindet `_opt` `Nil`, und die Unit selbst wertet zu `Nil`
aus — ein trailing `;` verwirft also den Wert von `a ; b`, bewusst außerhalb dieses Runs repariert (`_typeof`,
falls gebraucht).

Ein Trenner ist strukturell **infix**, nicht postfix: eine Postfix-Regel (`_bind STMT _word ;`) endet nach dem
`;`, `led_loop` sieht dann eine nud-Regel und stoppt — „trailing token". EOL bleibt der Instruktions-Terminator;
`;` erweitert ihn dorthin, wo kein Newline hinkann — vor allem in `{ … }`.

**Wo es nicht funktioniert:** nach einer Core-Op. `_print 1 ; /* c */` ist ein ParseError, weil eine Core-Op
ihre eigene Unit per Arität beendet — das `; …` wird eine frische Unit mit nichts zu ihrer Linken. Dieselbe
Klasse trifft `_rule`/`_ruleright`: seit sie selbst Core-Ops sind (konzept.md §3.1), beendet auch eine
`_rule`-Zeile ihre Unit exakt bei ihrem letzten Operanden — ein nachgestellter `/* … */`-Kommentar muss also
auf seine eigene Zeile. Für nachgestellte Kommentare `//` benutzen.

## String-Literal und `exec`

```
STR_M = { STR }
_rule 95 _quote _word " _bind STR _word " _end   STR_M

RUN_M = _macro _exec RUNMACRO _end
_rule 95 _pattern _word exec _bindmacro RUNMACRO _end   RUN_M
```

`"` ist ein Terminal, das die Regel mitbringt, genau wie `/*`. String-Literale müssen so früh installiert
werden, dass alle späteren ProScript-Zeilen und jedes Programm sie nutzen können.

`exec` hebt das Ergebnis-Register eines Makros in Ausdrucksposition — so, wie `a + b` das Ergebnis von `ADD_M`
einfängt (konzept.md §4.3). Das macht ein Makro-Resultat speicherbar: `x = exec inc`. Nötig, weil `_exec` eine
Core-Op ist und Core-Op-Operanden flach sind und nicht komponieren — `x = _exec inc` ist keine gültige Syntax.
Komposition ist bewusst Aufgabe der Grammatik-Schicht.

`RUNMACRO` trägt `_bindmacro` statt des generischen `_bind`: `exec` erwartet einen Makro-Wert, und diese
Keyword sagt das an der Slot-Stelle selbst — Deref plus Tag-Check, statt einer separaten Deklaration
(konzept.md §3.3, ADR 0065).

## Import

```
IMPORT_M = _macro _read IMPSRC IMPPATH   _exec IMPSRC   _del IMPSRC _end
_rule 95 _pattern _word import _quote _word " _bind IMPPATH _word " _end _end   IMPORT_M
```

`import "lib.prs"` lädt und treibt eine andere Protos-Quelle. Es gibt keine Kern-Instruktion dafür und keinen
`_load`-Opcode — es ist `_read` komponiert mit `_exec`, weshalb `import` in keiner Zeile OCaml erscheint. Es
steht hier, weil das Pfad-Literal dasselbe `_quote`-Idiom braucht, das `STR_M` direkt darüber einführt.

**Der Pfad ist ein Key, nie ein Literal.** `_read IMPSRC IMPPATH` liest seine Operanden als rohe Tokens; ein
`"…"` an dieser Stelle wären zwei Tokens und ein Wort, kein String. `import "lib.prs"` funktioniert, weil das
*Pattern der Regel* das Anführungszeichen besitzt und den fertigen String an `IMPPATH` reicht — der Kern weiß
nicht, was ein Anführungszeichen ist.

**Warum `_exec` auf einem String und nicht auf einem Makro-Rumpf.** Ein Makro-Rumpf wird bei der ersten
Aktivierung vollständig segmentiert und unter *einer* eingefrorenen Grammatik geparst (konzept.md §5.2). Eine
importierte Datei, die eine Regel installiert, sähe sie für ihre eigenen späteren Units also nicht — Import
wäre auf Dateien beschränkt, die keine Syntax wachsen lassen, also auf den uninteressanten Fall. `_exec` auf
einem String treibt ihn stattdessen wie einen verschachtelten Top-Level, Unit für Unit, sodass eine Datei die
Syntax nutzen kann, die sie gerade installiert hat.

Drei Konsequenzen, die man kennen sollte:

- Die Grammatik, die eine importierte Datei installiert, bleibt installiert. Dict, Grammatik und
  Body-Id-Zähler sind geteilt, nicht gestapelt.
- **Keine Idempotenz.** Zweimal importiert ist zweimal ausgeführt. Ein „einmal laden"-Register kann nicht auf
  `_read` sitzen (das muss eine Datendatei wiederholt lesen dürfen) — die Regel ist: Schichten linear stapeln.
- `IMPPATH` und `IMPSRC` sind gewöhnliche globale Keys, ein verschachtelter Import überschreibt sie. Harmlos:
  `_read` ist fertig, bevor `_exec` läuft, und `_exec` dereferenziert den Wert einmal, bevor es treibt. Das
  nachgestellte `_del IMPSRC` ist Hygiene — sonst läge der volle Text jeder importierten Datei für immer im
  Dict.

Fehler behalten ihre Position: ein Token trägt seinen Quellennamen, ein Fehler in einer importierten Datei
benennt also diese Datei und ihre Zeile, nicht die des Importeurs (konzept.md §6.5).

## print

```
PRINT_M = _macro _print PRINT _end
_rule 40  _pattern _word print _bind PRINT _end   PRINT_M
```

Ein dünner Ausdrucks-Wrapper um die Core-Op `_print`, damit `print x` in einem Rumpf oder einer Statement-Kette
stehen kann. prec 40 sitzt über den Logik-Operatoren, aber unter Arithmetik und Vergleich, sodass `print a + b`
und `print a == b` das Erwartete drucken.

## Arithmetik und Bitwise

```
NEGONE = 0
_sub NEGONE 1                        /* in-place; NEGONE = -1 */
IDENT_M   = _macro ACC _end
ADD_M     = _macro _add ACC OP _end
…
BNOT_M    = _macro _xor ACC NEGONE _end  /* x ^ -1 = ~x (Zweierkomplement) */
```

Erst alle elf Makros, dann alle elf Regeln. Sie müssen getrennte Durchläufe sein: die Makros benutzen nur
Core-Ops, die Regeln installieren die Syntax, die die *nächste* Schicht braucht.

`ACC` und `OP` sind nicht vorbelegt — sie bekommen erst Sort und Wert, wenn eine der Regeln unten sie mit
`_bind` bindet (konzept.md §3.3, ADR 0065). Es gibt keine Deklaration mehr, die vorher lesbar wäre.

`NEGONE` wird per Subtraktion gebaut statt hingeschrieben, weil ein negatives Literal nicht lext — ein
Vorzeichen ist eine eigene NEG-Regel, kein Teil der Zahl (konzept.md §1.3). `_sub` schreibt sein Ergebnis in
den ersten Operanden zurück, `NEGONE = 0` gefolgt von `_sub NEGONE 1` ist also ein In-Place-Dekrement.

### Increment und Decrement

```
PRE_INC_M  = _macro _add _get VAR 1 _end
POST_INC_M = _macro
    _store TEMP _get VAR
    _add _get VAR 1
    TEMP
_end
```

Pre (`++x`): in-place erhöhen, der **neue** Wert ist das Ergebnis. Post (`x++`): den alten Wert in `TEMP`
retten, in-place erhöhen, der **alte** Wert ist das Ergebnis. Beide binden `VAR`, sind also lvalues.

Post braucht **hohe** Parse-Präzedenz (91): der Key-Guard akzeptiert als lead-Slot nur ein nacktes Atom, `++`
muss also direkt an den Bezeichner binden. Prefix (nud) und Postfix (led) teilen sich den Token `++`
konfliktfrei — die nud/led-Rolle folgt aus `pattern[0]`.

Das Zurückschreiben geschieht **sofort** bei Auswertung des Teilbaums (Post-Order, links→rechts), nicht
deferred bis zu einem sequence point wie in C. Beobachtbar bei Mehrfachreferenz: `a++ * a` mit `a=5` liefert
`5 * 6 = 30` (das zweite `a` liest bereits den erhöhten Wert), nicht `25`. Wohldefiniert statt C-UB, und
unabhängig von `_binddefer`: hier geht es um Write-Ordering, nicht um verzögerte Reads.

## Bool-Primitive

```
true = 1
false = 0
ISZERO_M = _macro
    RES = true                 /* Default; ACC == 0 (Schleife laeuft nicht an) */
    _whilenot0 ACC _macro        /* Trigger genau wenn ACC != 0 */
        ACC = 0                /* break */
        RES = false
    _end
    ACC = RES
_end
```

Es gibt keine Verzweigungs-Instruktion. `if` und jeder Boolean sind **Einmal-Schleifen** (konzept.md §6.2): der
Default-Wert deckt den Fall „Schleife startet nie" ab, und der Rumpf — der den Key sofort auf einen
nicht-triggernden Wert schreibt, also `break`t — deckt den Fall „Schleife startet einmal" ab.

`ISZERO_M` und `ISNEG_M` passen jeweils zur natürlichen Testrichtung ihrer Schleife (`_whilenot0` triggert bei
≠ 0, `_whileneg` bei < 0), keins braucht also ein Hilfs-NOT. `NOT_M = ISZERO_M` — logisches NOT und „ist null"
sind dieselbe Operation, und sie kanonisiert dabei mit.

## Vergleiche

```
GT_M = _macro
    TEMP = ACC  /* ACC darf nicht selbst in Expressions als OP auftauchen!! */
    ACC = OP - TEMP
    _exec ISNEG_M
_end
```

Float-sicher ohne ±1-Trick, durch Vertauschen der Operanden: `a < b` ⇔ `a-b < 0`, `a > b` ⇔ `b-a < 0`, und
`>=`/`<=` sind die Negationen.

Der `TEMP`-Tanz in `GT_M`/`LE_M` ist die **ACC/OP-Aliasing-Regel** (konzept.md §4.2): ein Slot-Key darf nicht
als nackter Operand in einer Expression stehen, die ihn bindet. `ACC = OP - ACC` bände `ACC` für die
Subtraktion, während es noch der linke Operand ist. Erst über `TEMP` retten.

## Logik, kurzschließend

```
AND_M = _macro
    RES = false                /* Default; links falsch -> Ergebnis false, OPD ungenutzt */
    _whilenot0 ACC _macro        /* Trigger genau wenn links wahr */
        ACC = exec OPD
        _exec NOT_M
        _exec NOT_M            /* kanonisieren; nonzero -> 1 , 0 -> 0 */
        RES = ACC
        ACC = 0                /* break (muss die letzte ACC-Schreibung sein) */
    _end
    ACC = RES
_end
```

Der rechte Operand kommt als Makro in `OPD` über `_binddefer` (konzept.md §3.4b) und läuft **nur**, wenn der
linke die Antwort offen lässt. `ACC = exec OPD` liest den Rückgabewert *nach* der Aktivierung, es macht also
nichts, dass der aktivierte Code `ACC`/`OP`/`OPD` selbst verwüstet — dieser Teil ist verschachtelungssicher.

`and` bindet direkt an die natürliche Richtung von `_whilenot0` („wenn links wahr, werte rechts aus"). `or` ist
die entgegengesetzte Richtung, nur **`OR_M`** braucht also ein Hilfs-NOT, um den Trigger zu drehen.

Dieses Hilfs-NOT muss **vor** `RES = true` stehen. `NOT_M` *ist* `ISZERO_M`, und das benutzt `RES` selbst als
Scratch — die umgekehrte Reihenfolge lässt `NOT_M` den gerade gesetzten Default überschreiben, und `or` liefert
still `(not links) and rechts`. Der verschachtelungssichere Teil oben deckt das nicht ab: er gilt für den
*aufgeschobenen* Operanden, dessen Rückgabewert nach der Aktivierung gelesen wird. Ein direktes `_exec` eines
Hilfsmakros ist die andere Sorte Aufruf — sein Scratch überlappt mit dem eigenen. Dieselbe Wurzel wie die
Verschachtelungsgrenzen unten: globales Scratch ohne Makro-Hygiene.

Der Rückgabewert von `OPD` ist beliebig (nonzero = wahr), zwei NOTs kanonisieren ihn auf 0/1, bevor er `RES`
erreicht. Die brechende `ACC`-Schreibung ist deshalb bewusst die **letzte** Rumpfzeile — danach zu
kanonisieren würde den Schleifen-Key wieder nonzero setzen und die Schleife liefe zweimal.

## Conditionals

```
IF_ELSE_M = _macro
    RUNELSE = true             /* Default; if-Zweig laeuft nicht -> else noetig */
    RUNIF = ACC                /* Bedingung festhalten, bevor der Rumpf ACC klobbert */
    _whilenot0 RUNIF _macro
        RUNIF = 0              /* break */
        RUNELSE = false
        _exec TRUE_M
    _end
    _whilenot0 RUNELSE _macro    /* else-Zweig; nur falls if-Zweig nicht lief */
        RUNELSE = 0
        _exec FALSE_M
    _end
_end
```

Eine Regel deckt beide Formen ab: der else-Zweig ist ein `_opt`-Sub-Pattern. Fehlt `else`, bindet `_opt`
`FALSE_M = Nil`, und `_exec Nil` ist ein No-op — dasselbe Makro ist mit und ohne `else` korrekt.

`RUNIF` ist der Schleifen-Key, **nicht `ACC`**. `_exec TRUE_M` kommt notwendig nach dem `break`, und jede
Arithmetik im then-Zweig verwüstet `ACC` als Scratch — die Bedingung läse sich sonst wieder nonzero und die
Schleife endete nie. Ein Makro, das Code aktiviert, den es nicht kontrolliert, braucht seinen eigenen
Schleifen-Key.

```
WHILE_M = _macro
    ACC = exec EVAL_M
    _whilenot0 ACC _macro
        _exec WBODY_M
        ACC = exec EVAL_M
    _end
_end
```

Die Bedingung ist ein `_binddefer`-Slot: `while i < 10 do …` schreibt sie nackt, der Parser wickelt die
konsumierte Slice in `_macro … _end`, `WHILE_M` kann sie also pro Iteration neu treiben. `WBODY_M` ist ein
**eigener** Rumpf-Slot — siehe „Grenzen, ehrlich benannt" am Ende.

## Listen-Literal

```
LIST_M = { LIST }
_rule 90 _pattern
    _word [ _opt _collect _bind LIST _end
        _rep _word , _collect _bind LIST _end
    _word ]
_end LIST_M
```

`_rep`/`_collect _bind` sammeln eine variable Anzahl Werte zu einer `listof nil` (konzept.md §3.4, ADR 0065).
Das Komma ist **Pflicht-Trenner** (ADR 0068, löst ADR 0016 ab): ein optionaler führender Wert (`_opt
_collect`, außerhalb eines `_rep` — konzept.md §3.4), gefolgt von `, Wert`-Paaren. `[ ]`, `[ a ]` und
`[ a, b ]` sind gültig; `[ a b ]` (fehlendes Komma) und `[ a, b, ]` (trailing Komma) sind ParseErrors. Die
beiden `_collect`-Slots teilen `dst = LIST` und konkatenieren — der optionale erste Wert plus die `_rep`-Folge
ergeben zusammen eine Sequenz.

Das Makro **reduziert zu `LIST`**, wie `IDENT_M` zu `ACC`: ein Literal ist ein Ausdruck mit einem Wert, nicht
nur eine Deponierung. `S = [ 1 2 3 ]` bindet die Sequenz, `for x in [ 1 2 3 ] do …` iteriert darüber.

## Listen-Zugriff — und warum Lesen und Schreiben verschiedene Klammern nutzen

```
LIST_LEN_M = _macro  _len LSEQ  _end
_rule 85 _pattern _word lengthof _bind LSEQ _end   LIST_LEN_M

LIST_GET_M = _macro  _nth LSEQ LIST_INDEX  _end
_rule 92 _pattern _bind LSEQ _word [ _bind LIST_INDEX _word ] _end   LIST_GET_M

LIST_SET_M = _macro  _setnth _get LIST_VAR LIST_INDEX LIST_VAL   LIST_VAL  _end
_rule 45 _pattern _bind LIST_VAR _word ( _bind LIST_INDEX _word ) _word = _bind LIST_VAL _end   LIST_SET_M
```

Alle drei sind Oberflächen-Regeln über Opcodes, die schon existieren — hier wächst kein Kern.

**Kein Scratch-Key nötig**, obwohl `_len`/`_nth` dem ACC/OP-Idiom folgen und in ihren ersten Operanden
schreiben. Der erste Operand *ist* der Slot-Key, und ein Slot hält eine **Kopie** des gebundenen Werts
(Sequenzen sind persistente, unveränderliche Maps) — `_len LSEQ` überschreibt also `LSEQ` mit der Länge, lässt
das `a` des Aufrufers unberührt, und der eigene Wert der Instruktion macht das Makro zur Länge reduzieren.

**Der Lese-Slot ist `_bind` (nil), nicht `_collect _bind` (listof nil).** `LSEQ` koerziert bewusst nicht,
während `LIST` beim Literal eine Sequenz sammelt: Präzision gehört dorthin, wo eine Sequenz *gebaut* wird,
nicht wo sie gelesen wird. Der
`nil`-Slot bringt drei Dinge auf einmal: `lengthof " abc "` und `s [ 1 ]` funktionieren (ein String ist der
char-Fall der Sequenz, und Lesen sollte sich nicht darum kümmern), und `[ 10 20 30 ] [ 1 ]` funktioniert.
`ITSEQ` bei `for` ist aus demselben Grund `nil`. Der dritte Punkt hatte damals einen zweiten Grund — ein
typisierter Sequenz-Slot lehnte jeden Regel-Ausdruck schon am Bind-Guard ab —, der seit ADR 0064 entfallen
ist; der erste Grund trägt die Entscheidung ohnehin allein: ein typisierter Slot *coerciert*, und beim Lesen
ist das falsch (ADR 0063).

**Die Präzedenzen tragen.** Ein Zugriff ist ein primärer Ausdruck und muss stärker binden als jeder Operator,
das kaufen 92 und 85. Bei 50 wären beide auf Weisen kaputt, die nur in echtem Code auftauchen:

- `lengthof a - 1` würde `lengthof ( a - 1 )` — der Slot ist letztes Pattern-Element, parst also bei der
  Regel-Präzedenz, und `-` (60) faltete sich hinein.
- `a [ j ] > a [ j + 1 ]` bräche, weil `>` ebenfalls 50 ist: `OP` bindet nur `a`, und `[ j + 1 ]` faltet danach
  über dem *fertigen* Vergleich. Gemessen wurde das als Bind-Guard-Fehler; seit ADR 0064 fiele derselbe
  Fehlgriff erst zur Laufzeit auf.

**Lesen ist `a [ i ]`, Schreiben ist `a ( i ) = v`.** Diese Asymmetrie ist **erzwungen, nicht gewählt**, und
sie ist eine Eigenschaft der ganzen Grammatik, nicht der Listen:

- Pro Token ist genau **eine** led-Regel erreichbar — die jüngste. Ein Setter auf `[` würde den Getter nicht
  ergänzen, sondern löschen; danach stürbe ein einfaches `a [ 1 ]` als `expected terminal "="`.
- `(` war auf der led-Seite frei, weil `IDENT_M` eine **nud**-Regel ist und nud und led getrennte Maps sind.
  Gruppierung bleibt also unberührt: `( 2 + 3 ) * 4` ergibt weiter 20.
- Der Setter braucht außerdem einen **lvalue**, da `_setnth` eine *neue* Sequenz zurückschreibt. Der Head-Slot
  einer led-Regel kommt aus `left` und bleibt genau deshalb ein roher Key.

`LIST_VAR`/`LIST_VAL` sind bewusst eigene Slots statt `VAR`/`VAL` der Zuweisung: der rvalue kann selbst ein
`=` enthalten, das jene sonst mitten in der Regel überschriebe.

## Iteration `for … in … do`

```
FOR_M = _macro
    ITID  = 0
    ITREM = lengthof ITSEQ         // Countdown UND Schleifenkey
    _whilenot0 ITREM _macro        // kein `while`: sonst waere jedes `while` im Rumpf verschachtelt
        ITCUR = ITSEQ [ ITID ]
        _store _get ITVAR ITCUR    // in den benannten Key schreiben, nicht in den Slot ITVAR
        _exec ITBODY
        ++ ITID
        -- ITREM
    _end
_end
_rule 100 _pattern _word for _bindkey ITVAR _word in _bind ITSEQ _word do _bindmacro ITBODY _end   FOR_M
```

`ITVAR` trägt `_bindkey` (die Laufvariable ist ein lvalue, kein deref'ter Wert) und `ITBODY` `_bindmacro` (ein
Makro-Wert, `_exec`-fähig) — beide vormals per `_type` deklariert, jetzt an der Slot-Stelle selbst gespellt
(ADR 0065).

Kein neuer Opcode — dieselbe Bewegung, die aus `if` eine Regel machte: eine Zählschleife aus `_whilenot0` plus
den beiden Zugriffsregeln. `ITREM` zählt die Restlänge herunter *und* ist der Schleifen-Key.

Zwei Zeilen darin sehen austauschbar aus und sind es nicht:

- **`_whilenot0`, nicht `while … do`.** Über `while` geschrieben wäre das Makro kürzer, aber `while`s eigene
  Slots (`EVAL_M`/`WBODY_M`) wären dann für die ganze Schleife belegt — jedes `while` im `for`-Rumpf wäre ein
  verschachteltes `while`, genau der Fall, den die Grenzen-Tabelle unten mit ❌ markiert.
- **`_store _get ITVAR ITCUR`, nicht `ITVAR = …`.** `ITVAR` ist key-typisiert und hält den *Namen* der
  Laufvariable. Eine Zuweisung bände `ITVAR` selbst als lvalue und schriebe das Element in den Slot statt in
  `x`.

Weil `string` nur der char-Fall der Sequenz ist, läuft **dieselbe** Regel über Text: `for c in " abc " do …`
liefert Codepoints.

## `until`

```
UNTIL_M = _macro
    USEQ = [ ]
    UCUR = FROM
    while UCUR < TO do _macro
        _append USEQ UCUR
        ++ UCUR
    _end
    USEQ
_end
_rule 80 _pattern _bind FROM _word until _bind TO _end   UNTIL_M
```

`FROM`/`TO` bleiben `_bind` (nil) — keine Deklaration nötig, sie werden erst beim Match dieser Regel gebunden.
`USEQ` selbst trägt keine Bind-Keyword: es ist ein reiner Rumpf-Scratch-Key, kein Slot.

`1 until 5` baut `[ 1 2 3 4 ]` — halboffen, wie Kotlins. Das nackte `USEQ` am Ende macht es zu einem Ausdruck
mit einem Wert, es komponiert also: `for i in 0 until 10 do …`.

Das ist die neueste Schicht und die, die den Sinn der ganzen Datei am besten zeigt. Sie ist in *Oberflächen*-
Protos geschrieben — `[ ]`, `while … do`, `<`, `++` — jedes Stück davon installiert von einer Zeile darüber.
Genau deshalb muss sie zuletzt stehen.

## `_typeof`-Id-Aliase

```
T_NIL     = 0
T_KEY     = 1
T_MACRO   = 2
T_PATTERN = 3
T_NT      = 4
T_INT     = 5
T_FLOAT   = 6
T_CHAR    = 7
T_SEQ     = 16
T_STRING  = 23
T_LIST    = 16
```

Reine Zahlen-Aliase auf die `_typeof`-Id-Tabelle (konzept.md §2, ADR 0067) — SHOUTY geschrieben wie `NEGONE`,
weil eine nackte `nil`/`key`/`macro` hier wie ein Sort-Wort läse, obwohl die Pattern-Sprache seit ADR 0065
keine Sort-Wörter mehr kennt. `T_CHAR` ist reserviert (`T-020`; ein Zeichen ist heute ein int), `T_SEQ` ist der
Stride für rekursive Sequenz-Ids (`16 + <Element-Id>`), `T_STRING`/`T_LIST` sind die häufigsten konkreten
Fälle. `_typeof T x` vergleicht mit `_sub`, es gibt keine eigene `==` für Ids.

## Grenzen, ehrlich benannt

**Verschachtelung.** Eine Regel, deren Makro einen Slot-Key über die Aktivierung fremden Codes hinweg braucht,
verschachtelt nicht. Die Keys sind global, die innere Aktivierung überschreibt sie:

| Konstrukt | verschachtelt? | warum |
| --- | --- | --- |
| `if` in `if` | ✅ | braucht nichts nach `_exec TRUE_M`; `RUNIF`/`RUNELSE` sind nach jedem `if` beweisbar 0 |
| `if` in `while` | ✅ | seit `while` sein eigenes `WBODY_M` hat — siehe unten |
| `for` in `while` | ✅ | `for` fasst `ITBODY` an, nicht `EVAL_M`/`WBODY_M` des `while` |
| `while` in `for` | ✅ | Spiegelbild des obigen |
| `while` in `while` | ❌ | das innere überschreibt `EVAL_M`/`WBODY_M`, die das äußere je Iteration noch braucht |
| `for` in `for` | ❌ | `ITID`/`ITREM`/`ITCUR`/`ITSEQ` sind globales Scratch |

Deshalb benutzt `FOR_M` `_whilenot0` und nicht `while … do`. Die allgemeine Auflösung wären frame-lokale
Slot-Keys (Makro-Hygiene, konzept.md §5.4); bis dahin gilt die Faustregel: ein Schleifen-Konstrukt pro
Verschachtelungsebene, `for` und `while` dürfen frei gemischt werden.

**Skalare haben Länge 1.** `for x in 5 do …` läuft genau eine Iteration und scheitert dann an `_nth`.
Dokumentiert, nicht abgefangen.

**Rumpf-Slots sind makro-typisiert.** Inline `_macro … _end` funktioniert; ein `{ … }`-Literal nur über einen
Key (`B = { … }` … `for x in L do B`). Gilt für `if`/`while` gleichermaßen.

**`while` braucht seinen eigenen Rumpf-Slot.** Teilte es sich `TRUE_M` mit `if`, führte die Schleife ab der
zweiten Runde den if-Zweig statt ihres eigenen Rumpfes aus und terminierte nicht: `WHILE_M` liest den Rumpf je
Iteration frisch aus dem Dict, ein `if` darin bindet seinen Rumpf-Slot bei jeder Aktivierung neu. Kein Fehler,
ein Hänger. Der Rumpf-Slot heißt darum `WBODY_M`. Dieselbe Falle trifft jedes neue Konstrukt, das einen
existierenden Slot-Key wiederverwendet.

**Eine led-Regel pro Token.** Die jüngste unter einem Head-Token installierte Regel verdeckt jede ältere
vollständig — es gibt keine geordnete Wahl und kein Backtracking. Deshalb musste der Listen-Setter auf `( )`
ausweichen, und es ist eine Falle für jede künftige Infix-Regel, die sich einen Token teilen will.

**Ziffern-geführte Chunks in `/* … */`.** Der Text des Kommentars wird tokenisiert, `(siehe oben)` mit einer
führenden Ziffer wäre also ein Lex-Fehler — ein Chunk, der mit einer Ziffer beginnt, muss eine gültige Zahl
sein.
