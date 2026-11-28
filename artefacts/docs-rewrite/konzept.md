# Selbst-erweiternde Rewriting-Sprache — Konzeptpapier

Eine minimale Sprache, die ihre Oberflächensyntax zur Laufzeit definiert und neu parst. Ein kleiner
dictionary-basierter Kern wird über eine Meta-Schicht (`_word`/`_bind`/`_pattern`/`_macro`/`_rule`) in
eine benutzer-erweiterbare Syntax gebootstrappt. Es gibt keine feste Grammatik: Zuweisung, Arithmetik,
Vergleich, `if`, `while`, `for`, Funktionen, Listen- und String-Literale, selbst Kommentare entstehen aus einem
gewöhnlichen Protos-Programm (ProScript, §9).

Das Ausführungsmodell ist ein **inkrementeller Einzelpass-Interpreter** mit **First-class-Makros**: die
gesamte Quelle wird einmal tokenisiert, danach Unit für Unit *geparst und sofort ausgewertet* — jede Unit
mit der Grammatik, die zu ihrem Zeitpunkt gilt. Das ist das Fexpr-/Operative-Modell: ein *Fexpr* ist eine
Prozedur, die ihre Operanden **unausgewertet als Daten** erhält und selbst entscheidet, wann und mit welcher
Grammatik sie ausgewertet werden. Ein Makro in Protos ist genau das.

Geistesverwandte: Forth (Outer Interpreter, immediate words), Kernels vau-Kalkül (`$vau`, Shutt 2010, die
disziplinierte Fassung des Operativen), Pratt (Operator-Präzedenz), PEG (geordnete Wahl). Der Preis des
Modells ist bewusst bezahlt und in §7.2 benannt: sobald unausgewerteter Code first-class beobachtbar ist,
sind allgemeine statische Programmtransformationen unkorrekt (Wand 1998).

---

## 1. Kernmaschine

### 1.1 Zustandsmodell: Dict + Frame-Stack

Ein globales Dictionary `mem: key → value` hält den **dauerhaften Programmzustand**. Daneben steht ein
**Callstack aus Aktivierungsrahmen** — ein *Frame* pro laufender Makro-Aktivierung bzw. für das Top-Level.
Ein Frame hält Rumpf-Identität, Result-Register und seine **Umgebung**: eine Liste von Namensräumen, der
innerste zuerst (ADR 0101). Eine Regel-Aktivierung legt ihre Slots in einen eigenen Namensraum, ein
`_scope`-Makro öffnet pro Lauf einen für seine `_local`-Deklarationen; beide verfallen mit der Aktivierung.
Jeder Zugriff auf einen Key löst von innen nach aussen auf und landet zuletzt im Dict (§5.4). Der Stack selbst
ist nicht adressierbar: ein Programm sieht Namensräume nur über die Keys, die in ihnen stehen.

### 1.2 Ausführungsmodell in einem Satz

```
tokenisiere gesamte Quelle            (unter den lexikalischen Regeln, §1.3)
loop: parse nächste Unit mit aktueller Grammatik → evaluiere sofort
```

Der Forth-Outer-Interpreter-Loop. „Parse" und „Run" verschmelzen pro Unit; eine Unit wird genau dann
geparst, wenn ihre Syntax bereits definiert ist. Eine Unit kann ihren eigenen Parse nicht beeinflussen:
Grammatik-Mutation wirkt ab der **nächsten** Unit (parse-then-eval pro Unit). Das ist die Mechanik der
Selbstentfaltung: Unit *i* installiert die Regel, die Unit *i+1* braucht.

### 1.3 Token-Klassifikation — vier Schichten, alle mit Default

Whitespace trennt, solange keine Regel ihn ausdrücklich überquert; `42` wird automatisch `value`, jedes
andere Literal (`3.14`, `0xFF`) ist Grammatik (§3.4d), Vorzeichen kommen über eine NEG-Regel. Die
lexikalische Schicht fasst vier trennbare Ebenen zusammen, jede mit einem Default, den ein Programm
überschreiben kann:

| Schicht | Was sie tut | Vorbelegtes Zeichen | Hart? |
| --- | --- | --- | --- |
| 0 · Chunking | Quelle in Chunks schneiden | Whitespace, als Default; alles Weitere sind lexikalische Regeln | nein |
| 1 · Klassifikation | Chunk → Zahl oder Wort | keins (`digit+` entscheidet) | nein |
| 2 · Segmentierung | Chunks → Units | `
`, als Default | nein |
| 3 · Parse | Units → Knoten | keins | — |

Ohne jede Regel schneidet das Chunking an Whitespace: jeder Lauf aus Nicht-Whitespace ist ein Chunk. Alles
Weitere — wo ein Token endet und woraus es besteht — ist **Grammatik**, eine reguläre Grammatik über Zeichen
(ADR 0129). Insbesondere ist **Literalsyntax eine Grammatikfrage**: `"…"` ist eine lexikalische Regel
(§3.4a), kein Fall des Tokenizers — `"` steht in keiner Zeile des Tokenizers. Dasselbe gilt für den
**Kommentar**: ein Zeilenkommentar ist die Trivia-Regel `_lexskip _pattern _word // _till EOL _end`
(ProScript, §9), deren Match der Lexer verwirft wie Whitespace (§3.4d).

**Lexikalische Regeln** (ADR 0129, 0132). Ein Programm baut sie mit `_lexrule`, `_lexsplit` oder
`_lexskip` (§3.4d) und installiert sie mit `_activate` (§3.1); ihr Pattern ist ein reguläres über Zeichen.
An jeder Token-Start-Position werden zuerst die **Trivia-Regeln** (`_lexskip`) versucht: matcht eine, wird
ihr Text verworfen und die Suche beginnt dahinter neu (ADR 0149). Danach konkurrieren:

- der **Default-Chunk** — der Lauf aus Nicht-Whitespace bis zur ersten *beanspruchten* Position oder zum
  ersten Start eines Trivia-Matches;
- jede `_lexrule` und jede `_lexsplit`, deren Pattern hier matcht.

Der **längste Match gewinnt**, bei Gleichstand die jüngste Regel; der Default-Chunk zählt als ältester
Kandidat. Eine `_lexsplit` **beansprucht** zusätzlich jede Position, an der sie matcht: dort endet der
Default-Lauf, und keine ältere Regel darf diese Position überdecken. Eine `_lexrule` konkurriert nur am
Token-Start. Darum spaltet ProScripts Operator-Lauf (`_lexsplit`) `abc+d` in drei Tokens, während die
Zahlenregel (`_lexrule`) `x3`, `2nd` und `3abc` nicht anrührt — der Default-Lauf ist dort länger als ihr
Match. Und unter brainfcks jüngerem Einzelzeichen-Split bleibt `++` zwei Tokens `+` `+`: die jüngere
Beanspruchung gewinnt gegen den älteren Lauf. Eine lexikalische Regel ist eine Grammatik-Regel (§3.1): ihr
Konstruktor liefert den Regelwert, `_activate` installiert ihn, `_deactivate` nimmt ihn zurück. Mit ProScripts Regeln (§9) liest sich
`f(x)`, `ARR[CUR] = 1` oder `3.14` ohne Leerzeichen.

**Whitespace nur explizit** (ADR 0130). `_notchars` matcht nie Whitespace; ein Pattern überquert ihn nur
über ein `_chars`, das ein Whitespace-Zeichen ausdrücklich nennt. Der `raw` eines Tokens darf dann
Whitespace enthalten, ein Zeilenumbruch darin zählt die Zeilen der folgenden Tokens weiter, und nur ein
Umbruch *zwischen* Tokens ist ein `TNL`. Der `sep` eines Tokens hält den Whitespace und den Text der
verworfenen Trivia-Matches davor (§3.4d).

**Die Klassifikation** ist danach eine Zeile: ein Chunk ist genau dann eine Zahl, wenn er `digit+` ist und in
einen int passt, sonst ein **Wort** — nie ein Fehler. Der Bootstrap braucht ganze Zahlen, bevor irgendeine
Regel existiert. Jede weitere Zahlenform liest die Aktion einer lexikalischen Regel beim Parsen (§3.4d);
ProScript bringt sie in `numbers.prs` mit (§9). Bewusst *keine* Rückfall-per-Exception
(„`int_of_string` versuchen, `Failure` fangen") — das definierte die Grenze zwischen Zahl und Wort als das,
was die OCaml-Laufzeit gerade akzeptiert, und das ist weder unsere noch überhaupt aufschreibbar.

Damit **kann der Tokenizer nicht fehlschlagen**. Das ist keine Nebenwirkung, sondern die Aussage dieses
Abschnitts, im Code eingelöst: wo keine Regel matcht, bleibt der Default-Chunk, und Chunking hat keinen
Fehlerfall.
`LexError` bleibt in der Taxonomie (§10) stehen, ohne dass etwas es wirft.

**Jedes Token trägt seinen Quelltext**: seinen exakten Rohtext, den Separator unmittelbar davor, seine
Zeile und eine Quellenbezeichnung. Ohne ihn wären `_cap` (§3.4) und das Neu-Chunken eines `_bindin`-Slots
(§3.4e) unmöglich — der Tokenizer vernichtet Whitespace, bevor irgendeine Grammatik existiert, `a  b` und
`a b` wären für immer ununterscheidbar.
Bewusst am Token statt als Offset in eine Quellentabelle: der REPL tokenisiert pro Eingabe und Makro-Rümpfe
werden erst beim Laufen geparst (§5.2) — ein Offset zeigte dann in einen weggeworfenen String. Am
Token übersteht die Information jedes Herausschneiden eines Rumpfs; Fehlerpositionen überleben die
Tokenisierung.

Die **gesamte** Quelle wird vorab tokenisiert, unter den lexikalischen Regeln, die beim Lesen gelten. Ändert
eine Unit sie, wird der **ungelesene Rest** jedes getriebenen Quelltexts auf dem Stack neu gechunkt (ADR
0118); was schon gelesen ist, auch ein erfasster Makro-Rumpf, behält sein Chunking. Ein per `_eval` getriebener
String und jede REPL-Eingabe werden unter den Regeln tokenisiert, die gelten, wenn sie gelesen werden, ein
`_bindin`-Slot unter denen seiner Grammatik (§3.4e). Die
Unit-Grenzen bestimmt danach kein Pre-Scan, sondern der Parser selbst — siehe §1.3a.

### 1.3a Die Unit-Grenze — ein Default, kein Gesetz (ADR 0079)

Eine **Unit ist ein maximaler Pratt-Parse**, nicht eine Zeile. Der Parser hat die Grenze immer schon
gefunden: ein Parse endet, wo nichts mehr zu falten ist. Was ihm vorher zuvorkam, war ein rein lexikalischer
Schnitt am Zeilenende — die letzte grammatikblinde Grenze im System, und die einzige Regel, die eine
selbst-erweiternde Sprache ihrem Nutzer nicht vorschreiben sollte. Sie ist weg; der Newline ist ein Token
wie jedes andere, auf das der Parser dispatcht.

Der **Default** ist Pythons implizite Zeilenfortsetzung, in zwei Hälften:

- **Offen ⇒ übersprungen.** Fehlt noch ein Operand, oder wartet ein Pattern noch auf sein nächstes
  Terminal, läuft die Unit über die Zeile weiter. `( 1` / Zeilenumbruch / `+ 2 )` ist ein Ausdruck.
- **Nichts offen ⇒ Schluss.** Ein vollständiger Parse endet am Zeilenende. `foo` und `- 1` auf zwei Zeilen
  bleiben zwei Units, obwohl `-` auch infix gelesen werden könnte.

Ein **Gate, das ablehnen darf** — ein slot-geführtes `_opt`, eine adjazente `_rep`-Iteration — schaut
grundsätzlich *nicht* über den Umbruch: die FIRST-Menge eines Werts ist praktisch jedes Token, eine
optionale Fortsetzung wäre also von der nächsten Unit nicht zu unterscheiden. Ein terminal-geführtes Gate
darf es, weil sein FIRST genau ein Wort ist. Eine adjazente `_rep`, hinter der ein Terminal folgen *muss*
(`( _rep _collect _bind X _end )`), darf es auch (ADR 0147): die Unit kann vor dem Terminal nicht enden, also
steht auf der nächsten Zeile entweder es oder ein weiteres Element.

Das **Newline-Terminal** ist das Zeichen selbst, geschrieben als der Dict-Default `EOL` (ADR 0081, §2).
Ein Pattern schreibt es bar: `_pattern _bind STMT EOL _end`. Es braucht dafür keinen eigenen Kern-Nud —
ein Pattern-Element ist eine Wertposition, ein barer Schlüssel derefiert also, und ein String-Element war
immer schon ein Terminal. Und es ist **konstruktiv** kollisionsfrei statt per Konvention: der Default-Chunk
trennt an Whitespace, also enthält er nie einen Newline. Das **Eingabeende** zählt als Zeilenende:
ein Pattern-Terminal `EOL` passt auch dort, ohne etwas zu konsumieren, und der lexikalische `EOL`-Anker
(§3.4d) hält am Textende — ein Zeilenkommentar in der letzten Zeile (und jede REPL-Eingabe) braucht keinen
Umbruch dahinter.

Diese Anwärter-Ordnung greift **nur, wenn über der Unit etwas offen ist**. Ist nichts offen, endet die
Unit am Umbruch, ohne dass irgendeine Regel gefragt wird — `led_loop` steigt davor aus. Das ist der
Normalfall auf Top-Level und, seit `_bindbody`, auch in jedem Rumpf. Treffen *innerhalb eines offenen
Konstrukts* mehrere Anwärter zusammen, entscheidet diese Reihenfolge (ADR 0083):

1. **Fortsetzung** — beginnt die nächste Zeile mit einem Operator, der hier bindet, war der Ausdruck nie
   fertig.
2. **Das erwartete Terminal** — steht dort das Terminal, auf das ein umschliessendes Pattern wartet, ist
   der Umbruch blosses Layout zwischen beiden.
3. **Eine EOL-Regel** — erst dann darf eine installierte Led-Regel auf dem Newline-Head greifen. ProScript
   nutzte das in P2 für den zeilenweisen Block und braucht es seit `_bindbody` (§3.4c) nicht mehr: die
   Prelude installiert heute keine. Schreibbar bleibt sie, sie ist nur nirgends nötig.

**Keine Menge von Trenn-Token.** Die Grenze ist der Punkt, an dem der Parse nicht weiterfalten kann — die
Grammatik bestimmt sie über Präzedenz und über das, was jede Regel noch braucht, nicht über eine Liste
von Delimitern. Die alte Liste fiel mit ADR 0079 aus `Lex`, und auf Grammatik-Ebene entstand keine neue.
`;` etwa ist eine Led-Regel: sie *verbindet* zwei Ausdrücke zu einer Unit, `( 1 ; 2 )` ist ein Ausdruck in
einem Wert-Slot. Ein `}` ist ein Terminal im Pattern der Blockregel und beendet den Slot, nicht die Unit.
Und ein Kommentar berührt die Unit-Grenze nicht: er ist Trivia (§3.4d) und erreicht den Parser gar nicht.
Ein Umbruch *in* einem Blockkommentar ist kein `TNL`, `x = 1 /* … */ + 2` über zwei Zeilen bleibt eine Unit.

Und was keiner davon brauchen kann, bleibt **liegen**: ein konsumierter Umbruch nähme die Grenze demjenigen
weg, dem sie gehört.

**Eine Unit hält einen Ausdruck** (ADR 0151). Bleibt hinter einem fertigen Parse in derselben Zeile ein
Token übrig, ist das ein Trailing-Token-ParseError — ausser es ist das Stop-Terminal des Rumpfs, in dem die
Unit steht. `print X Y` zerfällt also nicht still in zwei Units. Eine dichte Folge von Ausdrücken ohne
Trenner, etwa ein Abschnitt in einer anderen Sprache, ist ein `_collect _bindin`-Slot (§3.4e, ADR 0150).

**Body-Ebene ist strukturell** (ADR 0085). „Über dieser Unit ist nichts offen" ist keine Näherung mehr:
ein Rumpf parst Unit für Unit mit `Parse.parse_unit`, demselben Leser wie Frame 0 (§5.2), und in einer
solchen Unit hat der Umbruch nichts über sich — er schliesst also, genau wie auf Top-Level. Die Frage
„welches Terminal erwartet eine umschliessende Regel" (das `_opt`-Gate) und die Frage „ist etwas offen"
(der EOL-Default) laufen dafür über zwei getrennte Grössen. Frame 0 und ein Blockrumpf segmentieren also
buchstäblich nach einer Regel; wo der Block *endet*, entscheidet dagegen keine Unit, sondern die
Token-Bilanz seines Slots (§3.4c).

### 1.4 Kern-Instruktionen

Der Kern hat zwei Schichten (ADR 0161, 0173). Der **Interpreter** kennt genau ein Wort und belegt das Dict
mit `__`-Namen vor. **`kernel/prelude.prs`**, die das Binary vor jedem Programm treibt, installiert daraus
erst die Leseformen und bindet dann jeden Op `_name` als Regel über sein Native. Ein Programm schreibt
`_macro`, `_store`, `_add`, … und sieht keinen Unterschied zu einem eingebauten Wort; es kann jede
Prelude-Regel, eine Leseform eingeschlossen, wie jede andere überschreiben oder `_deactivate`n.

**Syntax des Interpreters — vollständig:**

```
__bootstrap__ <wort> <native>      Nud-Regel <wort> + Pattern des Natives, engste Präzedenz, Native als Rumpf
```

`<wort>` ist ein roh genommenes Token, `<native>` ein Atom, das ein Native liefert (auch ein `_fix`-Ausdruck);
die Zeile aktiviert die Regel und liefert sie. Ein Nicht-Native ist ein RunError.

**Natives und ihre Patterns** (ADR 0175, 0177). Ein Native ist ein Wert, der nur als Regelrumpf läuft (§5.3).
Jedes trägt ein **Pattern**, einen Slot je Operand, im Normalfall je ein `_bindraw`-Atom; die Leseformen tragen
eigene (ein Rumpf bis `_end`, ein roher Token, eine Element-Folge). **`_fix N I V`** leitet aus N ein Native
ab, dessen Operand I auf V festgelegt ist: V läuft an der Koerzierung vorbei, Slot und Operand I fallen weg,
geschachtelte `_fix` stapeln sich. So bedient **ein Native je Familie** mehrere Wörter; der Modus ist ein int
hinter einem `_`-Key, den die Prelude anlegt (`_ASSOC_RIGHT`, `_LEX_SKIP`, `_ARITH_ADD`, …). Ein Fehler nennt
das Oberflächenwort, für das der Modus steht (`_catching: …`, `_add: int and list`). Die `__NAME__`-Werte
verlassen die Prelude nicht: jede Regelzeile setzt ihr abgeleitetes Native inline ein.

**Die Leseformen — `__bootstrap__`-Zeilen der Prelude, vollständig:**

```
_macro … _end                      Makro-Literal, roh gefangen bis zum balancierenden _end (§5.1)    __MACRO__
_pattern … _end  _opt … _end       Pattern-Blöcke, Elemente als Nud-Atome (§3.4)                     __PATTERN__ KIND
_rep … _end      _alt … _end
_word <token>                      String-Literal aus genau einem Token                              __WORD__
_bind <name>  _bindraw  _binddefer  _bindbody
                                   Slot-Literal; der Name ist das nächste Token, roh, oder `_get X` (§3.3)
_bindtype <id> <name>              Slot, getypt durch die `_typeof`-Id (§3.3, ADR 0176)
_bindin <grammatik> <name>         Slot unter einer anderen Grammatik (§3.4e)                        alle __SLOT__ MODE
_collect <slot>                    Sammel-Slot (§3.4)                                                 __COLLECT__
_rule <prec> <pattern> <rumpf>     inaktiver Regelwert, links- bzw. rechtsassoziativ                 __RULE__ ASSOC
_ruleright <prec> <pattern> <rumpf>
_activate <regel|liste>            installieren                                                       __ACTIVATE__
_fix <native> <i> <wert>           Native mit festgelegtem Operand i                                  __FIX__
```

Weil die Leseformen Regeln sind, sieht ein unter `_bindin G`/`_parse G` gelesener Rumpf `_macro`, `_bind`, …
nur, wenn G sie enthält. Ein ParseError beim Lesen einer Regel mit Native-Rumpf nennt deren Kopf (`_macro:
expected terminal "_end"`); ein verirrtes `_end` in Operandenposition bleibt ein eigener Fehler.

**Vorbelegte Werte** (`__NAME__`): die Konstanten `__NIL__`, `__EOL__`, `__BOL__`, `__EMPTY_STRING__`,
`__EMPTY_LIST__`, `__ERROR__`, die die Prelude als `NIL`, `EOL`, … ablegt, und die Natives. Der Dict-Dump blendet
alle vorbelegten Werte aus; die Modus- und Typ-Keys der Prelude (`_ASSOC_*`, `_LEX_*`, `_PARSE_*`, `_PAT_*`,
`_SLOT_*`, `_ARITH_*`, `_ELEM_*`, `_T_*`) zeigt er.

**Die Ops — Prelude-Regel `_name` über ihr Native, vollständig.** `<place>` wird ausgewertet und ungelesen
genommen, jeder andere Operand einmal durchgelesen. Alle Regeln stehen auf `_OP_PREC`, der engsten
Präzedenz, damit ein Operand genau ein Atom bleibt (`_add a b * c` nimmt nur `b`).

```
Dict und Namensraum (§5.4)
_store  <place> <any>               place = wert; ein Pfad schreibt durch bis zum Key zurück
_del    <place>                     löscht den Key, liefert den alten Wert
_local  <place> <any>               Key im innersten Scope deklarieren, mit Wert
_get    <any>                       ein Deref: der Place, den der Wert nennt
_scope  <makro>                     Kopie des Makros, die pro Lauf einen frischen Scope öffnet      __SCOPE__ (K fix nil)
_catching <key> <makro>             Kopie, die pro Lauf key auf einen frischen Tag setzt und ihn fängt (§6.3)   __SCOPE__

Arithmetik (reduzierend, ergeben <value>)
_add _sub _mul _div _mod _and _or _xor _lshift _rshift   __ARITH__ OP (_rshift arithmetisch; Shift-Weite 0..62, sonst RunError)
_int <zahl>   _char <zahl|string>   _float <zahl> <exponent>

Sequenz (§2)
_len    <seq>                       Länge; ein Nicht-Sequenz-Wert ist ein RunError
_nth    <seq> <i>                   Element i; auf einem Key oder Place: dessen Place, `_store _nth X I V` schreibt es
_append <seq> <any>                 neue Sequenz, ein Element länger
_typeof <any>                       Typ-Id

Kontrollfluss (§6)
_while <place> <makro>              wiederhole Makro solange der Key != 0
_if    <wert> <makro> <makro|NIL>   aktiviere das erste Makro bei wert != 0, sonst das zweite
_sign  <zahl>                       -1, 0 oder 1
_catch <tag> <makro>                Makro aktivieren, ein _throw an tag endet hier (§6.3)
_throw <tag> <any>                  nicht-lokaler Ausstieg zum innersten passenden _catch

Aktivierung und Text (§6.5)
_exec  <makro>                      Makro aktivieren (§5.3)
_eval  <string> <pfad>              String als Quelltext treiben, Pfad als Name und Verzeichnis

Grammatik (§3.1, §3.4d, §3.4e)
_deactivate <regel|liste>           Regel(n) zurücknehmen, liefert den Operanden
_chars _notchars <string>   _notword <wort>   _till <pattern>      __ELEM__ KIND
_cap <place> <pattern>
_lexrule  <pattern> <makro|NIL>   _lexsplit <pattern> <makro|NIL>   _lexskip <pattern>   __LEXRULE__ KIND
_match  <lexregel> <string>         String unter einer lexikalischen Regel lesen              __PARSE__ MODE
_parse  <regel|liste> <string>      String unter einer Regel oder Grammatik lesen

IO
_print <any>
_input                              eine Zeile stdin, als String
_read  <pfad>                       ganze Datei unter <pfad>, als String
_write <any> <pfad>                 String in die Datei unter <pfad>
```

**37 Natives** — 8 für die Leseformen (`__MACRO__`, `__PATTERN__`, `__WORD__`, `__SLOT__`, `__COLLECT__`,
`__RULE__`, `__ACTIVATE__`, `__FIX__`), 29 für die Ops oben. `_store` wird als zweite Zeile gebootstrappt, damit
die Prelude die Modus-Keys ablegen kann, bevor eine Leseform sie braucht. `_OP_PREC` ist `max_int`, so dass keine Programmregel enger bindet. Jeder Key-Zugriff —
Lesen, `_store`, `_del` und jeder Op mit Zielkey — löst über die
Namensräume des laufenden Frames auf, bevor er das Dict erreicht (§5.4). Datei-I/O sind zwei Ops auf *ganzen* Dateien, keine Handles und keine Streams: ein Handle
wäre ein neuer Werttyp (oder eine versteckte Tabelle neben Dict und Grammatik) plus vier Ops statt zwei, und
eine Datei *ist* ein String, seit die Sequenz der Aggregattyp ist. Der Preis — keine großen Dateien, kein
zeilenweises Streamen — ist für einen Interpreter, dessen Dict eine Hashtable im Prozess ist, keiner.

`<pfad>` ist ein **Key, der einen String hält**, oder die Operandenform `_word <token>` — nie ein
`"…"`-Literal: `"…"` ist eine Grammatikregel (§3.4a), der Kern weiß nicht, was ein Anführungszeichen ist. Ein
relativer Pfad löst gegen das Verzeichnis der **Datei auf, deren Strom gerade getrieben wird** (ADR 0099):
die laufende Quelldatei, ein per `_eval` getriebener Text das Verzeichnis seines Pfads. Eine Bibliothek lädt
ihre Nachbarn damit unabhängig davon, von wo sie gestartet wird. Ohne Datei hinter dem Strom (REPL) gilt das
Arbeitsverzeichnis. Maßgeblich ist der getriebene *Strom*, nicht der Ort eines Makros.

Genau dafür gibt es `_word`: ein Programm, das seine eigene Sprache lädt, läuft **bevor** irgendeine
Grammatik über der Prelude existiert — es kann also keine Regel benutzen, um einen Pfad zu schreiben. Der
Bootstrap ist damit eine Zeile, die nichts außer der Prelude braucht:

```
_eval _read _word proscript.prs _word proscript.prs
```

**Kernbefehle schachteln** (ADR 0071, ersetzt das frühere Verbot). Ein Kern-Op ist eine **Nud-Regel**
der Prelude, und ein Nud wird unabhängig von `min_prec` betreten — `_eval _read P P` ist damit eine gültige
Zeile. Das alte Verbot ruhte darauf, dass die *Segmentierung* Aritäten zählte und
Schachtelung sie rekursiv gemacht hätte; diese Buchhaltung gibt es nicht mehr, also fällt auch ihr Preis
weg. `_get`, `_int`, `_float` sind keine „Operandenschlüsselwörter" mehr, sondern gewöhnliche Ops.

Was bleibt, ist die **Weite** eines einzelnen Operanden: auf `_OP_PREC` parst er als genau ein Nud-Atom (§3,
„Juxtaposition ⇒ Atom", ADR 0075). Kern-Code komponiert deshalb klammerfrei, ein Oberflächen-Operator in
Operandenposition braucht `( )`.

`_input` liefert einen String, keine Zahl; String→Zahl ist Protos-Code (ProScripts `toint`/`tofloat` aus
`numbers.prs`, §9), kein Kern-Op. Damit kann `_input` nicht an „keine Zahl" scheitern — der Fehler steht dort,
wo der Nutzer die Konversion hinschreibt, und ist optional statt unausweichlich.

Der `<makro>`-Operand ist ein Key **oder** ein inline `_macro … _end` — der Rumpf wird also normalerweise
direkt hingeschrieben. Er wird einmal gebaut und behält seine Identität über alle Iterationen.

**Feste Arität** sagt, wie viele Operanden der Nud liest — seit ADR 0071 nur noch das. Die Unit-Grenze
weiß nichts mehr davon: sie ist der Parse selbst (§1.3a). Meta-Instruktionen variabler Länge
(`_pattern`, `_macro`, …) terminieren mit `_end`; die Schachtelung trägt der Reader-Callstack.
Folge für die Schreibweise: **eine Unit pro Zeile**, solange nichts offen ist — was hinter einem
*vollständigen* Ausdruck in derselben Zeile steht, ist ein Trailing-Token (§1.3a). Ein nachgestelltes
`/* … */` ist erlaubt, weil ein Kommentar Trivia ist, ein zweiter Op nicht.

**Arithmetik hat keine Typdimension** (ADR 0091). Alle acht Ops nehmen jede skalare Form; die Ergebnisform
regelt eine Zeile: **float ist ansteckend, sonst entscheidet der linke Operand.**

| links \ rechts | char | int | float |
| --- | --- | --- | --- |
| char | char | char | float |
| int | int | int | float |
| float | float | float | float |

Ein char-Ergebnis ausserhalb des Unicode-Skalarbereichs ist ein RunError, Bit-Ops auf einem float ebenso.
Arithmetik auf einem Nicht-Skalar nennt beide Sorten (`_add: string and int`).

Eine Form erzwingt der **Operand**: `_int` / `_char` / `_float` sind **Typ-Builder** wie `_get`, die einen
Wert bauen statt eine Zelle zu schreiben, und lesen keinen Text (ADR 0125). `_div _float a 0 b` zwingt die
Division ins Float; der Builder ist rein — ob und wohin das Gesamtergebnis geschrieben wird, entscheidet allein
die umgebende Operation: ein Rechner (siehe unten) gar nicht, ein Effekt-Op in sein eigenes Ziel.

- `_int X` trunkiert Richtung Null und macht aus einem char seinen Codepoint.
- `_char X` nimmt einen int oder (trunkierten) float im Skalarbereich, einen char oder einen einelementigen
  String.
- `_float M E` liefert das Float, das M·10^E am nächsten liegt, für eine Zahl M und einen int E; ein
  einfacher Cast ist `_float X 0`. Ein Nicht-int als E ist ein RunError. Es ist der eine Float-Helfer, der
  den Kern braucht: korrekte Rundung jenseits des 10^±22-Schnellpfads verlangt Big-Int-Arithmetik, und ein
  63-Bit-int fasst kein Double-Bitmuster.

Ein String- oder Sequenz-Operand ist für `_int`/`_float` ein RunError, für `_char` jede Sequenz ausser dem
einelementigen String.

**Zwei Op-Klassen, seit ADR 0072/0078.** *Rechner* — `_add` `_sub` `_mul` `_div` `_mod` `_and` `_or` `_xor` `_lshift` `_rshift`
`_len` `_nth` `_typeof` `_input` `_append` `_scope` — schreiben nirgendwo zurück: sie berechnen und liefern, jeder
Operand bleibt unangetastet (`_len s` lässt `s` eine Sequenz, zweimal `_len s` liefert zweimal dieselbe Zahl).
*Effekt-Ops* — `_store` `_local` `_del` `_write` `_print` `_read` — wirken nach außen und
liefern zusätzlich einen Wert: `_store`/`_local` den gespeicherten Wert, `_del` den verdrängten **alten** Wert,
`_read`/`_input` den gelesenen Text, `_write` den geschriebenen Inhalt, `_print` den gedruckten Wert. Kein
Effekt-Op liefert mehr `nil`.

`_append` konstruiert eine neue, längere Sequenz (Structure Sharing, §2, ADR 0037) und schreibt sie nirgendwo
hin; wer das Ergebnis behalten will, weist es explizit zu (`s = _append s v`).

Weil ein Rechner keinen Zielort mehr kennt, komponieren seine Operanden restlos frei (ADR 0071) — die Grenze,
die den Write-Back einst vor einem geschachtelten Op in der ersten, Target-Position schützte, ist für Rechner
mit ihm gefallen. Sie überlebt an genau einer Stelle: der Zielort eines Effekt-Ops muss ein **Place** sein
(ein Key plus Index-Pfad, §2). Der Ziel-Operand wird ausgewertet und ungelesen genommen, wie ein
`_bindtype _T_PLACE`-Slot ihn bindet (§4.4, ADR 0157): ein nackter Key, `_get X`, ein Regel-Ausdruck oder ein `_exec`,
das einen Place liefert, sind Ziele; `_store _add 1 2 v` und `_store _float a 0 v` sind RunErrors
(`expected a place, got a int`), weil ein Ergebnis keine Zelle benennt. Die Operanden werden von links
nach rechts ausgewertet, das Ziel also vor dem Wert (ADR 0169). Ein nicht-leerer Pfad schreibt durch jede Ebene und zurück in den Key (der
Write-Back von ADR 0078, den Pfad hinab); jede Ebene prüft Bereich und Element-Sort. `_del`, `_local`, ein
`_bind* _get`-Slotname, der Key einer Schleifenbedingung und `_exec _get` brauchen einen leeren Pfad, sonst
RunError `expected a bare key`.

**`_get <key>`** — unärer Op, in jeder Operandenposition verwendbar. Er liefert **einen** Deref: den Key
`mem[X]`; auf einem String liefert er den Key dieses Namens (ADR 0113), so dass sich ein Key ohne
Quelltext bauen lässt. Der zweite Deref in Wertposition ist keine Eigenschaft von `_get`, sondern die der Bind-Koerzierung
(§6.2): `nil` liest einen Place einmal durch, `place` nimmt ihn wie er ist. Damit fallen Wert- und
Targetposition aus derselben Regel, die auch jeden Slot bindet — der Grund, warum es keine zweite
Operanden-Auflösung gibt (ADR 0071). Realisiert den `place`-Typ (§2).

### 1.5 Turing-Vollständigkeit

Über eine 2-Counter-Minsky-Maschine: zwei Dict-Keys, `_add`/`_sub`, `_while`. Eine Zähler-Schleife ist
genau das, was die Konstruktion braucht.

---

## 2. Typsystem

**Jeder Typ ist ein gewöhnlicher Dict-Wert** — speicherbar, zuweisbar, löschbar. `MyMacro = _macro … _end`
ist eine normale Zuweisung; das Makro ist danach über `MyMacro` (oder jeden Key, der es hält) aktivierbar.

**Vorbelegte Schlüssel.** Die Prelude legt genau sechs an (Aliase der `__NAME__`-Werte, §1.4), alle überschreibbar wie jeder andere Wert:
`NIL` (nil), `ERROR` — der String `"ERROR"`, der Tag, an den der Kern seine Fehler wirft (§6.3) —, `EOL` — der String
mit dem Zeilenumbruch, mit dem ein Pattern das Newline-Terminal schreibt (§1.3a, ADR 0081) und ein
lexikalisches Pattern den Zeilenende-Anker —, `BOL` — ein einzeichiger String aus einem reservierten
Codepoint, den kein Quelltext enthält, der Zeilenanfang-Anker lexikalischer Patterns (§3.4d, ADR 0148) —
sowie `EMPTY_STRING` und `EMPTY_LIST`, die leere `listof char` und die leere `listof nil`, die der Kern sonst
nicht buchstabieren kann (ADR 0092). Alle sechs sind gewöhnliche Werte an gewöhnlichen Namen, keine
Schlüsselwörter: `_print EOL` druckt einen Umbruch. Eine Regel hält ihr Terminal ab ihrem Bau eingefroren,
ein späteres `EOL = …` ändert also nur danach geschriebene Patterns.

| Typ | Bemerkung |
|---|---|
| `nil` | Default; steht bei `_bind` für „beliebig" — umfasst auch int/float (kein eigener `value`-Typ, ADR 0065) |
| `place` | ein Key plus Index-Pfad; nackte Identifier parsen als Place mit leerem Pfad (§4.4), `_nth` auf einem Place verlängert den Pfad, ohne zu lesen. In Wertposition liest er durch: Deref des Keys, dann Index entlang des Pfads |
| `char` | eigene skalare Wertform neben int und float (ADR 0091): ein Unicode-Skalarwert. Ein `char`-Slot nimmt einen char oder einen int im Skalarbereich, den er zum char macht; als Sequenz-Index zählt sein Codepoint |
| `listof <typ>` | element-typisierte Sequenz, parametrisch und rekursiv: `listof listof nil` ist schreibbar. Bau via `_rep`/`_collect` (§3.4), Konsum via `_len`/`_nth`/`_append` (§1.4) |
| `string` | kein eigener Typ, sondern **`listof char`**. Dieselben vier Ops; `_nth` liefert einen char, den `_print` als Text ausgibt |
| `macro` | Tokenliste + **Grammatik-Version** (Capture, §5.1) |
| `pattern` | first-class |
| `terminal` / `nonterminal` | first-class |
| `rule` | eine Regel, wie `_rule` oder `_lexrule` sie liefert, aktiv oder nicht (§3.1); kein Bind-Schlüsselwort, sie bindet über `_bind`. Eine Liste von Regeln ist ein Grammatik-Wert |

`struct` ist **kein** Werttyp: ein Feld ist eine Grammatik-Regel Name → Index über einer Sequenz (§9), kein
Wertkonstruktor.

**Der Element-Typ sitzt am Wert, nicht am Slot.** Eine Angabe, die nur am `_store` hängt, überlebt weder das
Ergebnis-Register noch einen Slot-Bind (§4.2). Konkret gebraucht wird sie bei `_print`, das sonst `[72 105]`
nicht von `"Hi"` unterscheiden könnte, und bei der leeren Sequenz, die sonst typlos wäre.

**Wertsemantik:** `_append` liefert eine **neue** Sequenz, die Eingabe bleibt unverändert. `a = b`
teilt keinen mutierbaren Zustand; eine Referenz ist ein `place`, kein Sequenz-Verhalten. Die Repräsentation ist
eine persistente Map über `0 … len-1` — Structure-Sharing macht das billig und liegt vollständig hinter den
vier Ops. Damit bleiben §1.1 („Programmzustand lebt im Dict") und §4.2 („Ergebnisse fließen als Werte")
wörtlich wahr: eine geteilte, mutierbare Sequenz wäre ein Dict-Key, der einen `place` hält — kein Kern-Support
nötig.

**Ein Place überlebt den Namensraum seines Keys nicht.** Schliesst ein Scope oder eine Regel-Aktivierung und
ist ihr Ergebnis ein Place mit nicht-leerem Pfad auf einen Key dieses Namensraums, wird er vorher
durchgelesen: `{ local T = [1, 2]; T[1] }` liefert `2`. Ein Dict-Eintrag hält nie einen Place mit Pfad, weil
`_store` seinen Wert in Wertposition nimmt.

Der Sort eines Slots wird **im Pattern gespellt**, über die Bind-Keyword (§3.3) — es gibt keine globale
Deklaration mehr (ADR 0065, ersetzt das frühere `_type <key> <typ>`). Zur Laufzeit ist der Sort über
`_typeof <any>` abfragbar: eine kleine int-Id pro Wertform, 0–8 für `Nil`/`Place`/`Macro`/`Pat`/`NT`/int/float/
char/rule, `16 + <element-id>` rekursiv für Sequenzen (`string` = 23, `listof nil` = 16) — ADR 0067.

---

## 3. Parsing-Schicht

Reifizierte `_word`/`_bind` (kein Shadowing, kein Quoting-Sonderfall), Pattern-Konstruktoren mit `_end`,
`_rule`/`_ruleright` mit Integer-Präzedenz, nud/led emergent aus `pattern[0]`, flache Grammatik mit Typ als
Bind-Guard, Slot-Präzedenz emergent aus der Position.

**Slot-Präzedenz:** folgt einem Slot direkt ein Terminal, parst er beim **`loosest` floor** (−1), nicht bei 0.
Regel-Präzedenzen sind nicht-negativ: `_rule`/`_ruleright` lehnen eine negative Präzedenz als RunError ab,
weil eine solche Led-Regel nie falten könnte. Ein `0`-Boden schlösse willkürlich die losesten Operatoren aus
jedem terminal-gefolgten Slot aus.

**Anker-Terminals** (ADR 0126). Ein Slot endet vor dem nächsten Token, wenn es eines seiner Anker-Terminals
ist — auch wenn dieses Token eine led-Regel hat. So ist `"local" _bindtype _T_PLACE VAR "=" _bind VAL` eine Regel,
obwohl `=` auch Zuweisung ist. Die Anker eines Slots sind:

- das Terminal direkt hinter ihm;
- hinter ihm ein terminal-geführtes `_opt`: dessen Lead-Terminal plus die Anker dessen, was dem `_opt` folgt;
- hinter ihm ein `_alt`: die Leads aller Zweige, mit leerem Zweig plus die Anker hinter dem `_alt`;
- hinter einem `_rep`: was dem `_rep` folgt (transparent wie beim FOLLOW, §3.4);
- am Pattern-Ende: das FOLLOW des umschliessenden `_opt`/`_rep`; auf Top-Level keines;
- für einen Slot, den eine Regelgruppe teilt und deren Schwänze direkt dahinter auseinandergehen (kein Schwanz
  slot-geführt): die Vereinigung über die Zweige.

Folgt einem Slot ein Slot oder ein slot-geführtes `_opt`, hat er keine eigenen. **Nur die Menge des innersten
offenen Slots** stoppt einen Fold. Ein verschachtelter Slot ohne eigene Menge erbt sie, die Stopp-Wirkung reicht
also in den abschliessenden Slot einer geschachtelten Regel — dieselbe Vererbung, die das Slot-Gate des `_opt`
schon nutzt. Ein Slot mit eigener Menge (der Inhalt einer Klammer bis `)`) überschattet die äussere, so dass
`( a = b )` im Slot weiter zuweist. Eine Unit auf Rumpf-Ebene (§3.4c) sieht keine umschliessende Menge. Nur ein
**zwingender** Anker (ein einfaches Terminal oder das FOLLOW eines umschliessenden `_opt`/`_rep`) hält die
Unit über einen Zeilenumbruch offen. Ein optionaler (ein terminal-geführtes `_opt`, die Divergenz einer Gruppe,
ein `_alt` mit leerem Zweig) stoppt Folds, lässt den Umbruch aber Unit-Grenze: `if c then M` und ein `++ k` auf
der Folgezeile bleiben zwei Units. Folgt keines seiner Terminals, wird ein Slot mit optionalem Anker (terminal-geführtes
`_opt`, Divergenz mit endendem Zweig) neu mit der Präzedenz seiner Regel geparst (ADR 0187): `run K = 7` weist neben
`run A mxmax B` zu, `run 1 + 2 mxmax 4` bindet weiter `1 + 2`.

**Elemente einer `_rep`-Wiederholung** bekommen ihre Präzedenz nicht von der Regel, sondern vom **Trenner**
(ADR 0069). Ist der Rumpf terminal-geführt (`_rep _word , _collect _bind L _end`), ist jede Iterationsgrenze
ein Terminal — der Fall oben, also `loosest`: das Element darf ein voller Ausdruck sein (`[ 1 + 2 , 3 ]`). Ist
der Rumpf slot-geführt (`_rep _collect _binddefer INNER _end`), steht direkt hinter einem Element das
nächste; nichts verankert einen Fold, und jeder Fold verschluckte das Geschwister-Element. Ein solches Element
parst deshalb beim **`tightest` ceiling** — genau ein nud-Atom, keine led-Regel greift. Die Regel-Präzedenz
beschreibt, wie die Regel in ihrem *Kontext* bindet, und sagt über die Weite ihres Inneren nichts aus.

**Juxtaposition ⇒ Atom** (ADR 0075). Das ist kein Sonderfall der `_rep`, sondern das allgemeine Gesetz für
jeden **nebeneinandergestellten Operanden**: trennt kein Terminal ihn von dem, was folgt, verankert nichts
einen Fold, und jeder Fold verschluckte den Nachbarn. Ein solcher Operand parst beim `tightest` ceiling. Es
gilt für das slot-geführte `_rep`-Element ebenso wie für die Operanden eines Kern-Ops (`_add A B`), die
Elemente eines `_pattern` und die Argumente eines `_rule` — **eine** Konstante für alle vier, keine
Kern-eigene Zahl aus dem Präzedenz-Band eines Programms (ADR 0058).

**Verschachtelung bleibt gratis.** Ein nud wird unabhängig von `min_prec` betreten, also ist nur die Weite
*eines einzelnen* Operanden betroffen, nie die Schachtelbarkeit: `_store K _add A B` und `_len s + 1` parsen
in jeder Variante korrekt, und reiner Kern-Code komponiert klammerfrei (`_append ARR _nth ARR CUR 0`). Was
nicht ohne Klammern geht, ist ein Oberflächen-led-Operator in Operandenposition: `_append ARR ( ARR [ CUR ] ) 0`.

**Jede Regel hat ein Kopf-Terminal** (ADR 0094). Eine nud-Regel beginnt mit einem Terminal, eine led-Regel
mit einem Slot und dann einem Terminal. Ein `_opt`/`_rep`-geführtes Pattern hat keinen Kopf und ist ein
BuildError, der sagt, wie das Konstrukt stattdessen zu schreiben ist: ein Kopf-Terminal vor einem
`_bindbody` oder `_bindin` (ADR 0151).

**Regeln mit gleichem Kopf bilden eine Gruppe** (ADR 0093). Regeln mit demselben Kopf und derselben Rolle
bestehen nebeneinander, solange ihre Patterns sich unterscheiden. Der Parser geht ihre Patterns im
Gleichschritt: was für ihn gleich ist (gleiche Terminale, Slots gleichen Modus), parst er einmal, und wo sie
auseinanderlaufen, entscheidet **ein** Token — ein Terminal vor dem Slot-geführten Rest, dieser vor dem
Pattern-Ende. Das hält die Grammatik LL(1); `if … then { … }` und `if … then { … } else { … }` sind so zwei
Überladungen eines Kopfes.

- **Gleiche Form ist Neudefinition:** die jüngere Regel überschattet die ältere. Sie überschattet ebenso
  jede ältere Regel, von der der Parser sie nicht unterscheiden kann — zwei Slot-geführte Reste, ein
  `_opt`/`_rep` an der Gabelung, ein Terminal, das zwei verschiedene Elemente beginnt, ein geteilter Slot
  mit verschiedener Slot-Präzedenz. Nimmt `_deactivate` die jüngere zurück, gelten die älteren wieder.
- **Eine led-Gruppe faltet mit ihrer höchsten Präzedenz.** Bindet die tatsächlich gewählte Regel lockerer,
  als der Kontext verlangt, ist das ein ParseError, kein stilles Umparsen.
- **Gleiche Form, andere Slot-Sorts: eine Dispatch-Gruppe** (ADR 0176). Unterscheiden sich zwei Regeln nur
  in den Sorts ihrer Slots, parst der Parser sie gemeinsam und wählt erst beim Binden, nach den Werten:
  die jüngste Kandidatin, deren Sorts alle Werte annehmen, gewinnt; keine → RunError `no rule "+" for (int,
  list): …`. Die jüngere überschattet die ältere nur, wenn sie sie Slot für Slot **deckt** (roh und `nil`
  decken einander und jeden Sort, ein Sort sich selbst, `seq` jede Sequenz) oder Präzedenz bzw.
  Assoziativität abweichen. Ein Literal, das der Sort einer Kandidatin ablehnt, streicht sie schon beim
  Parse; ein ParseError erst, wenn es alle ablehnen. So erreicht `int + int` ein Native ohne Aktivierung,
  während eine allgemeine Regel als Fallback bleibt.

### 3.1 Grammatik als persistente, versionierte Map

Die Grammatik (Rule-Index nud/led) ist eine **persistente Map** — eine unveränderliche Datenstruktur mit
Struktur-Sharing: eine Änderung erzeugt in O(log r) eine neue Version, die den unveränderten Teil mit der
alten teilt; alte Versionen bleiben gültig, ein Snapshot kostet O(1). Jedes `_activate` erzeugt
Version *v+1*, wirksam ab der nächsten Unit. Grammatik-Versionen sind die Cache-Keys von §8.

**Eine Regel ist ein Wert** (ADR 0089, 0152). Die Konstruktoren `_rule`/`_ruleright` (§3.2) und
`_lexrule`/`_lexsplit`/`_lexskip` (§3.4d) bauen eine **inaktive** Regel und liefern sie, `R = _rule …` hält
sie also fest; ein Defekt in Pattern oder Makro ist schon dort ein BuildError. Ihre Identität bekommt sie beim
Bau, aus derselben Uhr, die die Grammatik-Versionen zählt; der Dump zeigt sie als
`rule@v<n> <nud|led> "<kopf>"` bzw. `lexrule@v<n> <token|split|skip> [ … ]`. Eine Regel ist eine
**Syntax-Regel** oder eine **lexikalische Regel** (§1.3, §3.4d); beide aktivieren, versionieren und fallen
gleich.

- **`_activate R`** — R ist eine Regel oder eine Liste von Regeln. Installiert jede in Listenreihenfolge und
  liefert R. Eine schon aktive Regel ist ein RunError, geprüft für den ganzen Operanden, bevor irgendetwas
  installiert.
- **`_deactivate R`** — erzeugt eine Version ohne genau diese Regel(n) und liefert R; eine Grammatik-Op,
  kein Dict-Effekt, `_del` bleibt eine reine Dict-Operation. Eine Regel, die nicht in der aktuellen
  Grammatik steht, ist ein RunError. Eine deaktivierte Regel lässt sich mit derselben Identität wieder
  aktivieren.

Ein Wert, der keine Regel ist, ist für beide ein RunError. In der lebenden Grammatik ist eine Regel so alt
wie ihre Aktivierung: die zuletzt aktivierte überschattet.

**Eine Grammatik ist ein Wert** (ADR 0141, 0146): eine Regel oder eine flache Liste von Regeln, aktiv oder
nicht; jedes andere Element ist ein RunError. Die Op, die sie nimmt (`_bindin`, `_parse`, §3.4e), baut daraus
eine Grammatik, als wären genau diese Regeln installiert: innerhalb der Liste überschattet die zuletzt
gebaute (die mit der höchsten Identität), unabhängig von der Listenposition, und die Gruppen-Aktivität (§3)
ergibt sich wie bei einer echten Installation. Einen Snapshot der lebenden Grammatik als Wert gibt es nicht.

**Eine Änderung ist global** (ADR 0112). `_activate`/`_deactivate` schreiben die eine lebende
Grammatik, und dieselbe Änderung erreicht jeden Rumpf, der gerade auf dem Stack läuft — den ändernden selbst
und alle seine Aufrufer —, jeweils ab seiner nächsten Unit (§5.2). Eine Entfernung trifft damit auch
Aufrufer, die die Regel in späteren Units noch brauchen. Ein Makro, das nicht läuft, behält seine Capture
(§5.1): jede spätere Aktivierung beginnt wieder bei ihr.

**Eine Aktivierung lebt so lange wie ihr Scope** (ADR 0163): der innerste Scope, der beim `_activate` offen
ist — derselbe, in den `_local` deklariert, Slot-Namensräume übersprungen (§5.4). Schliesst er, regulär oder
weil ein Fehler durch ihn hindurch abwickelt, wird jede seiner noch installierten Regeln zurückgenommen wie
mit `_deactivate`, und eine ältere Regel, die sie überschattet hat, gilt wieder. Ohne offenen Scope (Frame
0, ein per `_eval` getriebener Top-Level, also jedes `import`) ist eine Aktivierung dauerhaft.
`_deactivate` vor dem Schliessen bleibt erlaubt; ein Regelwert, der den Scope verlässt, bleibt ein Wert und
lässt sich wieder aktivieren. Einen zweiten Scope trägt der Slot: ein `_bindin`-Slot parst seinen Inhalt
unter einem Grammatik-Wert, ohne die lebende Grammatik zu berühren (§3.4e).

**Gruppen erreichen keinen Rumpf-Parse** (ADR 0122). Eine Gruppenänderung trifft nur die lebende Grammatik:
sie steuert keinen Parse, sondern das Chunking des ungelesenen Texts (§1.3), also bleiben die
Rumpf-Captures und ihre Caches gültig.

### 3.2 Der Regel-Bau captured den Makro-*Wert*

`_rule <prec> <pattern> <macro>` löst das Makro-Argument **beim Bau der Regel** auf und legt den Wert in die
Regel (Snapshot, keine Late-Binding-Namensauflösung). Ein späteres Umbinden des Namens ändert gebaute
Regeln nicht; wer die Regel ändern will, baut und aktiviert eine neue. Hielte die Regel nur den Namen, würde jede
Dict-Mutation potenziell die Grammatik-Semantik ändern — der Parse wäre nicht mehr pro Grammatik-Version
deterministisch (§7.1) und das Caching (§8) bräche.

**Jeder Regel-Rumpf sieht seine eigene Regel** (ADR 0113). Die Regel hält eine private Kopie des Makros,
deren Capture die des Makros **plus die Regel selbst** ist — nicht die aktuelle Grammatik, eine anderswo
später installierte Regel bleibt also unsichtbar. Der Rumpf parst damit Aufrufe der eigenen Regel in jeder
Tiefe, und Rekursion braucht keine Vorabdeklaration. Die Kehrseite: eine ältere Regel desselben Kopfes
erreicht der Rumpf über Oberflächensyntax nicht mehr — dafür nimmt er ein Kern-Op oder ein vor dem
Regel-Bau definiertes Makro. Ein Rumpf, der den eigenen Kopf versehentlich benutzt, rekursiert bis ans
Tiefenlimit.

`<pattern>` ist ein Pattern-Wert (§3.4), meist `_pattern … _end`; ein nackter `_opt`/`_rep` hat kein
Kopf-Terminal (§3) und ist ein BuildError.

### 3.3 Die Bind-Keyword trägt den Sort (ADR 0065)

Ein Slot-Sort ist eine Eigenschaft **der Regel, nicht des Keys** — er kommt aus der Bind-Keyword an der
Slot-Stelle im Pattern, nicht aus einer globalen Deklaration. Derselbe Key kann in zwei Regeln zwei
verschiedene Sorts tragen.

| Keyword | Sort | defer | Bemerkung |
| --- | --- | --- | --- |
| `_bind X` | `nil` | nein | Default, ein Deref |
| `_bindtype T X` | der Sort, den die Id T nennt | nein | T ein Nud-Atom, zur Laufzeit zur `_typeof`-Id ausgewertet (die Schlüssel `_T_*` der Prelude); jede andere Id ist ein RunError `_bindtype: no type id N` |
| `_binddefer X` | `macro` | ja | geparst, aber unausgewertet (§3.4b) |
| `_bindbody X` | `macro` | ja | Folge von Units, Ausdehnung per Token-Bilanz (§3.4c) |
| `_bindin G X` | `macro` | ja | wie `_bindbody`, der Inhalt aber neu gechunkt und geparst unter der Grammatik G (§3.4e) |
| `_bindraw X` | roh | nein | liest wie `_bind`, bindet aber ohne Koerzierung: ein nacktes Wort kommt als sein Place an, ein Wert als er selbst |

Die Ids: 0 nil, 1 place (bindet ungelesen, lvalue, §4.4), 2 macro, 3 pattern, 4 nt, 5 int, 6 float, 7 char, 8 rule,
16 + e eine Sequenz mit Elementid e (16 irgendeine Sequenz, ein String eingeschlossen, ihr Elementtag bleibt; 23
ein String). `int` und `float` nehmen genau einen int bzw. float, einen Key durchgelesen, ohne Promotion;
`char` nimmt einen char oder wandelt einen int im Skalarbereich. `_bind X` ist die Id 0.

```
_pattern _word ACC = _bind VAL _end
```

`_bind VAL` bindet `VAL` mit Sort `nil` — ohne jede vorherige Deklaration. Es gibt keine Registry neben dem
Dict mehr und keinen Deklarations-Fehler: der Sort ist vollständig lokal zur Pattern-Stelle, die ihn bindet.

- **`term` ist kein Typ.** Ein Terminal *ist* sein Name, und ein Name ist ein String — ein Wertkonstruktor,
  dessen ganzer Inhalt ein Name ist, trägt nichts, was `string` nicht trägt. `_word foo` liefert deshalb in
  Wert-, Operanden- und Ausdrucksposition denselben String. Das **Pattern-Element bleibt** (`PTerm`), aber
  sein Produzent ist seit ADR 0077 nicht mehr auf `_word` beschränkt: ein Pattern-Rumpf ist eine Folge von
  Operanden wie jeder andere auch, und ein Operand-*Wert* entscheidet über das Pelem — ein String wird
  `PTerm`, ein `NT` wird `PSlot`, ein `Pat` spliced. `_pattern "foo" _end` baut damit eine Regel mit
  Head `foo`, weil ProScripts `"`-Regel einen String liefert wie jeder andere Wertproduzent.

### 3.4 Sub-Patterns (`_opt`/`_rep`/`_alt`/`_collect`)

**Ein Pattern-Wert für beide Schichten** (ADR 0136). `_pattern`, `_opt`, `_rep`, `_alt`, `_cap`, `_notword`,
`_chars`, `_notchars` und `_till` liefern alle einen Pattern-Wert (`_typeof` 3); ein Pattern oder eine
Liste von Patterns spliced in jedes andere. Erst der Regel-Konstruktor entscheidet die Schicht:
`_rule`/`_ruleright` übersetzen es in Parser-Elemente, `_lexrule`/`_lexsplit`/`_lexskip` in lexikalische
(§3.4d), und jeder lehnt mit einem `BuildError` ab, was seine Schicht nicht kennt — `_chars`/`_notchars`/`_till`
und `BOL` unter `_rule`; ein Slot oder `_notword` unter `_lexrule`/`_lexsplit`/`_lexskip`. Auch jede
FOLLOW-, Gate-, `_rep`- und `_alt`-Prüfung unten läuft beim Regel-Bau; schichtneutrale Fehler meldet schon der
Builder.

Drei Sub-Pattern-Konstrukte, `_end`-geschlossen analog `_pattern … _end` (nicht `[ … ]` — das hielte `[`/`]`
als Oberflächen-Terminals nicht frei). Ihr Gate ist das **FOLLOW** (`Grammar.follow_of`, ADR 0066/0127), eine
*Menge* von Terminals. Hinter einem Sub-Pattern enthält sie:

- ein folgendes Terminal;
- die Zweig-Leads eines folgenden `_alt`, plus das FOLLOW hinter ihm, wenn es einen leeren Zweig hat;
- durch einen `_rep` hindurch: seine Leads (wenn terminal-geführt) plus was dem `_rep` folgt;
- am Pattern-Ende: das FOLLOW der einschließenden Regel/Slot-Stelle; fehlt es (Unit-Ende), heißt das Gate
  schlicht "Unit nicht erschöpft".

Ein Slot, ein slot-geführtes `_alt` oder ein `_opt` an dieser Stelle machen das FOLLOW unentscheidbar — ein
`BuildError` beim Regel-Bau. Das FOLLOW vererbt sich über die Slot-Grenze aus der einschließenden Regel.

- **`_opt … _end`** — optionales Sub-Pattern (LL(1), kein Backtracking). Ein terminal-geführtes Sub-Pattern
  (`_opt _word <term> … _end`) gated **positiv**: steht `<term>` als nächstes Token an, wird normal gematcht.
  Ein slot-geführtes gated **negativ**, weil ein Wert praktisch jedes Token als FIRST hat: es wird gematcht,
  wenn ein nächstes Token existiert **und** es nicht im FOLLOW liegt. Nicht genommen bindet **jeder** Slot
  darin `Nil` bzw. — für einen `_collect`-Slot — die leere Sequenz, ohne ein Token zu konsumieren. Damit
  koexistieren `if…then…else` und `if…then` in *einer* Regel, und ein trailing `_opt` funktioniert auch
  **innerhalb eines Slots** (`{ y = 1 ; y = 2 ; }`). Ein von einem `_opt` oder `_alt` geführtes `_opt` ist ein
  `BuildError`.
- **`_alt <zweig> … _end`** — Auswahl (ADR 0127). **Jeder Operand ist ein Zweig**; ein Zweig aus mehreren
  Elementen ist ein `_pattern … _end`. Ein Operand-Wert wird zum Zweig wie jedes Pattern-Element (String →
  Terminal, Bind oder Key → Slot, Liste und Pattern splicen), ein Zweig, der selbst ein `_alt` ist, wird
  eingeebnet. Mindestens zwei Zweige. Gewählt wird LL(1), in dieser Reihenfolge:
  1. ein terminal-geführter Zweig, dessen Lead das nächste Token ist (über einen Zeilenumbruch hinweg wie
     beim `_opt`);
  2. sonst der slot-geführte Zweig, wenn das Slot-Gate das nächste Token gegen das FOLLOW des `_alt` zulässt;
  3. sonst der leere Zweig;
  4. sonst ein `ParseError`, der die erwarteten Leads nennt.

  Erlaubt sind terminal-geführte Zweige mit verschiedenen Leads, höchstens ein slot-geführter und höchstens
  ein leerer. Zwei Zweige mit demselben Lead, zwei slot-geführte, zwei leere und ein von
  `_opt`/`_rep`/`_alt` geführter Zweig sind ein `BuildError`, ein `_bindbody`/`_bindin` im `_alt` auch.
  Die Slots nicht genommener Zweige binden `Nil` bzw. die leere Sequenz. **Ein abwesender Slot überschreibt
  nie einen anwesenden desselben `dst`** im selben Match: `"a" X | "b" X` bindet `X` aus dem genommenen Zweig
  (das gilt auch für `_opt`); zwei anwesende skalare Slots — der letzte gewinnt. In einer Regelgruppe ist
  `_alt` ein gegatetes Element wie `_opt`: zwei Regeln, die auf einem `_alt` auseinandergehen, kollidieren,
  und zwei `_alt` sind parser-gleich, wenn ihre Zweige es der Reihe nach sind.
- **`_rep _collect <bindkw> <key> … _end`** — matched sein Sub-Pattern wiederholt, bis ein Token seines FOLLOW
  ansteht; steht der `_rep` selbst am Ende des Patterns, ist es das Ende der Unit. Zwei unmittelbar
  aufeinanderfolgende `_rep`s sind erlaubt, wenn der zweite terminal-geführt ist oder von einem `_alt` mit nur
  terminal-geführten Zweigen; ein slot-geführter zweiter ist ein `BuildError` (kein Gate zwischen ihnen). Jeder
  `_collect`-Slot sammelt seinen Wert über die Iterationen zu einer Sequenz, deren Element-Sort die innere
  Bind-Keyword bestimmt (0 Iterationen → leere Sequenz). `_collect S` ist ein Op auf einem Slot-Wert S
  (ADR 0164), komponiert also mit jedem Bind-Keyword aus §3.3 und **nestet**: `_collect _collect _bind X` sammelt eine `listof listof nil` — nur das äußerste `_collect`
  markiert den Slot als Rep-Collect-Slot, jedes weitere fügt eine Sequenz-Ebene zum Element-Sort hinzu. Davon
  zu unterscheiden ist der **ungezwungene** Fall: ein einfaches `_collect _bind X` sammelt `listof nil`, und
  `nil` heißt *unbeschränkt* — ein Element darf selbst eine Sequenz sein. Eine Listen-Regel nestet damit in
  sich selbst (`[ 1 , [ 2 , 3 ] , 4 ]` hat Länge 3), ohne dass Rang irgendwo deklariert würde (ADR 0070) —
  Rang ist keine Eigenschaft, die diese Sprache kennt, sondern das Ergebnis dessen, was ein Slot über seine
  Elemente *sagt*. Auf einem Rumpf-Slot (`_bindbody`, `_bindin`) sammelt `_collect` genau einmal und
  roh (§3.4e); ein zweites `_collect` dort ist ein RunError, ebenso `_collect` vor einem Nicht-Slot. Der Rumpf braucht ≥1 Collect-Slot (jede Iteration muss mind. ein Token konsumieren). Macht
  Variable-Length-Konstrukte wie ein Listen-Literal ausdrückbar; ein String ist `_collect _bindtype _T_CHAR <key>`
  (die Id `_T_STRING` nennt ihn als Ganzes).

  Der Rumpf darf ein `_alt` und ein `_opt` mit `_collect`-Slots enthalten; jede Iteration hängt nur die
  anwesenden Slots an, Collect-Slots mit gemeinsamem `dst` sammeln in Iterationsreihenfolge in eine Sequenz.
  Ein von einem `_alt` geführter Rumpf (`{ "a" | "b" }`) gated positiv auf die Lead-Menge, wenn alle Zweige
  terminal-geführt sind, sonst wie ein slot-geführter Rumpf; mit leerem Zweig ist er ein `BuildError`, weil eine
  Iteration nichts konsumieren könnte. **Ein `_rep` nestet** im Rumpf, auch in einem `_alt`-Zweig oder `_opt`
  dort: pro äusserer Iteration trägt der innere `_rep` je Collect-Slot ein Element bei — die (evtl. leere)
  Sequenz seiner Matches dieser Iteration. Ein rumpf-finaler Slot oder `_rep` eines terminal-geführten Rumpfs
  stoppt am Stop und auch am eigenen Lead des Rumpfs, der die nächste Iteration öffnet.
- **`_notword W`** (ADR 0137) — W ist ein String oder eine nicht-leere Liste von Strings. Matcht genau ein
  Token, das keinem Terminal in W gleicht: jedes Zahl-Token, jedes Wort ausserhalb W, und einen
  Zeilenumbruch, wenn `EOL` nicht in W steht. Am Eingabeende matcht es nicht; es bindet nichts. Als Lead eines
  `_opt`- oder `_rep`-Rumpfs gated es auf genau diesen Test, und das FOLLOW dahinter muss in W liegen. Als
  `_alt`-Lead müssen die Leads aller terminal-geführten Geschwister in W liegen, und kein weiterer Zweig darf
  `_notword`- oder slot-geführt sein. Hinter einem Slot verankert es ihn mit „nicht in W": der Fold endet am
  ersten Token, das nicht in W liegt. Leads, FOLLOW und Anker sind damit Mengen der Form *nur W* oder
  *alles ausser W*; die Gruppen-Konfliktprüfung wendet dieselben Regeln an. Als erstes Element einer Regel ist
  es ein `BuildError` (kein Kopf-Terminal).
- **`_cap X P`** (ADR 0133, 0138) — X ist ein Key, P ein Element (`_pattern … _end` für mehrere). X bindet
  den exakten Quelltext der Tokens, die P matchte: vom `raw` des ersten bis zum `raw` des letzten, mit den
  `sep`s dazwischen, ohne Rand-Whitespace; ein Zeilenumbruch trägt `"\n"` bei. Matchte P nichts, bindet X `""`,
  liegt der `_cap` in einem nicht genommenen `_opt`/`_alt`-Zweig, `Nil`. In den Bindings steht der Cap vor
  den Slots in P. Ein `_cap` in einem `_rep` ist ein `BuildError`. Der Kopf einer nud-Regel darf in einem
  `_cap` liegen, der führende Slot einer led-Regel nicht. `O _cap X _rep _notword C _end _end C` bindet den
  Quelltext zwischen O und dem ersten C, Token für Token; auf Zeichen-Ebene leistet das `_till` (§3.4d).
- **`_collect` auch außerhalb eines `_rep`** ist erlaubt: an einer skalaren Pattern-Stelle bindet ein
  vorhandener `_collect`-Slot eine Ein-Element-Sequenz (typischerweise innerhalb eines `_opt`, wo "abwesend"
  dann die leere Sequenz bindet statt `Nil`). Mehrere Bindings, die denselben `dst` teilen, **konkatenieren in
  Pattern-Reihenfolge** statt dass die letzte gewinnt — das macht z. B. eine optionale führende Sequenz plus
  eine `_rep`-Fortsetzung auf einem Slot ausdrückbar. Ein `dst`, der sowohl von einem `_collect`- als auch von
  einem skalaren Slot gebunden wird, ist ein `BuildError` beim Regel-Bau.

Der Match bleibt seiteneffektfrei (§4.1): auch ein nicht genommener `_opt`- oder `_alt`-Zweig und jede `_rep`-Iteration
evaluieren und binden erst beim nachfolgenden `eval`. Da ein Match nun variable Arität pro Regel hat (0 Kinder
bei abwesendem `_opt`, N bei `_rep`), trägt der Parse-Baum eine **binding**-Liste pro Slot: `BVal`
(normal/present), `BNil` (abwesender `_opt`-Slot, skalarer Slot → `eval` bindet `Nil`, ohne zu evaluieren) und
`BCollect` (ein `_collect`-Slot, present oder abwesend → `eval` bindet die coerced Elementliste als Sequenz,
leer wenn abwesend).

### 3.4a Literalsyntax ist Grammatik (ADR 0143, 0144)

Strings und Kommentare sind **lexikalische Regeln** (§3.4d) mit Delimitern, die **aus der Grammatik kommen** —
kein Zeichen ist im Interpreter vorbelegt, und der Kern kennt kein Quote-Konstrukt. ProScripts String:

```
_activate _lexrule _pattern _word " _cap TEXT _till _word " _word " _end _macro TEXT _end
```

Ein String-Literal ist ein Token, das die Regel schneidet; ihre Aktion liefert den Capture als String, und
das Wort wird zum Literal wie eine Zahl auch, kein ausgewerteter Ausdruck — der Match bleibt
seiteneffektfrei (§4.1). Ein char-Literal (`'a'`) ist dieselbe Regel mit `_char` in der Aktion.

**Inhaltsregel** (ADR 0149): der exakte Text zwischen den Delimitern — kein Trimmen, jedes Zeichen,
Zeilenumbrüche eingeschlossen. `""` ist der leere String, `" a  b "` behält beide Ränder, und `"a // b"` ist
ein String, weil ein Trivia-Start keinen Regel-Match schneidet (§3.4d).

**Wo der Text endet:** vor dem **ersten** Schluss-Delimiter (`_till`, §3.4d). `"a" b"` endet nach `a`,
`/* a /* b */ c */` nach `b`. Fehlt der Schluss, matcht die Regel nicht, die Zeichen chunken wie ohne sie,
und der Parser meldet den Fehler am `"` — der Tokenizer bleibt total.

**Kein Escaping.** Wer ein `"` im Text braucht, definiert einen zweiten Delimiter-Satz (`""" … """`) — eine
ProScript-Zeile (`quote O C`, §9); Escaping ist in dieser Sprache eine Grammatikfrage. Ein Literal darf
**Zeilen überspannen**; der Umbruch steht verbatim im Ergebnis, und sein Token zählt die Zeilen der
folgenden weiter (§1.3).

Der **Kommentar** ist eine Trivia-Regel (`_lexskip`, §3.4d): `_pattern _word // _till EOL _end` und
`_pattern _word /* _till _word */ _word */ _end`. Er gilt überall, wo ein Token beginnen darf — `//note`,
`x = 1//c` und `a/**/b` sind Kommentare. Der Zeilenkommentar endet am `EOL`-*Anker* und **konsumiert** den
Umbruch nicht (ADR 0084): ein Newline ist eine Grenze, kein Delimiter, den der Text besitzt — verschluckt
gehörte das erste Token der Folgezeile noch zum Kommentar.

### 3.4b Aufgeschobene Slots (`_binddefer`)

`_binddefer <key>` bindet einen Slot **geparst, aber unausgewertet**: der Slot wird ganz normal geparst — die
Präzedenz bestimmt also wie sonst seine Ausdehnung — aber statt des Ergebnisses bindet der Parser die
konsumierte Token-Slice als Makro-Body, wie ein `_macro … _end` um sie. Der Slot ist damit immer makro-typisiert, und das
Regel-Makro entscheidet, **ob** und **wie oft** der Operand läuft. Ein bereits explizit geschriebenes
`_macro … _end` wird unverändert durchgereicht — ein `_binddefer`-Slot nimmt also beide Schreibweisen.

Zwei Konstrukte, die ohne ihn nicht ausdrückbar waren, sind kurzschließendes `and`/`or` (der rechte Operand
läuft nur, wenn der linke die Antwort offen lässt) und eine `while`-Bedingung, die pro Iteration neu
auswertet. `a and b or c` gruppiert dabei weiter korrekt als `(a and b) or c`: der aufgeschobene Slot parst
bei seiner Regel-Präzedenz, `or` (lockerer) bindet ihn also nicht mehr ein. Genau das kann ein roher
Token-Scan nicht leisten — deshalb wird geparst und erst *danach* verpackt.

Aus demselben Mechanismus fällt ein Makro-**Literal** ab: reduziert ein Regel-Makro zu genau dem
`_binddefer`-Slot-Key, hebt es die Slice als Makro in Ausdrucksposition — das makro-typisierte Gegenstück zum
Klammer-Idiom. Darauf baut ProScript den Block `{ … }` (§9).

Gating (beide Fehler): der **führende** Slot einer led-Regel kann nicht aufgeschoben werden (er wird vom
Pratt-Loop geparst, bevor die Regel überhaupt feststeht — seine Ausdehnung ist nicht rekonstruierbar), und
`_binddefer` ist innerhalb `_rep` verboten (bräche den Ein-Wert-pro-Iteration-Vertrag von §3.4).

Ein aufgeschobener Ausdruck läuft *nach* dem Binden aller Geschwister-Slots (und ggf. mehrfach), aber **an
seiner Aufrufstelle** (ADR 0101/0104): der Bind gibt dem Makro die Umgebung des Aufrufers mit, und jede
Aktivierung läuft dort. Er sieht also die Variablen, die neben ihm im Quelltext stehen, nicht die Slots der
Regel, die ihn ausführt — eine Regel, deren Slot `X` heisst, verdeckt kein `X` ihres Aufrufers.

Grenze: ein aufgeschobener Slot als **letztes** Pattern-Element parst bei der Regel-Präzedenz (Slot-Präzedenz,
oben). Bei einer Statement-Regel mit hoher Präzedenz lässt das nichts mehr zu — ein trailing Zweig braucht dann
weiterhin ein explizites `_macro … _end`. Folgt dem Slot dagegen ein **Terminal**, parst er beim `loosest`
floor bis zu seinen Anker-Terminals (§3) und nimmt auch Zuweisungen auf.

### 3.4c Rumpf-Slots (`_bindbody`)

`_bindbody <key>` bindet einen Slot als **Folge von Units** statt als einen Ausdruck. Seine Ausdehnung ist
weder eine Präzedenz- noch eine Parse-Frage, sondern eine **Token-Bilanz** (ADR 0110): das Terminal, das im
Pattern vor ihm steht, erhöht die Tiefe, das Terminal hinter ihm senkt sie, und dieses auf Tiefe 0 beendet
den Slot. Ist das Stop-Terminal `_end`, erhöht jedes Wort, das mit `_end` schliesst (`_macro`, `_pattern`,
`_opt`, …), die Tiefe, sonst nur das Terminal davor (ADR 0177) — ein `_pattern … _end` in einem
`_macro … _end` schliesst also nicht dessen Slot. Das Stop-Terminal muss es geben, und in `_opt`/`_rep` steht
es nicht fest, dort ist der Modus verboten. Der verbrauchte Slice wird wie bei `_binddefer` als `_macro … _end` gebunden, die Regel
entscheidet also weiter, *ob* und *wie oft* er läuft.

Beim Lesen wird der Inhalt **nicht** geparst — er parst Unit für Unit, wenn der Block läuft (§5.2), und
darf deshalb Syntax benutzen, die erst weiter oben im selben Rumpf entsteht. Ein Parse-Fehler im Block
meldet sich bei seiner ersten Aktivierung, nachdem die Units davor gelaufen sind; ein nie aktivierter Block
meldet keinen. Die Bilanz zählt die Tokens, wie der Host sie schneidet: ein String-Literal ist ein Token
(§3.4a), ein `}` darin zählt also nicht. Mit `_collect` bindet der Slot statt des Makros die Liste der Werte
seines Inhalts (§3.4e).

```
_activate _rule 90 _pattern _word { _bindbody BLOCK_M _word } _end   _macro BLOCK_M _end
```

Das ist ProScripts `{ … }`. Der Unterschied zum `_binddefer` davor ist die **Ebene**: in einem Rumpf
schliesst der Zeilenumbruch die Unit (§1.3a), ein Block nimmt also ein Statement pro Zeile ohne `;`, und
`- 1` auf eigener Zeile ist eine eigene Unit statt einer Subtraktion — beides genau wie auf Top-Level.

Ein Rumpf ist trotzdem ein Slot: sein Stop-Terminal wird an ein verschachteltes abschliessendes `_opt`
vererbt wie jede andere FOLLOW auch.

### 3.4d Lexikalische Regeln (`_lexrule`/`_lexsplit`/`_lexskip`)

```
_lexrule  <pattern> <makro|NIL>     Token-Regel, konkurriert am Token-Start (§1.3)
_lexsplit <pattern> <makro|NIL>     beansprucht zusätzlich jede Position, an der es matcht
_lexskip  <pattern>                 Trivia-Regel: ihr Match wird verworfen wie Whitespace
```

Das Pattern ist ein reguläres über Zeichen (ADR 0129, 0132): `_chars S` (ein Zeichen aus S), `_notchars S`
(ein Nicht-Whitespace-Zeichen ausserhalb S), ein String als Zeichenfolge, `_opt`/`_rep`/`_alt`, `_cap` und:

- **`_till P`** (ADR 0148) — der kürzeste Lauf beliebiger Zeichen (Whitespace und `\n` eingeschlossen) bis
  zur ersten Position, an der P matcht; P selbst wird nicht konsumiert. Gibt es keine, stirbt der Pfad.
  `_till` darf leer matchen. `O _till C C` liest also von O bis zum ersten C.
- **Zeilen-Anker** (ADR 0148) — der einzeichige String `EOL` ist ein nullbreiter Zeilenende-Anker: er hält vor
  einem `\n` oder am Textende. Ein längerer String mit `\n` bleibt eine Zeichenfolge. `BOL` (§2) ist sein
  Gegenstück, ein nullbreiter Zeilenanfang-Anker: am Textanfang, wo der Tokenizer weiss, dass dort eine Zeile
  beginnt, oder direkt nach einem `\n`. In den Text wird nichts eingefügt, `raw`, `sep`, `_cap` und Positionen
  sehen ihn nie.

Gematcht wird ohne Backtracking über Positionsmengen; pro Endposition gewinnt der erste Pfad — `_opt` nimmt
lieber, `_rep` ist gierig, `_alt` bevorzugt den ersten Zweig. Alle drei Ops liefern den inaktiven Regelwert
(§3.1). Ein `BuildError` beim Bau sind: ein leerer `_chars`/`_notchars`-String, ein `_cap` in einem `_rep` oder
in einem `_till`-P, ein `_rep`, dessen Rumpf leer matchen kann, ein Pattern, das nur leer matchen kann, und
jedes Element der Syntax-Schicht (§3.4).

**Trivia** (ADR 0144, 0149). Eine `_lexskip`-Regel hat keine Aktion. An einem Token-Start wird sie vor jeder
Token-Regel versucht — der längste Trivia-Match gewinnt, bei Gleichstand der jüngste —, und keine
Beanspruchung schneidet sie. Ihre Startpositionen beenden einen Default-Lauf wie eine beanspruchte Position,
schneiden aber keinen Regel-Match: `"a // b"` bleibt ein String. Der gematchte Text landet im `sep` des
nächsten Tokens; `_cap` und das Neu-Chunken (§3.4e) geben ihn wieder. Ein
Trivia-Match erzeugt kein `TNL`: ein `\n` darin beendet keine Unit, zählt aber die Zeilen weiter. Endet die
Regel am `EOL`-Anker, bleibt der Umbruch dem Tokenizer, der sein `TNL` wie sonst ausgibt. Findet P keinen
Schluss, matcht die Regel nicht, die Zeichen chunken wie ohne sie, und der Parser meldet den Fehler.

**Captures** (ADR 0133). `_cap X P` bindet X an den Text, den P matchte — möglicherweise leer, `Nil` in einem
nicht genommenen `_opt`- oder `_alt`-Zweig. Ein abwesender Capture überschreibt nie einen anwesenden
desselben Namens.

**Die Aktion** läuft **zur Parse-Zeit**, nicht beim Chunking: für ein Wort-Token in Nud-Position, das keine
eigene Nud-Regel hat und von dieser Regel geschnitten wurde. Ihr Makro bekommt je Capture eine Bindung, und
sein Ergebnis ersetzt das Wort als Literal. Liefert es `nil` oder den Rohtext des Tokens, **lehnt die Regel
ab**, und das Wort bleibt ein Wort; jeder andere Wert, auch ein anderer String, ist das Literal. Das Ergebnis
wird pro Regel und Text gemerkt, ein Literal in einer Schleife wird also einmal gewandelt. Der Vertrag dafür:
eine Aktion ist rein, sie rechnet nur aus ihren Captures und hat keine Effekte. Eine Regel ohne Aktion
(`NIL`) schneidet nur.

Einen String gegen eine einzelne Token-Regel liest `_match` (§3.4e). So liest ProScript Zahlen aus Strings
(`toint`/`tofloat`) mit derselben Regel, die Literale liest (§9).

### 3.4e Slots unter einer anderen Grammatik (`_bindin`, `_parse`)

`_bindin G X` (ADR 0141, 0146) bindet einen Slot, dessen Inhalt unter dem Grammatik-Wert G (§3.1) gelesen
wird. G ist ein Operand, ausgewertet beim Bau des Patterns, X ein Name wie bei `_bind`. `_bindin` und
`_bindbody` sind **ein** Slot-Modus und unterscheiden sich nur in der Grammatik; der Slot steht unter
denselben Regeln: ein Terminal vor und hinter ihm, nicht in `_opt`/`_rep`/`_alt`, nicht als führender Slot
einer led-Regel.

- **Ausdehnung** — die Token-Bilanz von §3.4c, über die **Host**-Tokens. Sie hängt nie davon ab, wie der
  Inhalt parst: `ebnf … ebnf … end … end` endet am zweiten `end`.
- **Neu-Chunken** — der Text des Slices (`sep` und `raw` jedes Tokens) wird unter den lexikalischen Regeln von
  G neu tokenisiert, nur unter ihnen; ohne solche Regeln unter dem Default-Chunking. Die Tokens behalten ihre
  echte Zeile und Quelle, Fehler zeigen in die Datei.
- **Grammatik im Slot** — G plus die Regel, deren Pattern den Slot hält (in einem geteilten Gruppen-Präfix:
  die Kandidaten), das Gegenstück zu §3.2. So schachtelt eine Teilsprache in sich selbst, ohne dass G die Regel
  hält, die G hält. Keine Host-Regel gilt darin, ein Host-Operator faltet also nicht hinein.
- **Bindung** — einfach ein Makro über den neu gechunkten Tokens, mit der Grammatik im Slot als Capture,
  geparst, wenn es läuft.
- **`_collect`-Bindung** (für `_bindin` und `_bindbody`) — der Inhalt parst schon beim äusseren Parse als
  Folge von Ausdrücken: jeder ein maximaler Parse beim `loosest` floor, der nächste beginnt, wo der vorige
  endete, Zeilenumbrüche dazwischen werden übersprungen. Beim Binden wird jeder der Reihe nach ausgewertet,
  ohne Deref (wie `_bindraw`), und X bindet die Liste, leer bei leerem Inhalt.
- **Regelgruppen** — zwei Regeln, die sich einen `_bindin`-Slot teilen, kollidieren, ausser sie teilen
  dasselbe G (physisch dieselbe Liste) und dasselbe FOLLOW des Slots.

Ein **Abschnitt in einer anderen Sprache** ist damit ein `_bindin`-Slot mit Kopf und Schluss-Terminal
(ADR 0150), eine dichte Folge von Befehlen die `_collect`-Liste seiner Grammatik. Grenze: der Slice ist zuerst
unter dem Host gechunkt, Host-Trivia gilt also auch darin — ein `/*` in `regex … end` öffnet einen
Kommentar bis zum nächsten `*/` und kann das `end` verschlucken. Ein Kommentar im Slot ist nur dann einer, wenn G eine Trivia-Regel trägt.

Zwei Ops lesen einen String, der erst zur Laufzeit existiert (ADR 0142, 0146, 0175), beide über ein Native
`__PARSE__`:

- **`_match L S`** — L eine **lexikalische Regel**: matcht L gegen ganz S und liefert den Wert der Aktion —
  oder S, wenn L keine hat oder die Aktion `nil` liefert. Ohne vollen Match wirft `_match` einen ParseError an
  `ERROR` (§6.3).
- **`_parse G S`** — G eine **Syntax-Regel oder eine Liste**: S wird unter den lexikalischen Regeln der
  Grammatik gechunkt, unter genau dieser Grammatik geparst (ohne eigene Regel, kein Slot hält einen String) und
  ausgewertet wie der Inhalt eines `_collect _bindin`-Slots; das Ergebnis ist die Liste. Ein Parse-Fehler wirft
  einen ParseError an `ERROR`, ein Fehler aus einer Aktion oder beim Auswerten bricht ebenso durch.
- die falsche Art ist ein RunError, der das Wort nennt (`_match: expected a lexical rule, got a rule`).

`_eval` (§6.5) treibt dagegen ein lebendes verschachteltes Top-Level unter der aktuellen
Grammatik, Unit für Unit. `_parse` und ein `_collect _bindin`-Slot parsen alles vorab unter einer festen
Grammatik: eine Grammatik-Änderung durch einen der Werte erreicht keinen der anderen.

### 3.5 Inline `_macro`/`_pattern` als Operand

Bauen ist ein Build-Zeit-Akt (`body_id`-Vergabe, Grammatik-Freeze); das reine, seiteneffektfreie Parsing
(§4.1) baut deshalb nichts. `_macro … _end` ist eine Regel der Prelude über `__MACRO__` (§1.4), deren
Rumpf-Slot den rohen Token-Slice bis zum balancierenden `_end` fängt (§3.4c) — Parsing bleibt rein. `eval`
baut den Wert beim ersten Erreichen und **merkt sich ihn** (build-once), weil der Knoten im gecachten
Parse-Baum steht: jede weitere Aktivierung desselben
Parse-Baum-Knotens (z. B. über eine Rückwärts-Schleife) liefert **dieselbe** Makro-Identität, statt wie ein
benannter `_macro` bei jeder Neuauswertung eine neue zu prägen. Die erfasste Grammatik ist die, unter der der
umgebende Text **geparst** wurde — die Grammatik seiner Unit, auf Top-Level wie im Rumpf (§5.2). Eine Regel, die erst danach installiert wird, sieht das Literal nie, auch nicht, wenn es erst
später gebaut oder aktiviert wird. Nur getriebener Quelltext (`_eval`, §6.5) parst unter einer
späteren Grammatik.

Ermöglicht `a = _macro … _end` und `if c then _macro … _end` ohne Vorbindung an einen Key.

---

## 4. Evaluationsmodell — parse-then-eval, Post-Order

### 4.1 Pro Unit: erst vollständig parsen, dann evaluieren

`parse(0)` produziert **seiteneffektfrei** einen Parse-Baum (Knoten = Regel + Kind-Ergebnisse). Match schreibt
keine Slot-Keys, evaluiert nichts, ruft in verworfenen Pfaden (`_opt`/`_rep`) nichts auf. Erst nach
vollständigem Parse läuft `eval` über den Baum.

### 4.2 Eval in Post-Order, Werte statt Temps

```
eval(node):
  vals = [eval(child) für jeden gebundenen Slot]   ; Kinder ZUERST, vollständig
  vals = [coerce(slot, v) für (slot, v)]           ; Derefs (§4.4) — noch vor jedem Store
  act  = neuer Namensraum
  für (slotkey, v) in zip(slots, vals): act[slotkey] = v
  result = run_body(node.rule.macro, act)          ; Aktivierung, §5.3
  return result
```

Die Slots landen nicht im Dict, sondern im **eigenen Namensraum** der Aktivierung (§5.4), der mit ihr verfällt.
Die Ergebnisse fließen als Werte über die Eval-Rekursion. Trace `3 * ( 28 / 7 )`: der DIV-Knoten evaluiert
komplett zu 4 in seinem eigenen Namensraum, *dann* bindet MUL seine Operanden `3, 4` → 12. ✓

**Die Invariante deckt auch nackte Key-Operanden** (ADR 0090). Ein nackter Bezeichner evaluiert zu `Key k`
(§4.4); sein Deref passiert in der Lesephase, bevor irgendein Slot dieses Schritts geschrieben wird. `x + ACC`
bindet also `ACC ← x` und `OP ←` den *alten* Wert von `ACC`; eine Regel mit Slots `A`/`B` vertauscht bei
`B <+> A` korrekt. Ein Slot-Key darf deshalb frei als Operand der Expression stehen, die ihn bindet. Zwei
*Aktivierungen* derselben Regel teilen nichts: jede bindet ihre Slots in einen eigenen Namensraum, ein
rekursiver Aufruf überschreibt also die Slots seines Aufrufers nicht.

### 4.3 Ergebnis-Semantik: der Wert der letzten Unit mit Wert

Das Substitut ist das Reduktionsergebnis des Rumpfs. Ein Frame — ein **Makro-Frame** (Aktivierung durch
`_exec`/`run` oder als Regel-Reduktion, §4.2) wie der **Top-Level-Frame** (Frame 0, §6.4: die laufende
Datei, der REPL, ein per `_eval` getriebener Text, §6.5) — führt ein Result-Register, das jede Unit-Auswertung
überschreibt, **ausser sie liefert `nil`**: es gewinnt die letzte Unit, die einen Wert *hat*
(ADR 0073/0087). Ein Rumpf, in dem nichts einen Wert liefert, reduziert zu `nil`.

Die Regel hatte ursprünglich einen anderen Zweck: sie schützte davor, dass die reinen Effekt-Instruktionen
(`_store`, `_del`, …) das Register mit `nil` klobbern. Seit sie selbst einen Wert liefern (§1.4, ADR 0072)
greift dieser Schutz ins Leere. Was die Regel heute trägt, ist die wertlose Unit — eine Schleife (§6.1), ein
`_exec` auf `nil` —, die mit bedeutungstragenden gemischt steht und sonst das zuletzt sichtbare Ergebnis
verdeckte. Ein Kommentar ist Trivia (§3.4d) und bildet gar keine Unit. Eine `_rule`-Zeile hat einen Wert,
die Regel (§3.1), und zählt wie jede andere.

Ein `{ … }` segmentiert wie das Top-Level (§3.4c), also gilt der Skip im Makro-Frame wie in Frame 0
(ADR 0087): er ist kein Schild für Effekt-Ops, sondern die Regel, die eine wertlose Unit überall stehen
lässt. Die Frage „was liefert dieses Makro?" bleibt eine Frage an die letzte *bedeutungstragende* Zeile.

Beide Varianten bleiben dynamisch: es wird nicht statisch das textuell letzte Element geraten, sondern zur
Laufzeit der tatsächlich letzte (Makro-Frame) bzw. tatsächlich letzte nicht-nil (Top-Level) Wert genommen.

### 4.4 Bind-Koerzierung: lvalue/rvalue über den Slot-Typ

Mit aktivem `place`-Typ braucht `a = 5` vs. `a + 1` eine Regel: nackte Identifier parsen als **Place** mit
leerem Pfad (kein Lookup beim Parsen — Parse bleibt rein syntaktisch, §7.1). Die Auflösung passiert beim
**Bind**, typgesteuert:

- Slot-Typ `place` (`_bindtype _T_PLACE`) → bindet den Place **ungelesen** (lvalue). Alles andere ist ein RunError
  `expected a place, got a <sort>`.
- Slot-Typ `nil` (`_bind`, Default) → **liest den Place durch** beim Bind (Deref des Keys, dann Index entlang
  des Pfads), gelesen vor jedem Store desselben Bind-Schritts (§4.2); undefinierter Key = Laufzeitfehler.
  `nil` ist seit ADR 0065 der einzige derefende Skalar-Sort — der frühere separate `value`-Sort ist darin
  aufgegangen, weil `coerce` auf `value` Sequenzen ablehnte und damit genau die Ops sperrte, die `nil`
  eigentlich brauchten.

**Ein Accessor liefert einen Place, indem er einen verlängert** (ADR 0128, 0171). `_nth X I` auf einem Key,
der eine Sequenz hält, liefert den Place `X [I]`, prüft den Index sofort und schreibt mit `_store _nth X I V` ein
Element, auch in reinem Kern-Code; hält der Key einen Place (ein Alias), wird dieser ungelesen verlängert; ist
das Element selbst ein Place (ein roher Key), liefert `_nth` diesen. Auf einem Sequenz-Wert, etwa einem
Rechenergebnis, liefert es das Element. Ein Accessor, der seinen Lead mit
`_bindraw` bindet, bekommt ein nacktes Wort als Place und einen geschachtelten Accessor als den Place, den
dieser lieferte — `m[i][j]` ergibt den Place `m [i; j]`, ohne `m` anzufassen. Jeder Writer nimmt deshalb einen
Place und komponiert mit jedem Accessor: `a[i] += v`, `a[i]++` und `m[i][j] = v` brauchen keine eigene Regel.

Das ist die lvalue/rvalue-Unterscheidung, realisiert im vorhandenen Typ-Guard-Mechanismus — kein neues
Konstrukt. Eine Zuweisung, die durch den in einem `place`-Slot gehaltenen Place schreibt, gibt echte Variablen;
`a = b = 5` funktioniert ohne Sonderfälle.

**Der lvalue kann berechnet sein** (ADR 0064/0070). Ein Regel-Ausdruck ist statisch sortlos — er darf jede
Wertform liefern, einen Place eingeschlossen —, also greift der Guard bei ihm nicht und `coerce` entscheidet
zur Laufzeit:

```
K = _macro _get _word NIL _end
exec K = 7            /* schreibt nach NIL */
```

Der Preis ist die Diagnose-Phase, nicht die Sicherheit: `1 + 1 = 5` ist ein RunError statt eines ParseErrors,
weil der Laufzeit-Check ohnehin immer da war. Zurückkaufen lässt sich das nicht — nicht einmal die engste
Fassung („eine Regel liefert nie einen Place") stimmt, wie das Beispiel zeigt.

**Der statische Guard urteilt daher nur über zwei Knotenformen:** ein Literal (dessen Sort auf der Hand liegt)
und einen Inline-Build (dessen führendes Schlüsselwort ihn festlegt, §7c). Die überhaupt erreichbaren
Slot-Sorten sind genau die der Bind-Schlüsselwörter — `nil` · `place` · `macro` · `char` — plus
`listof …` aus `_collect`. `pattern`, `nt` und `rule` sind reine **Wert**-Tags: kein Slot trägt sie.

---

## 5. Makros als Operative

### 5.1 Definition: Tokenliste + Grammatik-Capture

`_macro … _end` erzeugt einen Wert aus (a) dem **rohen, unausgewerteten** Token-Rumpf und (b) der **aktuellen
Grammatik-Version** (O(1)-Snapshot der persistenten Map). Für einen Rumpf gilt damit *die Grammatik der
Definitionsstelle* — Closure-Semantik, das Analogon zu lexikalischem Scoping, nur über der Grammatik statt über
Variablen. Rümpfe sind voll grammatikbewusst: `=`, Arithmetik, Makro-Aufrufe, alles was die Capture-Version
kennt.

Top-Level und Rumpf parsen nach **einer** Regel (ADR 0108): Unit für Unit, jede unter der Grammatik dieses
Moments. Sie unterscheiden sich nur im Startpunkt — Top-Level ist die aktuelle Grammatik, ein Rumpf beginnt
bei seiner Capture und sieht danach nur die Änderungen seiner eigenen Aktivierung (§5.2). Beide entfalten sich
damit Zeile für Zeile.

Genauer captured: ein **Literal** — ein inline `_macro … _end` als Operand — friert die Grammatik ein, unter
der sein Quelltext *geparst* wurde (es entsteht genau einmal, memoisiert, seine Stelle läuft aber beliebig
oft). Eine **ausgeführte Definition** (`M = _macro … _end`) friert die Grammatik ein, die gilt, *wenn sie
läuft* — jede Ausführung erzeugt einen neuen Wert. Kurz: ein inline Makro-Literal friert lexikalisch, eine
ausgeführte Makro-Definition dynamisch.

### 5.2 Rumpf-Parse: Unit für Unit, gecacht

Ein Rumpf parst **während er läuft**, eine Unit nach der anderen (ADR 0108; Unit-Grenze wie Top-Level, §1.3a).
Unit *n* sieht die Capture plus jede Grammatik-Änderung, die seit Beginn *dieser* Aktivierung vor Unit *n*
geschah — durch den Rumpf selbst oder durch alles, was er gerufen hat. Eine Regel, die anderswo nach der
Capture installiert wurde, bleibt für die ganze Aktivierung unsichtbar. Ein `define` im Rumpf ist also ab der
nächsten Zeile rufbar, und ein Parse-Fehler in Unit *n* meldet sich, nachdem die Units davor gelaufen sind.

Gecacht wird pro Makro-Wert und Position (ADR 0112) — die **Wert-Identität**, nicht der Name, denn Namen sind
umbindbar. In den Cache kommt nur, was ohne eigene Änderung geparst wurde: ein Rumpf, der die Grammatik nie
ändert, parst einmal und läuft danach auf dem Cache. Units nach einer Änderung parsen bei jeder Aktivierung
neu; nimmt `_deactivate` die Änderung zurück, bedient der Cache die folgenden Units wieder. Weil die Capture im Wert
eingefroren ist, invalidiert der Cache **nie**.

### 5.3 Aktivierung

Aktivierung (durch `_exec <key>` oder als Regel-Reduktion in §4.2) heißt:

```
push Frame { body-parse, env, result=nil }
führe die Units des Rumpfs der Reihe nach aus (rekursiv: kann parsen, definieren, aktivieren)
pop; Rückgabewert = Result-Register
```

Eine Regel, deren Rumpf ein **Native** ist, reduziert ohne Aktivierung (ADR 0157): ihre Slots binden wie bei
jeder Regel, dann läuft das Native auf den Slot-Werten — kein Frame, kein Namensraum, kein Tiefenzähler. Ein
Native ausserhalb eines Regelrumpfs ist ein RunError.

Die Umgebung `env` hängt davon ab, **wie** das Makro läuft:

| Aktivierung | `env` des neuen Frames |
| --- | --- |
| als Regel-Rumpf | der Slot-Namensraum der Aktivierung vor der Umgebung des Aufrufers |
| `_exec`/Schleifen-Rumpf eines Makros mit Aufrufstelle | die Umgebung dieser Stelle |
| dasselbe ohne Aufrufstelle | die Umgebung des Aufrufers (dynamisch) |
| `_eval` eines Strings | leer — ein verschachteltes Top-Level (§6.5) |

Ist das Makro `_scope`-markiert, kommt obendrauf ein frischer Scope für seine `_local`s.

Eine **Aufrufstelle** bekommt ein Makro, wenn es über einen Slot gebunden wird, der nicht roh ist
(§3.4b/c, ADR 0164): die Umgebung des Aufrufers in diesem Moment. Ein Makro behält seine erste Stelle, auch wenn es
weitergereicht wird; `_store`, `_local` und `_rule` vergessen sie (ADR 0104). Ein gespeichertes Makro ist
damit ein benannter Helfer, der in der Aktivierung läuft, die ihn ruft, und ein Regel-Rumpf läuft in seiner
eigenen.

Der Frame trägt **keinen Instruction Pointer und keine Labeltabelle** — der Rumpf ist eine Sequenz, es gibt
nichts anzuspringen. Was vom Frame-Stack bleibt, ist das Tiefenlimit und die Identitätskette, die eine
Laufzeit-Fehlermeldung als Kontext nennt (`in macro#1 (Zeile 197) <- macro#2 <- top-level`).

- `_exec` ist damit **Call, kein Splice**.
- Slot-Binding macht die Regel-Reduktion (§4.2) *vor* dem Push; `_exec` bindet nichts (Aufrufer setzt Slots
  selbst).
- **Rekursion** funktioniert wie bei jeder interpretierten Funktion: ein Regel-Rumpf sieht seine Regel
  (§3.2), ein gespeichertes Makro ruft sich per `_exec` über seinen Key; divergiert nur ohne
  Abbruchbedingung.
- Makro-ruft-Makro ist der Normalfall.

### 5.4 Namensräume

Zwei Arten Namensraum (ADR 0101/0105): der **Slot-Namensraum** einer Regel-Aktivierung hält ihre Slots, ein
**Scope** hält die `_local`s eines `_scope`-Makros. Beide verfallen mit ihrem Lauf; nach einer Regel steht
keiner ihrer Slots im Dict.

- **Lesen und Schreiben** lösen von innen nach aussen auf: der innerste Namensraum, der den Key hält, sonst das
  Dict. Ein nicht deklarierter Write landet also im Dict — oder in einem äusseren Local gleichen Namens.
- **`_local K v`** deklariert `K` im innersten *Scope* (Slot-Namensräume überspringt es) und liefert `v`. `v`
  wird vorher gelesen (ADR 0090): `_local X _add X 1` liest das äussere `X`. Ohne offenen Scope schreibt
  `_local` ins Dict. Ein Ziel per `_get` geht wie bei `_store`.
- **`_scope M`** liefert eine Kopie von `M`, die bei jeder Aktivierung — als Regel-Rumpf, an ihrer Stelle oder
  per `_exec` — einen frischen Scope öffnet. Die Kopie teilt Identität und Rumpf-Parse mit `M`.

Die Auflösung ist **dynamisch**, nicht lexikalisch: ein gespeicherter Helfer sieht die Namensräume dessen, der
ihn ruft. Hygiene über Slot-Namen gibt es damit, über berechnete Keys nicht: ein berechneter Key, der wie ein
Slot einer laufenden Regel heisst, trifft diesen Slot (akzeptierte Grenze, ADR 0101). ProScript stellt Slots,
die einen vom Aufrufer genannten Key schreiben, deshalb ein `_` voran (`docs/proscript.md`).

---

## 6. Kontrollfluss

### 6.1 Wiederholen, verzweigen, vergleichen

Der gesamte Kontrollfluss ruht auf drei Kern-Instruktionen fester Arität, jede mit genau einer Aufgabe
(ADR 0155):

```
_while <key> <makro>                ; wiederhole, solange key != 0
_if    <wert> <makro> <makro|NIL>   ; verzweige: wert != 0 → erstes Makro, sonst zweites
_sign  <zahl>                       ; vergleiche: -1, 0 oder 1
```

Bei `_while` ist die Bedingung ein **Key**, kein Makro: sie wird vor jeder Iteration neu aus dem Dict gelesen —
der Rumpf schreibt sie, das gibt `break` gratis (§6.2). Eine Iteration ist **genau eine Makro-Aktivierung**,
also derselbe Pfad wie `_exec` (Frame-Push/Pop, Tiefenlimit, Ergebnis-Register, §5.3). Die Instruktion selbst
reduziert zu `nil`. Null Iterationen sind der Normalfall, wenn der Key schon beim Eintritt 0 ist.

`_if` nimmt einen **Wert**, keinen Key: wahr ist jede Zahl ungleich 0, ein Nicht-Zahlwert ist ein RunError.
Der gewählte Zweig läuft als eine Aktivierung über denselben Pfad; sein Ergebnis ist das der Instruktion, ein
`NIL`-Zweig ergibt `nil`. `_sign` macht aus jeder Zahl ein Vorzeichen — die Vergleiche der Oberflächenschicht
stehen darauf, und eine eigene Schleife für „solange negativ" braucht der Kern damit nicht. NaN hat kein
Vorzeichen und ist bei `_sign` ein RunError.

Die Polarität ist positiv: `_while` und `_if` lesen wie `while key` und `if wert`, nicht invers. Das spart in
der Oberflächenschicht an jeder Bedingungs-Auswertung eine Negation.

### 6.2 `break` und Rekursion

Im Kern endet eine Schleife, wenn ihr Rumpf den Bedingungs-Key schreibt; eine Bedingung braucht dafür keine
Schleife, ProScripts `if`/`else`, die Bool-Primitive und die short-circuit-Logik (§9) stehen auf `_if`. Ein
Ausstieg mitten aus einem Rumpf ist ein `_throw` an einen umgebenden `_catch` (§6.3). ProScripts `break`
verlässt so die innerste `while`-, `for`- oder `until`-Schleife, `return V` (bare `return`: `NIL`) die
innerste `define`-Funktion über einen `_catching`-Tag pro Aktivierung. Ein Block, den eine andere Funktion
laufen lässt, verlässt seine eigene; ein `return` ohne lebendes Ziel ist ein RunError.

Rekursion mit Abbruchbedingung sitzt in einem Zweig: der rekursive `_exec` steht im ersten Makro eines
`_if`, dessen Wert die Abbruchbedingung trägt.

### 6.3 Nicht-lokaler Ausstieg: `_catch`/`_throw`

Nicht-lokaler Ausstieg ist **ein** dynamischer Mechanismus mit Tags als Werten (ADR 0154):

- **`_catch T M`** aktiviert M wie `_exec` und liefert sein Ergebnis. Wickelt ein `_throw T' V` mit `T'` gleich
  `T` bis zu ihm ab, liefert es stattdessen V. Der innerste passende `_catch` gewinnt.
- **`_throw T V`** wickelt bis zum innersten `_catch` mit gleichem Tag ab und poppt jeden Frame, den es
  verlässt; deren Scopes schliessen (ADR 0163), Dict-Schreibungen und `_activate` bleiben. Ohne passenden
  `_catch` ist es ein RunError an der Wurfstelle.
- **`_catching K M`** liefert M als fangendes Makro: jede Aktivierung öffnet einen frischen Scope, deklariert
  darin K mit einem frischen Tag (`"catch#1"`, `"catch#2"`, …) und fängt einen Wurf an genau diesen Tag als
  ihr Ergebnis. Darauf stehen ProScripts `return` und `break` (§6.2).
- **Tag-Gleichheit:** Zahlen und Zeichen nach Wert, Strings und Listen elementweise, `NIL` gleich `NIL`, ein
  Key nach Key und Pfad, ein Makro nach Body-Id, eine Regel nach Identität, Pattern und NT physisch. Werte
  verschiedener Sorten sind nie gleich.

**Kernfehler sind Würfe.** Jeder Fehler der vier Klassen, das Tiefenlimit eingeschlossen, wird als
`[KIND, MESSAGE, WHERE]` an `ERROR` geworfen: drei Strings, KIND einer von `"RunError"`, `"ParseError"`,
`"BuildError"`, `"LexError"`, MESSAGE die blanke Meldung, WHERE `" (line N in SRC)"`, bei einem RunError
gefolgt von der Frame-Kette. N und SRC sind die laufende Unit des innersten Frame 0 — die Zeile des
Benutzers, auch wenn der Fehler aus einem Regelrumpf kommt; ein ParseError an einem bekannten Token nimmt
dessen Zeile. Ein Wurf an `ERROR`, den niemand fängt, beendet den Lauf über den **Fallback-Drucker**: ein
solches Tripel druckt als `KIND: MESSAGE WHERE`, jeder andere Wert als `RunError: uncaught throw to ERROR:
<wert>`. Nach einem gefangenen Fehler läuft das Programm am fangenden Frame weiter.

Was es nicht gibt, ist ein **Sprung**: kein Instruction Pointer, keine Labeltabelle. Ein Wurf verlässt
Frames nur nach oben und erreicht keine Unit ein zweites Mal — die Unit-Folge bleibt nicht adressierbar, und
die Segmentierung bleibt lazy und grammatikabhängig: Units werden einzeln gezogen, jede erst dann begrenzt,
wenn die vorige fertig ausgewertet ist — vom Parser, mit der Grammatik, die dann gilt (§1.3a).

### 6.4 Top-Level-Kontrollfluss

Das Top-Level ist selbst ein Frame; seine Unit-Folge wächst mit dem Lesen und wird **in Lesereihenfolge genau
einmal** abgearbeitet. Jede Unit parst mit der Grammatik, die zu ihrem Zeitpunkt gilt (§5.1) — Unit *i* kann
also die Regel installieren, die Unit *i+1* braucht. Da keine Unit erneut erreicht wird, gibt es weder eine
Re-Parse-Situation noch einen Unit-Cache.

### 6.5 `_exec` aktiviert, `_eval` treibt Text

Jede Op hat einen Zweck (ADR 0158):

- **`_exec M`** aktiviert ein Makro: Frame pushen, Rumpf laufen lassen, Ergebnis-Register zurückgeben (§5.3);
  der Rumpf parst ab seiner Capture (§5.2). `nil` ist ein No-op, damit ein Regel-Makro einen optionalen
  Sub-Slot bedingungslos `_exec`en kann; jeder andere Wert ist ein RunError.
- **`_eval TEXT NAME`** treibt TEXT als **verschachtelten Top-Level**: tokenisiert und wie §6.4 getrieben,
  Unit für Unit parsen-dann-auswerten, Ergebnis ist das Result-Register des Stroms. Kein Frame-Rumpf, keine
  Capture, **keine Namensräume**: der Text sieht nur das Dict, auch aus einer Regel heraus, und was er
  schreibt, landet im Dict. NAME ist ein Pfad wie bei `_read`: er benennt den Strom, und relative Pfade darin
  lösen gegen sein Verzeichnis.
- **`_read P`** liefert den Text der Datei und schreibt nichts.

`import` (§9) ist damit `_eval (_read P) P`: eine Datei hat keine Capture, ihr Text parst unter der
Grammatik, die beim Treiben gilt, und sieht ihre eigenen Regeln ab der nächsten Unit. Dict, Grammatik und
Body-Id-Zähler sind **geteilt, nicht gestapelt**: was die getriebene Quelle installiert, gilt auch für die
folgenden Units des aufrufenden Stroms — und es gibt **keine Idempotenz**: zweimal getrieben ist zweimal
ausgeführt.

**Fehler behalten ihre Position.** Jedes Token trägt neben seiner Zeile eine Quellenbezeichnung — den NAME
seines Stroms —, die die Fehlerformatierung mit ausgibt. Sie sitzt am Token, nicht am Strom, damit ein lazy
geparster Makro-Rumpf sie überlebt — dasselbe Argument, das die Spans ans Token gelegt hat (§1.3).

---

## 7. Formaler Status

### 7.1 Grammatik-Klassifikation

Eine einzelne Regel ist eine CF-Produktion; eine eingefrorene Version eine (per Pratt deterministisch
disambiguierte) CFG; das Gesamtsystem eine adaptive Grammatik. Der Parse bleibt **rein syntaktisch** — nackte
Identifier werden zu Places ohne Dict-Lookup (§4.4), Typen sind Bind-Guards, Regel-Makros sind zur
beim Regel-Bau gecaptured (§3.2). Also: Parse-Erfolg hängt pro Version *nicht* am Laufzeit-Dict; nur
*welche* Version gilt, ist Laufzeiteffekt.

### 7.2 Wand-Trivialität

Wand 1998 (*The Theory of Fexprs is Trivial*): sind unausgewertete Operanden first-class beobachtbar, ist die
einzige allgemein korrekte Programmäquivalenz die syntaktische Identität — **es gibt im Allgemeinen keine
gültigen statischen Optimierungen**. Das ist der Preis der Selbstentfaltung, explizit akzeptiert: der
Interpreter setzt Korrektheit vor Geschwindigkeit und transformiert Code nie statisch.

---

## 8. Komplexität

*n* = Programmtokens, *T* = ausgeführte Core-Operationen (per Turing-Vollständigkeit unabhängig von *n*),
*m* = Rumpflänge, *r* = Regelanzahl, *k* = Unit-Länge.

| Komponente | naiv | mit Cache |
|---|---|---|
| Tokenisierung | O(n), einmalig | — |
| Parse pro Unit (Pratt, head-indiziert) | O(k) | Top-Level: O(1) bei stabiler Grammatik-Version |
| Makro-Aktivierung | O(m) Re-Parse | O(1) amortisiert (Cache invalidiert nie, §5.2); Units nach einer eigenen Grammatik-Änderung O(k) je Aktivierung |
| Regel-Lookup / Grammatik-Snapshot | O(log r) / O(1) | — |
| Frame-Push/Pop | O(1) | — |

Gesamt **O(n + Σ Erstparses + T)** mit konstantem Overhead pro Schritt; ohne Caching Degradation zu
O(n + T·m). Speicher: O(n + Stacktiefe + |D| + Parse-Caches); Grammatik-Versionen sind per Struktur-Sharing
fast gratis. Die Selbstentfaltung kostet also weder Berechenbarkeit noch Asymptotik, sondern statische
Optimierbarkeit (§7.2) und die strikte Parse-/Laufzeit-Phasentrennung.

---

## 9. ProScript

ProScript ist der Bootstrap: das erste Protos-Programm, das aus dem Kern die Oberflächensprache aufspannt —
Zuweisung, Arithmetik, Vergleich, `if`/`while`/`for`, Blöcke mit `local`, Funktionen, Listen- und
String-Literale, Kommentare, `import`. Es
liegt als `examples/proscript.prs` bei den Beispielprogrammen und ist **kein Interpreterbestandteil**: ein
Programm lädt es selbst (`_eval _read …`, §1.4), der Interpreter kennt keinen Schalter dafür, und der REPL
startet bar — nur Kern.

Jede „Syntax" ist eine `_rule`-Regel über den Kern-Mechanismen dieses Papiers: `if`/`while` sind
Regeln über `_if`/`_while` (§6.1), nicht Kern-Konstrukte; `struct`-Felder sind Regeln Name → Index; Iteration ist
eine Zählschleife über den Sequenz-Ops. Der Kern liefert das komponierbare
Primitiv, die Oberflächenschicht den Komfort.

Ein `{ … }` ist ein `_scope`-Makro, `local x = v` deklariert darin — eine Regel
(`"local" place _NAME _opt "=" _VALUE _end`), die `v` vor dem Deklarieren auswertet: `local X = X + 1` liest
das äussere `X`, ein nacktes `local x` deklariert `NIL` (ADR 0102/0126).

Jeder **Writer** — `=`, die acht Verbundzuweisungen, `++`/`--` als Prä- und Postfix, `local`, `delete` und die
Schleifenvariable von `for` — bindet sein Ziel als `place`, der Getter `a[i]` seinen Lead als `raw` (ADR 0128).
`=` schreibt damit durch den Place des Getters, ein eigener Setter existiert nicht. `=` bindet bei 10, eine
Zuweisung in `print` braucht also Klammern: `print (d[0] = 5)`. `_typeof`-Id 1 heisst in ProScript `_T_PLACE`.

`ebnf.prs` bietet `|` für Alternativen in einer Sequenz, einer Gruppe `( )`, einer Option `[ ]` und einer
Wiederholung `{ }` (ADR 0127); eine Sequenz bindet enger als `|`, Wiederholungen nesten, und `|` ist innerhalb
`ebnf … end` reserviert. Seine Slot-Sorten heissen `place X` und `raw X`. `ebnf … end` ist die Regel
`ebnf _collect _bindin _EB_G _EB_SRC end` (ADR 0146): der Inhalt parst nur unter EBNFs eigener Grammatik
`_EB_G`, kein Host-Operator faltet darin, und `ebnf` schachtelt in sich selbst. Terminal-Strings, Klammern
und `|` sind lexikalische Regeln von `_EB_G`, `"x"` und `" x "` gelten also gleich, mit oder ohne ProScript.

Eine **Funktion** ist eine Regel
(ADR 0103/0106): `define <Pattern> = { <Rumpf> }` installiert eine nud im Kopf `run`, deren Parameter (Wörter
mit Grossbuchstabe vorn) ihre Slots sind und deren übrige Wörter Terminals; gerufen wird mit
`run <Pattern-Instanz>`, etwa `run 3 max 7`. `define` baut die Regel direkt auf dem Rumpf-Block, aktiviert
sie und liefert sie; einen Dict-Key legt es nicht an. Der Rumpf sieht die Grammatik der `define`-Zeile plus die eigene
Regel (§3.2) und darf sich damit selbst rufen. Gegenseitige Rekursion läuft über gespeicherte Blöcke
(`A_M = { … run B_M … }`), denn `run KEY` liest den Key erst beim Aufruf.

Ein `define` im Rumpf einer Funktion installiert eine **lokale Hilfsfunktion**: die folgenden Units rufen sie
(§5.2), sie darf rekursieren, und `_deactivate` auf der gelieferten Regel nimmt sie zurück. Das Aufräumen ist
Handarbeit (§3.1) — ein RunError davor lässt die Regel stehen. Rekursiert die äussere Funktion, überschattet
jede Ebene ihren Helfer, und jedes `_deactivate` entfernt nur die Regel der eigenen Ebene. `rule … run …`
aktiviert seine Regel und trägt sie in `PROSCRIPT_RULES` ein; `UNLOAD_PROSCRIPT` deaktiviert genau diese
Liste, mit `define` gebaute Funktionen bleiben.

`define` zerlegt sein Pattern so, wie ein Aufruf gechunkt wird (ADR 0135): an Whitespace und unter
ProScripts eigenen Zeichengruppen, über `_match` mit einer nie aktiven Token-Regel. `define X plus(Y) = …` und `define a<b = …` sind damit
rufbar; ein an Satzzeichen geklebter Parameter wird Terminal, Slot, Terminal.

Nach `ebnf.prs` lädt ProScript **`regex.prs`** (ADR 0140): `regex <ausdruck> end` liefert einen Pattern-Wert
für `_lexrule`/`_lexsplit` — und für `_rule`, wo kein Zeichen-Element vorkommt. Die Notation:

- Whitespace ist bedeutungslos, ein Leerzeichen heisst `\ ` oder `\s`.
- `c` ist das Zeichen selbst, `\c` auch, ausser `\n` `\t` `\r` (das Steuerzeichen) und `\d` `\w` `\s`.
- `[…]` ist `_chars`, `[^…]` ist `_notchars`, mit `a-z`-Bereichen und Escapes; `.` ist jedes
  Nicht-Whitespace-Zeichen.
- `X?` `X*` `X+` quantifizieren das vorige Element; `( … )` gruppiert, `A|B` ist ein `_alt` in
  Quellreihenfolge.
- `(?<NAME> …)` ist `_cap NAME …`, `{NAME}` spliced das unter NAME gespeicherte Pattern.
- `(?~P)` ist `_till P` („alles vor dem ersten P"), `^` ist `BOL`, `$` ist `EOL`; die Zeichen selbst heissen
  ausserhalb einer Klasse `\^` und `\$`.

Wie `ebnf … end` ist `regex … end` ein `_collect _bindin`-Slot unter der eigenen Grammatik `_RX_G`; eine Gruppe
`( … )` ist eine Regel und darf Zeilen überspannen (ADR 0147). Die Grenzen sind die von `ebnf … end`: das Wort
`end` kommt darin nicht vor, und `regex.prs` muss vor jeder Zeichengruppe gelesen sein.

ProScript deklariert danach seine **Zeichengruppen** (ADR 0121, 0134) als `_lexsplit`-Regeln:
`+-*/=%&|<>!^~` als Lauf, `"'.()[]{},;:` als Einzelzeichen. Strings und Terminals sind ungepolstert
geschrieben (`"rule"`, `""`), und `UNLOAD_PROSCRIPT` nimmt die Gruppen mit den Regeln zurück. Für eigene
Gruppen bietet ProScript `tokengroup S` und `tokensingle S`, die ihre Regel aktivieren und liefern. Ein
Programm, das ProScripts Gruppen nicht will, überschattet sie mit einer jüngeren — oder liest seinen Abschnitt
unter eigener Grammatik: `brainfck.prs` schreibt `bf … end`, einen `_collect _bindin`-Slot, dessen `BF_G`
einen Einzelzeichen-Split, eine Kommentarregel und reine `_rule`-Werte hält, und der Host ist nach dem Block
unverändert (ADR 0150).

ProScripts **Strings, chars und Kommentare** sind lexikalische Regeln (§3.4a, ADR 0144): `"…"` und `'…'`
lesen den exakten Text bis zum ersten Schluss-Delimiter, `// … EOL` und `/* … */` sind Trivia. Für eigene
Delimiter bietet ProScript `comment O C` (→ `_lexskip _pattern O _till C C _end`) und `quote O C`
(→ `_lexrule _pattern O _cap TEXT _till C C _end _macro TEXT _end`), die ihre Regel aktivieren und liefern;
`EOL` als C funktioniert über den Anker. Wie `tokengroup`/`tokensingle` tragen sie sich nicht in
`PROSCRIPT_RULES` ein, `UNLOAD_PROSCRIPT` lässt sie stehen.

ProScript importiert **`numbers.prs`**: eine `_lexrule`, in `regex … end` geschrieben, mit drei Zweigen —
hex `0x`, binär `0b` und dezimal mit optionalem Bruch und Exponent, jeweils mit `_`-Trennern — und einer
Aktion, die die Captures faltet. `3.14`, `1e-5`, `10e6`, `0xFF`, `0b1010` und `1_000` lesen sich als Zahlen.
Ein Wort, das keine gültige Zahl ist (`2nd`, `1O`), und ein überlaufender int bleiben Wörter. Eine
Float-Mantisse ist bis `max_int` exakt, weitere Ziffern werden abgeschnitten, nicht gerundet.
`toint`/`tofloat` lesen über dieselbe Regel (`_match`) einen String mit optionalem Vorzeichen und
umgebendem Whitespace (`toint "-42"`, `tofloat " 1.5 "`); ist er keine Zahl, ist das ein RunError. `<<`/`>>` sind die Shifts (`_lshift`/`_rshift`), bei Präzedenz 73, eins über `&`.

Die vollständige, geführte Referenz — jede Schicht in Quellreihenfolge, mit der Begründung, die die Quelle
selbst nicht tragen kann — steht in **`docs/proscript.md`**.

---

## 10. Interpreter — Strukturvorgaben

Tragende Strukturen der from-scratch-OCaml-Implementierung (Modul-Karte: `docs/architecture.md`):

- **Grammatik**: persistente Map (OCaml `Map`), Versionen als Werte, Snapshot in Makro-Werten.
- **Frames**: expliziter Stack `{body_id; body; env; result}` — ohne `ip` und ohne Labeltabelle; `env` ist die
  Liste der Namensräume (§5.4), `body` ein Unit-Cursor mit eigener Grammatik (§5.2). Top-Level ist Frame 0,
  dessen Cursor die aktuelle Grammatik liest, mit leerer Umgebung.
- **Parse-Cache**: `(Makro-Wert-Identität, Position) → Unit` (Version steckt im Wert), nur für Units ohne
  eigene Änderung. Einen Top-Level-Cache gibt es nicht — ohne Rückwärtssprünge wird keine Unit zweimal erreicht.
- **Werte-ADT**: `Macro of tok array * grammar_version`, dazu `VSeq of ttag * seq` (element-typisiert) und
  das Native, ein `prim`-Record je Op (Operanden-Sorten und eine OCaml-Funktion über Werten).
- **Kernschicht**: der Interpreter belegt das Dict mit den `__NAME__`-Werten vor und treibt dann
  `kernel/prelude.prs`, bevor ein Programm läuft (§1.4).

Erschöpfendes ADT-Matching ist das tragende Argument für OCaml: die Element×Rolle×Typ-Kombinatorik durch Frames
und Meta-Schicht macht fehlende Kombinationen zu Compile-Fehlern statt Laufzeitüberraschungen.
