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
(ADR 0129). Insbesondere ist **Literalsyntax eine Grammatikfrage**: `"…"` kommt über das Pattern-Element
`_quote` (§3.4a), nicht über den Lexer — `"` steht in keiner Zeile des Tokenizers. Dasselbe gilt für den
**Kommentar**: `//` ist ein Terminal wie jedes andere, und ein Zeilenkommentar ist die Regel
`_quote _word // _bind C EOL _end` (ProScript, §9).

**Lexikalische Regeln** (ADR 0129, 0132). Ein Programm installiert sie mit `_lexrule` oder `_lexsplit`
(§3.4d); ihr Pattern ist ein reguläres über Zeichen. An jeder Token-Start-Position konkurrieren:

- der **Default-Chunk** — der Lauf aus Nicht-Whitespace bis zur ersten *beanspruchten* Position;
- jede `_lexrule` und jede `_lexsplit`, deren Pattern hier matcht.

Der **längste Match gewinnt**, bei Gleichstand die jüngste Regel; der Default-Chunk zählt als ältester
Kandidat. Eine `_lexsplit` **beansprucht** zusätzlich jede Position, an der sie matcht: dort endet der
Default-Lauf, und keine ältere Regel darf diese Position überdecken. Eine `_lexrule` konkurriert nur am
Token-Start. Darum spaltet ProScripts Operator-Lauf (`_lexsplit`) `abc+d` in drei Tokens, während die
Zahlenregel (`_lexrule`) `x3`, `2nd` und `3abc` nicht anrührt — der Default-Lauf ist dort länger als ihr
Match. Und unter brainfcks jüngerem Einzelzeichen-Split bleibt `++` zwei Tokens `+` `+`: die jüngere
Beanspruchung gewinnt gegen den älteren Lauf. Eine Regel ist eine Grammatik-Regel (§3.1): sie erzeugt
Version *v+1*, liefert ihren Regelwert, und `_unrule` nimmt sie zurück. Mit ProScripts Regeln (§9) liest sich
`f(x)`, `ARR[CUR] = 1` oder `3.14` ohne Leerzeichen.

**Whitespace nur explizit** (ADR 0130). `_notchars` matcht nie Whitespace; ein Pattern überquert ihn nur
über ein `_chars`, das ein Whitespace-Zeichen ausdrücklich nennt. Der `raw` eines Tokens darf dann
Whitespace enthalten, ein Zeilenumbruch darin zählt die Zeilen der folgenden Tokens weiter, und nur ein
Umbruch *zwischen* Tokens ist ein `TNL`. Der `sep` eines Tokens bleibt reiner Whitespace.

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

**Jedes Token trägt seinen Quelltext**: seinen exakten Rohtext, den Whitespace-Lauf unmittelbar davor, seine
Zeile und eine Quellenbezeichnung. Ohne den Rohtext wäre `_quote` unmöglich — der Tokenizer vernichtet
Whitespace, bevor irgendeine Grammatik existiert, `" a  b "` und `" a b "` wären für immer ununterscheidbar.
Bewusst am Token statt als Offset in eine Quellentabelle: der REPL tokenisiert pro Eingabe und Makro-Rümpfe
werden erst beim Laufen geparst (§5.2) — ein Offset zeigte dann in einen weggeworfenen String. Am
Token übersteht die Information jedes Herausschneiden eines Rumpfs; Fehlerpositionen überleben die
Tokenisierung.

Die **gesamte** Quelle wird vorab tokenisiert, unter den lexikalischen Regeln, die beim Lesen gelten. Ändert
eine Unit sie, wird der **ungelesene Rest** jedes getriebenen Quelltexts auf dem Stack neu gechunkt (ADR
0118); was schon gelesen ist, auch ein erfasster Makro-Rumpf, behält sein Chunking. Ein `_exec`-getriebener
String und jede REPL-Eingabe werden unter den Regeln tokenisiert, die gelten, wenn sie gelesen werden. Die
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
immer schon ein Terminal. Und es ist **konstruktiv** kollisionsfrei statt per Konvention: Chunking trennt
an Whitespace, also kann kein Chunk je einen Newline enthalten. Das **Eingabeende** zählt als Zeilenende:
ein Pattern-Terminal `EOL` und ein mit `EOL` geschlossener Quote passen auch dort, ohne etwas zu
konsumieren — ein Zeilenkommentar in der letzten Zeile (und jede REPL-Eingabe) braucht keinen Umbruch dahinter.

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
Und eine Kommentarregel endet eine Unit nicht, weil `/*` ein besonderes Token wäre, sondern weil sie
`_unit`-markiert ist.

Und was keiner davon brauchen kann, bleibt **liegen**: ein konsumierter Umbruch nähme die Grenze demjenigen
weg, dem sie gehört.

**`_unit` markiert eine Regel als Statement** (ADR 0082): sie beendet eine Unit *und* darf eine beginnen.
Die zweite Hälfte ist die Unit-Level-Policy — eine Restposition nach einem fertigen Parse ist genau dann
legal, wenn dort eine markierte Nud-Regel eröffnet. Deshalb darf ein Kommentar ohne Trenner hinter einem
Statement stehen, während `print X Y` weiterhin ein Fehler ist statt still in zwei Units zu zerfallen.
Die erste Hälfte ist wörtlich zu nehmen (ADR 0086): eine markierte Regel betritt den Led-Loop nicht. Ein
Statement ist weder Fortsetzung noch Operand — sonst hielte die Marke nur, solange zufällig kein Operator
folgt, und ein fertiges Statement würde in die nächste Rechnung gefaltet. Das macht keine Restposition legal,
die es nicht ohnehin wäre: hinter einem markierten Statement muss wieder eine markierte Regel eröffnen, sonst
ist es ein Trailing-Token.

`_unit` ist ein Wrapper um den Pattern-*Wert*, kein Kopf-Schlüsselwort: `right` und „unit-level" sind
orthogonal, und als Wrapper komponiert es mit `_pattern` genau wie mit `_quote`.

**Body-Ebene ist strukturell** (ADR 0085). „Über dieser Unit ist nichts offen" ist keine Näherung mehr:
ein Rumpf parst Unit für Unit mit `Parse.parse_unit`, demselben Leser wie Frame 0 (§5.2), und in einer
solchen Unit hat der Umbruch nichts über sich — er schliesst also, genau wie auf Top-Level. Die Frage
„welches Terminal erwartet eine umschliessende Regel" (das `_opt`-Gate) und die Frage „ist etwas offen"
(der EOL-Default) laufen dafür über zwei getrennte Grössen. Frame 0 und ein Blockrumpf segmentieren also
buchstäblich nach einer Regel; wo der Block *endet*, entscheidet dagegen keine Unit, sondern die
Token-Bilanz seines Slots (§3.4c).

### 1.4 Kern-Instruktionen

```
Dict
_store  <place> <any>               place = wert; ein Pfad schreibt durch bis zum Key zurück
_del    <key>                       löscht key

Namensraum (§5.4)
_local  <key> <any>                 key im innersten Scope deklarieren, mit wert
_scope  <makro>                     Kopie des Makros, die pro Lauf einen frischen Scope öffnet

Arithmetik (reduzierend, ergeben <value>)
_add _sub _mul _div _mod _and _or _xor _lshift _rshift   (_rshift arithmetisch; Shift-Weite 0..62, sonst RunError)

Sequenz (§2, wertliefernd wie Arithmetik)
_len    <seq>                       Länge; auf einem Skalar 1
_nth    <seq> <i>                   Element i; auf einem Place: der um i verlängerte Place
_setnth <seq> <i> <any>             neue Sequenz mit i ersetzt
_append <seq> <any>                 neue Sequenz, ein Element länger

Kontrollfluss (strukturiert, §6)
_whilenot0 <key> <makro>            wiederhole makro solange key != 0
_whileneg  <key> <makro>            wiederhole makro solange key <  0

Aktivierung
_exec  <key>                        Makro: aktivieren (§5.3) · String: als Quelltext treiben (§6.5)

Grammatik (§3.1)
_unrule <regel>                     neue Grammatik-Version ohne diese Regel
_lexmatch <regel> <string>          lexikalische Regel gegen den ganzen String (§3.4d)

IO
_print <any>
_input                               eine Zeile stdin, als String
_read  <key> <pfad>                 ganze Datei unter <pfad> als String nach <key>
_write <key> <pfad>                 String aus <key> in die Datei unter <pfad>
```

**27 Opcodes.** Jeder Key-Zugriff — Lesen, `_store`, `_del` und jeder Op mit Zielkey — löst über die
Namensräume des laufenden Frames auf, bevor er das Dict erreicht (§5.4). Datei-I/O sind zwei Ops auf *ganzen* Dateien, keine Handles und keine Streams: ein Handle
wäre ein neuer Werttyp (oder eine versteckte Tabelle neben Dict und Grammatik) plus vier Ops statt zwei, und
eine Datei *ist* ein String, seit die Sequenz der Aggregattyp ist. Der Preis — keine großen Dateien, kein
zeilenweises Streamen — ist für einen Interpreter, dessen Dict eine Hashtable im Prozess ist, keiner.

`<pfad>` ist ein **Key, der einen String hält**, oder die Operandenform `_word <token>` — nie ein
`"…"`-Literal: Core-Operanden werden als rohe Tokens gelesen, und `"…"` ist eine Grammatikregel (§3.4a); der
Kern weiß nicht, was ein Anführungszeichen ist. Ein relativer Pfad löst gegen das Verzeichnis der **Datei
auf, deren Strom gerade getrieben wird** (ADR 0099): die laufende Quelldatei, ein per `_read` gelesener und
`_exec`-getriebener Text die Datei, aus der er stammt. Eine Bibliothek lädt ihre Nachbarn damit unabhängig
davon, von wo sie gestartet wird. Ohne Datei hinter dem Strom (REPL, ein String ohne Herkunft) gilt das
Arbeitsverzeichnis. Maßgeblich ist der getriebene *Strom*, nicht der Ort eines Makros: ein Makro aus einer
Bibliothek, das im Strom eines Programms läuft, löst gegen dessen Verzeichnis auf.

Genau dafür gibt es `_word`: ein Programm, das seine eigene Sprache lädt, läuft **bevor** irgendeine Grammatik
existiert — es kann also keine Regel benutzen, um einen Pfad zu schreiben. Der Bootstrap ist damit zwei
Zeilen, die nichts außer dem Kern brauchen:

```
_read PRS _word proscript.prs
_exec PRS
```

**Kernbefehle schachteln** (ADR 0071, ersetzt das frühere Verbot). Ein Kern-Op ist ein **Nud im
Pratt-Parser**, und ein Nud wird unabhängig von `min_prec` betreten — `_exec _read PRS _word <pfad>` ist
damit eine gültige Zeile. Das alte Verbot ruhte darauf, dass die *Segmentierung* Aritäten zählte und
Schachtelung sie rekursiv gemacht hätte; diese Buchhaltung gibt es nicht mehr, also fällt auch ihr Preis
weg. `_get`, `_int`, `_float` sind keine „Operandenschlüsselwörter" mehr, sondern gewöhnliche Ops.

Was bleibt, ist die **Weite** eines einzelnen Operanden: er parst als genau ein Nud-Atom (§3,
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
*vollständigen* Ausdruck in derselben Zeile steht, ist ein Trailing-Token, es sei denn dort eröffnet eine
`_unit`-markierte Regel (§1.3a). Ein nachgestelltes `/* … */` ist damit erlaubt, ein zweiter Op nicht.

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
*Effekt-Ops* — `_store` `_local` `_del` `_setnth` `_write` `_print` `_read` — behalten ihr benanntes Ziel und
liefern zusätzlich einen Wert: `_store`/`_local` den gespeicherten Wert, `_del`/`_setnth` den verdrängten **alten** Wert,
`_read`/`_input` den gelesenen Text, `_write` den geschriebenen Inhalt, `_print` den gedruckten Wert. Kein
Effekt-Op liefert mehr `nil`.

Die Klassengrenze ist Oberflächen-, nicht Implementierungssemantik: `_setnth` und `_append` bauen unter
ADR 0037 beide eine frische Sequenz (Structure Sharing, §2), `_setnth` gilt trotzdem als Effekt-Op, weil es
die *benannte* Liste am Zielkey ersetzt — die Oberfläche sieht eine Mutation. `_append` konstruiert dagegen
eine neue, längere Sequenz und schreibt sie nirgendwo hin; wer das Ergebnis behalten will, weist es explizit
zu (`s = _append s v`). `_read` bleibt aus einem eigenen Grund ein Effekt-Op: sein Zielkey ist der Schlüssel,
unter dem `Build.origin` sich merkt, aus welcher Datei der Text stammt (§6.5) — ohne benannten Zielort gäbe es
nichts, worunter dieser Eintrag stehen könnte (ADR 0078).

Weil ein Rechner keinen Zielort mehr kennt, komponieren seine Operanden restlos frei (ADR 0071) — die Grenze,
die den Write-Back einst vor einem geschachtelten Op in der ersten, Target-Position schützte, ist für Rechner
mit ihm gefallen. Sie überlebt an genau einer Stelle: der Zielort eines Effekt-Ops muss ein **Place** sein
(ein Key plus Index-Pfad, §2), kein berechnetes Ergebnis — `_store _add 1 2 v` ist ein RunError, weil ein
Ergebnis keine Zelle benennt. Ein nicht-leerer Pfad schreibt durch jede Ebene und zurück in den Key (der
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

Über eine 2-Counter-Minsky-Maschine: zwei Dict-Keys, `_add`/`_sub`, `_whilenot0`. Eine Zähler-Schleife ist
genau das, was die Konstruktion braucht.

---

## 2. Typsystem

**Jeder Typ ist ein gewöhnlicher Dict-Wert** — speicherbar, zuweisbar, löschbar. `MyMacro = _macro … _end`
ist eine normale Zuweisung; das Makro ist danach über `MyMacro` (oder jeden Key, der es hält) aktivierbar.

**Vorbelegte Schlüssel.** Der Interpreter legt genau fünf an, alle überschreibbar wie jeder andere Wert:
`NIL` (nil), `NIL_KEY` (der Place `NIL` mit leerem Pfad, für einen `_bindplace`-Slot), `EOL` — der String
mit dem Zeilenumbruch, mit dem ein Pattern das Newline-Terminal schreibt (§1.3a, ADR 0081) — sowie
`EMPTY_STRING` und `EMPTY_LIST`, die leere `listof char` und die leere `listof nil`, die der Kern sonst
nicht buchstabieren kann (ADR 0092). Alle fünf sind gewöhnliche Werte an gewöhnlichen Namen, keine
Schlüsselwörter: `_print EOL` druckt einen Umbruch. Eine installierte Regel hält ihr Terminal eingefroren,
ein späteres `EOL = …` ändert also nur danach geschriebene Patterns.

| Typ | Bemerkung |
|---|---|
| `nil` | Default; steht bei `_bind` für „beliebig" — umfasst auch int/float (kein eigener `value`-Typ, ADR 0065) |
| `place` | ein Key plus Index-Pfad; nackte Identifier parsen als Place mit leerem Pfad (§4.4), `_nth` auf einem Place verlängert den Pfad, ohne zu lesen. In Wertposition liest er durch: Deref des Keys, dann Index entlang des Pfads |
| `char` | eigene skalare Wertform neben int und float (ADR 0091): ein Unicode-Skalarwert. Ein `char`-Slot nimmt einen char oder einen int im Skalarbereich, den er zum char macht; als Sequenz-Index zählt sein Codepoint |
| `listof <typ>` | element-typisierte Sequenz, parametrisch und rekursiv: `listof listof nil` ist schreibbar. Bau via `_rep`/`_collect` (§3.4), Konsum via `_len`/`_nth`/`_setnth`/`_append` (§1.4) |
| `string` | kein eigener Typ, sondern **`listof char`**. Dieselben vier Ops; `_nth` liefert einen char, den `_print` als Text ausgibt |
| `macro` | Tokenliste + **Grammatik-Version** (Capture, §5.1) |
| `pattern` | first-class |
| `terminal` / `nonterminal` | first-class |
| `rule` | eine installierte Regel, wie `_rule` sie liefert (§3.1); kein Bind-Schlüsselwort, sie bindet über `_bind` |

`struct` ist **kein** Werttyp: ein Feld ist eine Grammatik-Regel Name → Index über einer Sequenz (§9), kein
Wertkonstruktor.

**Der Element-Typ sitzt am Wert, nicht am Slot.** Eine Angabe, die nur am `_store` hängt, überlebt weder das
Ergebnis-Register noch einen Slot-Bind (§4.2). Konkret gebraucht wird sie bei `_print`, das sonst `[72 105]`
nicht von `"Hi"` unterscheiden könnte, und bei der leeren Sequenz, die sonst typlos wäre.

**Wertsemantik:** `_setnth`/`_append` liefern eine **neue** Sequenz, die Eingabe bleibt unverändert. `a = b`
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
ist — auch wenn dieses Token eine led-Regel hat. So ist `" local " _bindplace VAR " = " _bind VAL` eine Regel,
obwohl `=` auch Zuweisung ist. Die Anker eines Slots sind:

- das Terminal (oder der `_quote`-Öffner) direkt hinter ihm;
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
der Folgezeile bleiben zwei Units.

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

**Jede Regel hat ein Kopf-Terminal** (ADR 0094). Eine nud-Regel beginnt mit einem Terminal oder einem
`_quote` (dessen öffnendes Terminal der Kopf ist), eine led-Regel mit einem Slot und dann einem Terminal.
Ein `_opt`/`_rep`-geführtes Pattern hat keinen Kopf und ist ein BuildError, der sagt, wie das Konstrukt
stattdessen zu schreiben ist: jedes Token als eigene `_unit`-Regel, oder ein Kopf-Terminal vor einem
`_bindbody`.

**Regeln mit gleichem Kopf bilden eine Gruppe** (ADR 0093). Regeln mit demselben Kopf und derselben Rolle
bestehen nebeneinander, solange ihre Patterns sich unterscheiden. Der Parser geht ihre Patterns im
Gleichschritt: was für ihn gleich ist (gleiche Terminale, Slots gleichen Modus), parst er einmal, und wo sie
auseinanderlaufen, entscheidet **ein** Token — ein Terminal vor dem Slot-geführten Rest, dieser vor dem
Pattern-Ende. Das hält die Grammatik LL(1); `if … then { … }` und `if … then { … } else { … }` sind so zwei
Überladungen eines Kopfes.

- **Gleiche Form ist Neudefinition:** die jüngere Regel überschattet die ältere. Sie überschattet ebenso
  jede ältere Regel, von der der Parser sie nicht unterscheiden kann — zwei Slot-geführte Reste, ein
  `_opt`/`_rep` an der Gabelung, ein Terminal, das zwei verschiedene Elemente beginnt, ein geteilter Slot
  mit verschiedener Slot-Präzedenz, unterschiedliche `_unit`-Marken. Nimmt `_unrule` die jüngere zurück,
  gelten die älteren wieder.
- **Eine led-Gruppe faltet mit ihrer höchsten Präzedenz.** Bindet die tatsächlich gewählte Regel lockerer,
  als der Kontext verlangt, ist das ein ParseError, kein stilles Umparsen.

### 3.1 Grammatik als persistente, versionierte Map

Die Grammatik (Rule-Index nud/led) ist eine **persistente Map** — eine unveränderliche Datenstruktur mit
Struktur-Sharing: eine Änderung erzeugt in O(log r) eine neue Version, die den unveränderten Teil mit der
alten teilt; alte Versionen bleiben gültig, ein Snapshot kostet O(1). Jede `_rule`-Installation erzeugt
Version *v+1*, wirksam ab der nächsten Unit. Grammatik-Versionen sind die Cache-Keys von §8.

**Eine Regel ist ein Wert** (ADR 0089). `_rule`/`_ruleright` liefern die installierte Regel, `R = _rule …`
hält sie also fest; der Dump zeigt sie als `rule@v<n> <nud|led> "<kopf>"`. `_unrule R` erzeugt Version
*v+1* ohne genau diese Regel und liefert `nil` — eine Grammatik-Op, kein Dict-Effekt; `_del` bleibt eine
reine Dict-Operation. Eine Regel, die nicht in der aktuellen Grammatik steht, oder ein Wert, der keine Regel
ist, ist ein RunError. Eine Regel ist eine **Syntax-Regel** oder eine **lexikalische Regel** (§1.3, §3.4d);
beide installieren, versionieren und fallen mit `_unrule` gleich.

**Eine Änderung ist global** (ADR 0109, 0112). `_rule`/`_unrule` schreiben die eine Grammatik, und
dieselbe Änderung erreicht jeden Rumpf, der gerade auf dem Stack läuft — den ändernden selbst und alle seine
Aufrufer —, jeweils ab seiner nächsten Unit (§5.2). Eine Entfernung trifft damit auch Aufrufer, die die
Regel in späteren Units noch brauchen. Ein Makro, das nicht läuft, behält seine Capture (§5.1): jede spätere
Aktivierung beginnt wieder bei ihr. Einen Grammatik-Scope gibt es nicht; wer eine Regel nur für eine Weile
will, nimmt sie mit `_unrule` selbst zurück.

**Gruppen erreichen keinen Rumpf-Parse** (ADR 0122). Eine Gruppenänderung trifft nur die lebende Grammatik:
sie steuert keinen Parse, sondern das Chunking des ungelesenen Texts (§1.3), also bleiben die
Rumpf-Captures und ihre Caches gültig.

### 3.2 Regel-Installation captured den Makro-*Wert*

`_rule <prec> <pattern> <macro>` löst das Makro-Argument **zur Installationszeit** auf und legt den Wert in die
Regel (Snapshot, keine Late-Binding-Namensauflösung). Ein späteres Umbinden des Namens ändert installierte
Regeln nicht; wer die Regel ändern will, installiert neu. Hielte die Regel nur den Namen, würde jede
Dict-Mutation potenziell die Grammatik-Semantik ändern — der Parse wäre nicht mehr pro Grammatik-Version
deterministisch (§7.1) und das Caching (§8) bräche.

**Jeder Regel-Rumpf sieht seine eigene Regel** (ADR 0113). Die Regel hält eine private Kopie des Makros,
deren Capture die des Makros **plus die Regel selbst** ist — nicht die aktuelle Grammatik, eine anderswo
später installierte Regel bleibt also unsichtbar. Der Rumpf parst damit Aufrufe der eigenen Regel in jeder
Tiefe, und Rekursion braucht keine Vorabdeklaration. Die Kehrseite: eine ältere Regel desselben Kopfes
erreicht der Rumpf über Oberflächensyntax nicht mehr — dafür nimmt er ein Kern-Op oder ein vor der
Installation definiertes Makro. Ein Rumpf, der den eigenen Kopf versehentlich benutzt, rekursiert bis ans
Tiefenlimit.

`<pattern>` ist entweder `_pattern … _end`, oder — Zucker — direkt ein nackter `_opt`/`_rep`/`_quote`, wenn das
ganze Pattern aus genau diesem einen Element besteht. Ein nackter `_quote` installiert, weil sein öffnendes
Terminal der Head ist; ein nackter `_opt`/`_rep` hat kein Kopf-Terminal (§3) und installiert nicht.

### 3.3 Die Bind-Keyword trägt den Sort (ADR 0065)

Ein Slot-Sort ist eine Eigenschaft **der Regel, nicht des Keys** — er kommt aus der Bind-Keyword an der
Slot-Stelle im Pattern, nicht aus einer globalen Deklaration. Derselbe Key kann in zwei Regeln zwei
verschiedene Sorts tragen.

| Keyword | `slot.typ` | defer | Bemerkung |
| --- | --- | --- | --- |
| `_bind X` | `nil` | nein | Default, ein Deref |
| `_bindplace X` | `place` | nein | bindet einen Place ungelesen (lvalue, §4.4) |
| `_bindmacro X` | `macro` | nein | Deref plus Tag-Check |
| `_bindchar X` | `char` | nein | wertartig; `coerce` nimmt einen char, ein int im Skalarbereich wird zum char |
| `_binddefer X` | `macro` | ja | geparst, aber unausgewertet (§3.4b) |
| `_bindbody X` | `macro` | ja | Folge von Units, Ausdehnung per Token-Bilanz (§3.4c) |
| `_bindraw X` | `nil` | nein | liest wie `_bind`, bindet aber ohne Koerzierung: ein nacktes Wort kommt als sein Place an, ein Wert als er selbst |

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
  `PTerm`, ein `NT` wird `PSlot`, ein `Pat` spliced. `_pattern " foo " _end` installiert damit eine Regel mit
  Head `"foo"`, weil die installierte `"`-Regel einen String liefert wie jeder andere Wertproduzent.

### 3.4 Sub-Patterns (`_opt`/`_rep`/`_alt`/`_collect`)

**Ein Pattern-Wert für beide Schichten** (ADR 0136). `_pattern`, `_opt`, `_rep`, `_alt`, `_quote`, `_cap`,
`_notword`, `_chars` und `_notchars` liefern alle einen Pattern-Wert (`_typeof` 3); ein Pattern oder eine Liste
von Patterns spliced in jedes andere. Erst die Installation entscheidet die Schicht: `_rule`/`_ruleright`
übersetzen es in Parser-Elemente, `_lexrule`/`_lexsplit` in lexikalische (§3.4d), und jede lehnt mit einem
`BuildError` ab, was ihre Schicht nicht kennt — `_chars`/`_notchars` unter `_rule`; ein Slot, `_quote`,
`_notword` oder eine `_unit`-Marke unter `_lexrule`/`_lexsplit`. Auch jede FOLLOW-, Gate-, `_rep`- und
`_alt`-Prüfung unten läuft bei der Installation; schichtneutrale Fehler meldet schon der Builder.

Drei Sub-Pattern-Konstrukte, `_end`-geschlossen analog `_pattern … _end` (nicht `[ … ]` — das hielte `[`/`]`
als Oberflächen-Terminals nicht frei). Ihr Gate ist das **FOLLOW** (`Grammar.follow_of`, ADR 0066/0127), eine
*Menge* von Terminals. Hinter einem Sub-Pattern enthält sie:

- ein folgendes Terminal oder einen `_quote`-Öffner;
- die Zweig-Leads eines folgenden `_alt`, plus das FOLLOW hinter ihm, wenn es einen leeren Zweig hat;
- durch einen `_rep` hindurch: seine Leads (wenn terminal-geführt) plus was dem `_rep` folgt;
- am Pattern-Ende: das FOLLOW der einschließenden Regel/Slot-Stelle; fehlt es (Unit-Ende), heißt das Gate
  schlicht "Unit nicht erschöpft".

Ein Slot, ein slot-geführtes `_alt` oder ein `_opt` an dieser Stelle machen das FOLLOW unentscheidbar — ein
`BuildError` bei Regel-Installation. Das FOLLOW vererbt sich über die Slot-Grenze aus der einschließenden Regel.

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
  `_opt`/`_rep`/`_alt`/`_quote` geführter Zweig sind ein `BuildError`, ein `_bindbody` im `_alt` auch.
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
  Bind-Keyword bestimmt (0 Iterationen → leere Sequenz). `_collect` komponiert mit den Bind-Keywords aus §3.3
  und **nestet**: `_collect _collect _bind X` sammelt eine `listof listof nil` — nur das äußerste `_collect`
  markiert den Slot als Rep-Collect-Slot, jedes weitere fügt eine Sequenz-Ebene zum Element-Sort hinzu. Davon
  zu unterscheiden ist der **ungezwungene** Fall: ein einfaches `_collect _bind X` sammelt `listof nil`, und
  `nil` heißt *unbeschränkt* — ein Element darf selbst eine Sequenz sein. Eine Listen-Regel nestet damit in
  sich selbst (`[ 1 , [ 2 , 3 ] , 4 ]` hat Länge 3), ohne dass Rang irgendwo deklariert würde (ADR 0070) —
  Rang ist keine Eigenschaft, die diese Sprache kennt, sondern das Ergebnis dessen, was ein Slot über seine
  Elemente *sagt*. Der Rumpf braucht ≥1 Collect-Slot (jede Iteration muss mind. ein Token konsumieren). Macht
  Variable-Length-Konstrukte wie ein Listen-Literal ausdrückbar; ein String ist `_collect _bindchar <key>` —
  `string` ist kein eigener Typwort, sondern genau dieses Muster.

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
  `_cap` liegen, der führende Slot einer led-Regel nicht. `O _cap X _rep _notword C _end _end C` liest
  dieselbe Token-Spanne wie ein `_quote`, nur ohne dessen Randregel (§3.4a).
- **`_collect` auch außerhalb eines `_rep`** ist erlaubt: an einer skalaren Pattern-Stelle bindet ein
  vorhandener `_collect`-Slot eine Ein-Element-Sequenz (typischerweise innerhalb eines `_opt`, wo "abwesend"
  dann die leere Sequenz bindet statt `Nil`). Mehrere Bindings, die denselben `dst` teilen, **konkatenieren in
  Pattern-Reihenfolge** statt dass die letzte gewinnt — das macht z. B. eine optionale führende Sequenz plus
  eine `_rep`-Fortsetzung auf einem Slot ausdrückbar. Ein `dst`, der sowohl von einem `_collect`- als auch von
  einem skalaren Slot gebunden wird, ist ein `BuildError` bei Regel-Installation.

Der Match bleibt seiteneffektfrei (§4.1): auch ein nicht genommener `_opt`- oder `_alt`-Zweig und jede `_rep`-Iteration
evaluieren und binden erst beim nachfolgenden `eval`. Da ein Match nun variable Arität pro Regel hat (0 Kinder
bei abwesendem `_opt`, N bei `_rep`), trägt der Parse-Baum eine **binding**-Liste pro Slot: `BVal`
(normal/present), `BNil` (abwesender `_opt`-Slot, skalarer Slot → `eval` bindet `Nil`, ohne zu evaluieren) und
`BCollect` (ein `_collect`-Slot, present oder abwesend → `eval` bindet die coerced Elementliste als Sequenz,
leer wenn abwesend).

### 3.4a Quotierte Slots (`_quote`) — Literalsyntax ist Grammatik

Das dritte Sub-Pattern-Konstrukt, wieder `_end`-geschlossen. Es bindet **einen string-Slot** mit dem exakten
Quelltext zwischen zwei Delimitern, die **aus der Grammatik kommen** — kein Zeichen ist im Interpreter
vorbelegt:

```
STR_M = _macro STR _end
_rule 95 _quote _word " _bind STR _word " _end   STR_M
```

Die Form ist starr: genau ein Slot, terminal-geführt **und** terminal-gefolgt, kein weiteres Sub-Pattern
darin, nicht innerhalb `_opt`/`_rep`. Der Slot ist strukturell eine Zeichen-Sequenz (`listof char`, ADR 0065) — keine
vorherige Deklaration nötig, das war reine Zeremonie. Ein `_quote`
als Kopf einer led-Regel gibt es nicht; das öffnende Terminal wird der Head.

**Inhaltsregel** (ADR 0119): der exakte Quelltext zwischen den Delimitern, abzüglich **höchstens eines**
Whitespace-Zeichens an jedem Ende — und nur dort, wo das Chunking ihn als Trenner brauchte: wo die Zeichen
beiderseits davon sonst zu einem Token verschmölzen. Das sind das Randzeichen des Delimiters und das des
Inhalts, bei reinem Whitespace-Inhalt das des anderen Delimiters. „Verschmelzen" heisst: das Chunking (§1.3)
unter den lexikalischen Regeln, die beim Parsen des Quotes gelten, schnitte die beiden Zeichen nicht
auseinander.

| Quelle | ohne Regeln | `"` als Einzelzeichen-Split |
| --- | --- | --- |
| `" a  b "` | `a␣␣b` | `␣a␣␣b␣` |
| `"Hallo Welt"` | — (kein Delimiter-Token) | `Hallo␣Welt` |
| `" "` | der leere String | ein Space |

„Höchstens", nicht „genau": ohne Gruppen bedient bei `" "` ein einziges Space beide Enden, und erst dadurch
ist die Regel total.

Das Ergebnis ist ein **Literal** wie eine Zahl auch, kein ausgewerteter Ausdruck — der Match bleibt
seiteneffektfrei (§4.1). Damit ist auch der **Kommentar** eine gewöhnliche Regel, deren Makro seinen Slot
wegwirft.

**Wo der Scan endet:** am **ersten** Schluss-Token, für jedes Delimiter-Paar (LL(1), kein Backtracking).
`" a " b "` endet nach `a`, `/* a /* b */ c */` nach `b`. Fehlt der Schluss, ist das ein ParseError.

**Kein Escaping.** Wer ein `"` im Text braucht, definiert einen zweiten Delimiter-Satz (`""" … """`) — eine
ProScript-Zeile; Escaping ist in dieser Sprache eine Grammatikfrage. Ein Quote darf **Zeilen überspannen**
(ADR 0079: kein Segmenter schneidet die Unit vor dem Parser ab) und ein reserviertes Kernwort im Text kippt keine
Bilanz. Der Zeilenumbruch steht verbatim im Ergebnis — und `EOL` darf sogar das *schliessende* Terminal
sein, was den Zeilenkommentar überhaupt erst ausdrückbar macht (§1.3). Einen so geschlossenen Quote
**konsumiert** den Umbruch nicht (ADR 0084): ein Newline ist eine Grenze, kein Delimiter, den der Text
besitzt — verschluckt gehörte das erste Token der Folgezeile noch zum Kommentar.

### 3.4b Aufgeschobene Slots (`_binddefer`)

`_binddefer <key>` bindet einen Slot **geparst, aber unausgewertet**: der Slot wird ganz normal geparst — die
Präzedenz bestimmt also wie sonst seine Ausdehnung — aber statt des Ergebnisses bindet der Parser die
konsumierte Token-Slice als synthetisches `_macro … _end`. Der Slot ist damit immer makro-typisiert, und das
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
den Slot. Das Stop-Terminal muss es deshalb geben, und in `_opt`/`_rep` steht es nicht fest, dort ist der
Modus verboten. Der verbrauchte Slice wird wie bei `_binddefer` als `_macro … _end` gebunden, die Regel
entscheidet also weiter, *ob* und *wie oft* er läuft.

Beim Lesen wird der Inhalt **nicht** geparst — er parst Unit für Unit, wenn der Block läuft (§5.2), und
darf deshalb Syntax benutzen, die erst weiter oben im selben Rumpf entsteht. Ein Parse-Fehler im Block
meldet sich bei seiner ersten Aktivierung, nachdem die Units davor gelaufen sind; ein nie aktivierter Block
meldet keinen. Grenze: ein Stop-Terminal in einem String im Block (`" } "`) kippt die Bilanz.

```
_rule 90 _pattern " { " _bindbody BLOCK_M " } " _end   _macro BLOCK_M _end
```

Das ist ProScripts `{ … }`. Der Unterschied zum `_binddefer` davor ist die **Ebene**: in einem Rumpf
schliesst der Zeilenumbruch die Unit (§1.3a), ein Block nimmt also ein Statement pro Zeile ohne `;`, die
Unit-Level-Policy greift darin, und `- 1` auf eigener Zeile ist eine eigene Unit statt einer Subtraktion —
alles drei genau wie auf Top-Level, was vorher nicht so war.

Ein Rumpf ist trotzdem ein Slot: sein Stop-Terminal wird an ein verschachteltes abschliessendes `_opt`
vererbt wie jede andere FOLLOW auch.

### 3.4d Lexikalische Regeln (`_lexrule`/`_lexsplit`)

```
_lexrule  <pattern> <makro|NIL>     konkurriert am Token-Start (§1.3)
_lexsplit <pattern> <makro|NIL>     beansprucht zusätzlich jede Position, an der es matcht
_lexmatch <regel> <string>          die Regel gegen den ganzen String
```

Das Pattern ist ein reguläres über Zeichen (ADR 0129, 0132): `_chars S` (ein Zeichen aus S), `_notchars S`
(ein Nicht-Whitespace-Zeichen ausserhalb S), ein String als Zeichenfolge, `_opt`/`_rep`/`_alt` und `_cap`.
Gematcht wird ohne Backtracking über Positionsmengen; pro Endposition gewinnt der erste Pfad — `_opt` nimmt
lieber, `_rep` ist gierig, `_alt` bevorzugt den ersten Zweig. Beide Ops liefern den Regelwert, `_unrule`
nimmt ihn zurück. Ein `BuildError` bei der Installation sind: ein leerer `_chars`/`_notchars`-String, ein
`_cap` in einem `_rep`, ein `_rep`, dessen Rumpf leer matchen kann, ein Pattern, das nur leer matchen kann,
und jedes Element der Syntax-Schicht (§3.4).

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

**`_lexmatch R TEXT`** matcht R gegen den ganzen TEXT und liefert den Wert der Aktion — oder TEXT, wenn es
keinen vollen Match gibt, die Aktion ablehnt oder R keine hat. So liest ProScript Zahlen aus Strings
(`toint`/`tofloat`) mit derselben Regel, die Literale liest (§9).

### 3.5 Inline `_macro`/`_pattern` als Operand

Bauen ist ein Build-Zeit-Akt (`body_id`-Vergabe, Grammatik-Freeze); das reine, seiteneffektfreie Parsing
(§4.1) hat dafür keine nud. Lösung: die Pratt-nud für `_macro`/`_pattern` erfasst nur den rohen
`… _end`-Token-Slice (inkl. Wrapper) plus eine leere Memo-Zelle — Parsing bleibt rein. `eval` baut den Wert
beim ersten Erreichen und **merkt sich ihn** (build-once): jede weitere Aktivierung desselben
Parse-Baum-Knotens (z. B. über eine Rückwärts-Schleife) liefert **dieselbe** Makro-Identität, statt wie ein
benannter `_macro` bei jeder Neuauswertung eine neue zu prägen. Die erfasste Grammatik ist die, unter der der
umgebende Text **geparst** wurde — die Grammatik seiner Unit, auf Top-Level wie im Rumpf (§5.2). Eine Regel, die erst danach installiert wird, sieht das Literal nie, auch nicht, wenn es erst
später gebaut oder aktiviert wird. Nur getriebener Quelltext (`_exec` auf einem String, §6.5) parst unter einer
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
Datei, der REPL, ein `_exec` auf einem String, §6.5) — führt ein Result-Register, das jede Unit-Auswertung
überschreibt, **ausser sie liefert `nil`**: es gewinnt die letzte Unit, die einen Wert *hat*
(ADR 0073/0087). Ein Rumpf, in dem nichts einen Wert liefert, reduziert zu `nil`.

Die Regel hatte ursprünglich einen anderen Zweck: sie schützte davor, dass die reinen Effekt-Instruktionen
(`_store`, `_del`, …) das Register mit `nil` klobbern. Seit sie selbst einen Wert liefern (§1.4, ADR 0072)
greift dieser Schutz ins Leere, und ADR 0073 nahm sie aus dem Makro-Frame heraus — Frame 0 behielt sie, weil
dort Kommentarzeilen (sie reduzieren zu `nil`) mit bedeutungstragenden gemischt stehen und sonst jede
`/* … */`-Zeile das zuletzt sichtbare Ergebnis verdeckt hätte. Eine `_rule`-Zeile hat einen Wert, die Regel
(§3.1), und zählt wie jede andere.

Genau dieses Argument gilt seit `_bindbody` (§3.4c) auch im Rumpf: ein `{ … }` segmentiert wie das
Top-Level, ein nachgestellter Kommentar ist dort also eine eigene, wertlose Unit. Deshalb führt ADR 0087 den
Skip im Makro-Frame wieder ein — nicht als Rückschritt hinter 0073, sondern mit dessen Begründung: er ist
kein Schild für Effekt-Ops mehr, sondern die Regel, die eine wertlose Unit überall stehen lässt. Die letzte
Asymmetrie zwischen Frame 0 und Rumpf fällt damit; die Frage „was liefert dieses Makro?" bleibt eine Frage
an die letzte *bedeutungstragende* Zeile.

Beide Varianten bleiben dynamisch: es wird nicht statisch das textuell letzte Element geraten, sondern zur
Laufzeit der tatsächlich letzte (Makro-Frame) bzw. tatsächlich letzte nicht-nil (Top-Level) Wert genommen.

### 4.4 Bind-Koerzierung: lvalue/rvalue über den Slot-Typ

Mit aktivem `place`-Typ braucht `a = 5` vs. `a + 1` eine Regel: nackte Identifier parsen als **Place** mit
leerem Pfad (kein Lookup beim Parsen — Parse bleibt rein syntaktisch, §7.1). Die Auflösung passiert beim
**Bind**, typgesteuert:

- Slot-Typ `place` (`_bindplace`) → bindet den Place **ungelesen** (lvalue). Alles andere ist ein RunError
  `expected a place`.
- Slot-Typ `nil` (`_bind`, Default) → **liest den Place durch** beim Bind (Deref des Keys, dann Index entlang
  des Pfads), gelesen vor jedem Store desselben Bind-Schritts (§4.2); undefinierter Key = Laufzeitfehler.
  `nil` ist seit ADR 0065 der einzige derefende Skalar-Sort — der frühere separate `value`-Sort ist darin
  aufgegangen, weil `coerce` auf `value` Sequenzen ablehnte und damit genau die Ops sperrte, die `nil`
  eigentlich brauchten.

**Ein Accessor liefert einen Place, indem er einen verlängert** (ADR 0128). `_nth X I` auf einem Place liefert
ihn um `I` verlängert und liest nichts; auf einer Sequenz das Element. Ein Accessor, der seinen Lead mit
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
K = _macro NIL_KEY _end
exec K = 7            /* schreibt nach NIL */
```

Der Preis ist die Diagnose-Phase, nicht die Sicherheit: `1 + 1 = 5` ist ein RunError statt eines ParseErrors,
weil der Laufzeit-Check ohnehin immer da war. Zurückkaufen lässt sich das nicht — nicht einmal die engste
Fassung („eine Regel liefert nie einen Place") stimmt, wie das Beispiel zeigt.

**Der statische Guard urteilt daher nur über zwei Knotenformen:** ein Literal (dessen Sort auf der Hand liegt)
und einen Inline-Build (dessen führendes Schlüsselwort ihn festlegt, §7c). Die überhaupt erreichbaren
Slot-Sorten sind genau die der Bind-Schlüsselwörter — `nil` · `place` · `macro` · `char` — plus
`listof …` aus `_collect`/`_quote`. `pattern`, `nt` und `rule` sind reine **Wert**-Tags: kein Slot trägt sie.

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
neu; nimmt `_unrule` die Änderung zurück, bedient der Cache die folgenden Units wieder. Weil die Capture im Wert
eingefroren ist, invalidiert der Cache **nie**.

### 5.3 Aktivierung

Aktivierung (durch `_exec <key>` oder als Regel-Reduktion in §4.2) heißt:

```
push Frame { body-parse, env, result=nil }
führe die Units des Rumpfs der Reihe nach aus (rekursiv: kann parsen, definieren, aktivieren)
pop; Rückgabewert = Result-Register
```

Die Umgebung `env` hängt davon ab, **wie** das Makro läuft:

| Aktivierung | `env` des neuen Frames |
| --- | --- |
| als Regel-Rumpf | der Slot-Namensraum der Aktivierung vor der Umgebung des Aufrufers |
| `_exec`/Schleifen-Rumpf eines Makros mit Aufrufstelle | die Umgebung dieser Stelle |
| dasselbe ohne Aufrufstelle | die Umgebung des Aufrufers (dynamisch) |
| `_exec` auf einem String | leer — ein verschachteltes Top-Level (§6.5) |

Ist das Makro `_scope`-markiert, kommt obendrauf ein frischer Scope für seine `_local`s.

Eine **Aufrufstelle** bekommt ein Makro, wenn es über einen Makro-, Defer- oder Rumpf-Slot gebunden wird
(§3.4b/c): die Umgebung des Aufrufers in diesem Moment. Ein Makro behält seine erste Stelle, auch wenn es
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

### 6.1 Zwei strukturierte Schleifen, sonst nichts

Der gesamte Kontrollfluss ruht auf zwei Kern-Instruktionen fester Arität:

```
_whilenot0 <key> <makro>      ; wiederhole, solange key != 0
_whileneg  <key> <makro>      ; wiederhole, solange key <  0
```

Die Bedingung ist ein **Key**, kein Makro: sie wird vor jeder Iteration neu aus dem Dict gelesen — der Rumpf
schreibt sie, das gibt `break` gratis. Eine Iteration ist **genau eine Makro-Aktivierung**, also derselbe Pfad
wie `_exec` (Frame-Push/Pop, Tiefenlimit, Ergebnis-Register, §5.3). Die Instruktion selbst reduziert zu `nil`.
Null Iterationen sind der Normalfall, wenn der Key die Bedingung schon beim Eintritt verletzt.

Die Polarität ist positiv: `_whilenot0` liest wie `while key`, nicht invers. Das spart in der
Oberflächenschicht an jeder Bedingungs-Auswertung eine Negation.

### 6.2 `break` und die Einmal-Schleife

Es gibt kein `break`-Konstrukt — der Rumpf schreibt einfach den Bedingungs-Key. Aus derselben Mechanik fällt
die **Einmal-Schleife** ab: setzt die erste Rumpfzeile den Key auf einen die Bedingung verletzenden Wert, läuft
der Rumpf genau einmal. Das ist die Bedingung als Kontrollstruktur — und damit die Basis, auf der ProScript
`if`/`else`, die Bool-Primitive und die short-circuit-Logik baut (§9). Eine eigene `_ifz`-Instruktion braucht
der Kern deshalb nicht: alles, was die Oberflächenschicht bauen kann, gehört nicht in den Kern.

Auch Rekursion mit Abbruchbedingung ist so ausdrückbar: der rekursive `_exec` sitzt im Rumpf einer
Einmal-Schleife, deren Key die Abbruchbedingung trägt.

### 6.3 Kein nicht-lokaler Ausstieg

Ein Makro-Rumpf ist eine **Sequenz**, keine adressierbare Unit-Folge. Es gibt keinen Instruction Pointer, keine
Labeltabelle, keinen Sprung über Frame-Grenzen. Damit entfällt `longjmp`-Semantik, `return` aus tiefer
Verschachtelung und Unwind-Hooks: Kontrollfluss verlässt den Frame, in dem er begonnen hat, nur durch das
normale Ende einer Aktivierung.

Der Gegenwert ist strukturell. Ohne Vorwärtssprünge kann kein Code übersprungen werden, ohne Rückwärtssprünge
wird keine Unit zweimal erreicht — die Unit-Folge ist damit nicht mehr adressierbar. Genau diese Zirkularität
hatte die Segmentierung eifrig und rein lexikalisch gezwungen (§1.3); sie ist erst lazy und dann
grammatikabhängig geworden: Units werden einzeln gezogen, jede erst dann begrenzt, wenn die vorige fertig
ausgewertet ist — und begrenzt wird sie vom Parser, mit der Grammatik, die dann gilt (§1.3a).

### 6.4 Top-Level-Kontrollfluss

Das Top-Level ist selbst ein Frame; seine Unit-Folge wächst mit dem Lesen und wird **in Lesereihenfolge genau
einmal** abgearbeitet. Jede Unit parst mit der Grammatik, die zu ihrem Zeitpunkt gilt (§5.1) — Unit *i* kann
also die Regel installieren, die Unit *i+1* braucht. Da keine Unit erneut erreicht wird, gibt es weder eine
Re-Parse-Situation noch einen Unit-Cache.

### 6.5 `_exec` trägt zwei Semantiken

`_exec` unterscheidet nach dem Typ seines Operanden:

- **Makro** → Aktivierung: Frame pushen, Rumpf laufen lassen, Ergebnis-Register zurückgeben (§5.3). Der Rumpf
  parst ab seiner Capture (§5.2).
- **String** → **verschachtelter Top-Level**: der Text wird tokenisiert und wie §6.4 getrieben, Unit für Unit
  parsen-dann-auswerten. Kein Frame-Rumpf, keine Capture, **keine Namensräume**: der Text sieht nur das Dict,
  auch wenn er aus einer Regel heraus getrieben wird. Was er schreibt, landet deshalb im Dict.
- **nil** → No-op, damit ein Regel-Makro einen optionalen Sub-Slot bedingungslos `_exec`en kann.

Die Fallunterscheidung ist verteidigbar, weil Quelltext **keine** Capture hat: er wurde nie an einer Grammatik
gebaut.

Der String-Fall ist die Grundlage von `import` (§9): eine Datei hat keine Capture, ihr Text parst unter der
Grammatik, die beim Treiben gilt, und sieht ihre eigenen Regeln ab der nächsten Unit. Dict,
Grammatik und Body-Id-Zähler sind dabei **geteilt, nicht gestapelt**: was die getriebene Quelle installiert,
gilt auch für die folgenden Units des aufrufenden Stroms — und heißt zugleich, dass es **keine Idempotenz**
gibt: zweimal getrieben ist zweimal ausgeführt.

**Fehler behalten ihre Position.** Sobald mehrere Quellen im Spiel sind, ist „Zeile 12" ohne Dateinamen nicht
auflösbar; jedes Token trägt deshalb neben seiner Zeile eine Quellenbezeichnung, die die Fehlerformatierung mit
ausgibt. Sie sitzt am Token (nicht am Strom), damit ein lazy geparster Makro-Rumpf sie überlebt — dasselbe
Argument, das die Spans ans Token gelegt hat (§1.3). Für einen `_exec`-getriebenen String, der zur Laufzeit
keinen Pfad mehr trägt, merkt sich `_read`, aus welcher Datei ein Key seinen String bezogen hat, und `_exec`
benennt den Strom danach. Das ist reine Diagnostik — kein Programm kann die Zuordnung lesen, und sie verfällt,
sobald der Key etwas anderes hält.

---

## 7. Formaler Status

### 7.1 Grammatik-Klassifikation

Eine einzelne Regel ist eine CF-Produktion; eine eingefrorene Version eine (per Pratt deterministisch
disambiguierte) CFG; das Gesamtsystem eine adaptive Grammatik. Der Parse bleibt **rein syntaktisch** — nackte
Identifier werden zu Places ohne Dict-Lookup (§4.4), Typen sind Bind-Guards, Regel-Makros sind zur
Installationszeit gecaptured (§3.2). Also: Parse-Erfolg hängt pro Version *nicht* am Laufzeit-Dict; nur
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
Programm lädt es selbst (`_read` + `_exec`, §1.4), der Interpreter kennt keinen Schalter dafür, und der REPL
startet bar — nur Kern.

Jede „Syntax" ist eine `_rule`-Regel über den Kern-Mechanismen dieses Papiers: `if`/`while` sind
Einmal-/echte Schleifen (§6.2), nicht Kern-Konstrukte; `struct`-Felder sind Regeln Name → Index; Iteration ist
eine Zählschleife über den Sequenz-Ops — dieselbe Bewegung wie bei `if`. Der Kern liefert das komponierbare
Primitiv, die Oberflächenschicht den Komfort.

Ein `{ … }` ist ein `_scope`-Makro, `local x = v` deklariert darin — eine Regel
(`"local" place _NAME _opt "=" _VALUE _end`), die `v` vor dem Deklarieren auswertet: `local X = X + 1` liest
das äussere `X`, ein nacktes `local x` deklariert `NIL` (ADR 0102/0126).

Jeder **Writer** — `=`, die acht Verbundzuweisungen, `++`/`--` als Prä- und Postfix, `local`, `delete` und die
Schleifenvariable von `for` — bindet sein Ziel als `place`, der Getter `a[i]` seinen Lead als `raw` (ADR 0128).
`=` schreibt damit durch den Place des Getters, ein eigener Setter existiert nicht. `=` bindet bei 10, eine
Zuweisung in `print` braucht also Klammern: `print (d[0] = 5)`. `_typeof`-Id 1 heisst in ProScript `T_PLACE`.

`ebnf.prs` bietet `|` für Alternativen in einer Sequenz, einer Gruppe `( )`, einer Option `[ ]` und einer
Wiederholung `{ }` (ADR 0127); eine Sequenz bindet enger als `|`, Wiederholungen nesten, und `|` ist innerhalb
`ebnf … end` reserviert. Seine Slot-Sorten heissen `place X` und `raw X`.

Eine **Funktion** ist eine Regel
(ADR 0103/0106): `define <Pattern> = { <Rumpf> }` installiert eine nud im Kopf `run`, deren Parameter (Wörter
mit Grossbuchstabe vorn) ihre Slots sind und deren übrige Wörter Terminals; gerufen wird mit
`run <Pattern-Instanz>`, etwa `run 3 max 7`. `define` installiert die Regel direkt auf dem Rumpf-Block und
liefert sie; einen Dict-Key legt es nicht an. Der Rumpf sieht die Grammatik der `define`-Zeile plus die eigene
Regel (§3.2) und darf sich damit selbst rufen. Gegenseitige Rekursion läuft über gespeicherte Blöcke
(`A_M = { … run B_M … }`), denn `run KEY` liest den Key erst beim Aufruf.

Ein `define` im Rumpf einer Funktion installiert eine **lokale Hilfsfunktion**: die folgenden Units rufen sie
(§5.2), sie darf rekursieren, und `_unrule` auf der gelieferten Regel nimmt sie zurück. Das Aufräumen ist
Handarbeit (§3.1) — ein RunError davor lässt die Regel stehen. Rekursiert die äussere Funktion, überschattet
jede Ebene ihren Helfer, und jedes `_unrule` entfernt nur die Regel der eigenen Ebene. `UNLOAD_PROSCRIPT`
entfernt nur ProScripts eigene Regeln; mit `define` installierte Funktionen bleiben.

`define` zerlegt sein Pattern so, wie ein Aufruf gechunkt wird (ADR 0135): an Whitespace und unter
ProScripts eigenen Zeichengruppen, über `_lexmatch`. `define X plus(Y) = …` und `define a<b = …` sind damit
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

Die Grenzen sind die von `ebnf … end`: das Wort `end` kommt darin nicht vor, und `regex.prs` muss vor jeder
Zeichengruppe gelesen sein.

ProScript deklariert danach seine **Zeichengruppen** (ADR 0121, 0134) als `_lexsplit`-Regeln:
`+-*/=%&|<>!^~` als Lauf, `"'.()[]{},;:` als Einzelzeichen. Strings und Terminals sind damit ungepolstert
geschrieben (`"rule"`, `""`), und `UNLOAD_PROSCRIPT` nimmt die Gruppen mit den Regeln zurück. Für eigene
Gruppen bietet ProScript `tokengroup S` und `tokensingle S`, die den Regelwert liefern. Ein Programm, das
ProScripts Gruppen nicht will, überschattet sie mit einer jüngeren — `brainfck.prs` deklariert
`tokensingle "+-<>.,[]"` und schreibt `+++[>+<-]`.

ProScript importiert **`numbers.prs`**: eine `_lexrule`, in `regex … end` geschrieben, mit drei Zweigen —
hex `0x`, binär `0b` und dezimal mit optionalem Bruch und Exponent, jeweils mit `_`-Trennern — und einer
Aktion, die die Captures faltet. `3.14`, `1e-5`, `10e6`, `0xFF`, `0b1010` und `1_000` lesen sich als Zahlen.
Ein Wort, das keine gültige Zahl ist (`2nd`, `1O`), und ein überlaufender int bleiben Wörter. Eine
Float-Mantisse ist bis `max_int` exakt, weitere Ziffern werden abgeschnitten, nicht gerundet.
`toint`/`tofloat` lesen über dieselbe Regel (`_lexmatch`) einen String mit optionalem Vorzeichen und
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
- **Werte-ADT**: `Macro of tok list * grammar_version`, dazu `VSeq of ttag * seq` (element-typisiert).

Erschöpfendes ADT-Matching ist das tragende Argument für OCaml: die Element×Rolle×Typ-Kombinatorik durch Frames
und Meta-Schicht macht fehlende Kombinationen zu Compile-Fehlern statt Laufzeitüberraschungen.
