# Selbst-erweiternde Rewriting-Sprache — Konzeptpapier (v3)

Eine minimale Sprache, die ihre Oberflächensyntax zur Laufzeit definiert und neu parst. Ein kleiner dictionary-basierter Kern wird über eine Meta-Schicht (`_word`/`_bind`/`_pattern`/`_macro`/`_rule`) in eine benutzer-erweiterbare Syntax gebootstrappt.

v3 ersetzt v2 und das Zwei-Phasen-Buffer-Modell vollständig: statt Compile/Expand → flacher Buffer → Run gibt es einen **inkrementellen Einzelpass-Interpreter** mit **First-class-Makros**. Das ist das Fexpr-/Operative-Modell — ein *Fexpr* ist eine Prozedur, die ihre Operanden **unausgewertet als Daten** erhält und selbst entscheidet, wann und mit welcher Grammatik sie ausgewertet werden; Kernels *Operative* (`$vau`, Shutt 2010) sind die disziplinierte Fassung. Geistesverwandte: Forth (Outer Interpreter, immediate words), Kernel/vau-Kalkül, Pratt (Operator-Präzedenz), PEG (geordnete Wahl, später), Wand 1998 (Trivialität der Fexpr-Theorie, §7.2).

Wesentliche Änderungen gegenüber v2:

- **Zwei-Phasen-Modell gestrichen.** Vollständige Tokenisierung zur Ladezeit; danach Unit für Unit *parse → eval* mit der jeweils aktuellen Grammatik. Kein Core-Buffer, keine Phase 2.
- **Zwei-Tier-Architektur (immediate/deferred) aufgelöst.** Alles führt sofort aus; Verzögerung existiert nur noch als *Wert* (unausgewerteter Makro-Rumpf). Die tragende Unterscheidung ist jetzt **Definition vs. Aktivierung**.
- **Makros first-class** mit **Grammatik-Capture an der Definitionsstelle** (Closure-Semantik über der Grammatik). `_exec` ist Aktivierung (Frame-Push), kein Buffer-Splice mehr.
- **Three-Address-Emission und gensym-Result-Temps entfallen.** Reduktion = Post-Order-Evaluation, Ergebnisse fließen auf dem Interpreter-Stack. Slot-Keys bleiben reines Scratch; die Aliasing-Invariante aus v2 §4.3 überlebt in einfacherer Form.
- **Label-Sealing (v2 §5.4) entfällt** — es gibt keine Labels und keine Sprünge mehr; Kontrollfluss sind zwei strukturierte Schleifen (§6, ADR 0024–0027).
- **`B`/`D`-Namensraumtrennung der Spec entfällt.** Ohne Phasentrennung gibt es genau ein Dict; abstrakte Werte sind gewöhnliche Dict-Werte.
- **`_get`** (Pointer-Operandenform, aus dem Prototyp-Sprint) aktiviert den `key`-Typ; Zuweisung schreibt durch echte Variablen.
- **Direction B** (grammatikbewusste Rümpfe, verschachteltes `_exec`, abgeschwächtes Sealing) ist damit nicht nur zurückgeführt, sondern verallgemeinert: der Sonderfall wird zum Normalfall.
- **Preis, explizit:** Wand-Trivialität — sobald unausgewerteter Code first-class beobachtbar ist, sind allgemeine statische Programmtransformationen unkorrekt. Konsequenzen für Interpreter #3 in §7.2.

---

## 1. Kernmaschine

### 1.1 Zustandsmodell: Dict + Frame-Stack

Ein globales Dictionary `mem: key → value` bleibt der **einzige Datenzustand**. Neu und unvermeidlich für echte Makro-Rekursion: ein **Callstack aus Aktivierungsrahmen** (*Frame* = ein Eintrag pro laufender Makro-Aktivierung bzw. für das Top-Level; hält Rumpf-Identität und Result-Register). Der Stack ist **Kontrollzustand des Interpreters**, nicht adressierbar, nicht im Dict sichtbar — die v2-Aussage „sämtlicher Zustand lebt im Dict" wird präzisiert zu: sämtlicher *Programm*zustand lebt im Dict; Kontrollzustand lebt im Stack. Frames tragen bewusst **keine lokalen Variablen** — Kommunikation zwischen Rümpfen läuft weiterhin ausschließlich über das Dict.

### 1.2 Ausführungsmodell in einem Satz

```
tokenisiere gesamte Quelle            (grammatikunabhängig, §1.3)
pre-scan: Unit-Grenzen + Top-Level-Labels
loop: parse nächste Unit mit aktueller Grammatik → evaluiere sofort
```

Der Forth-Outer-Interpreter-Loop. „Compile" und „Run" verschmelzen pro Unit; eine Unit wird genau dann geparst, wenn ihre Syntax bereits definiert ist — die v2-§5.1-Eigenschaft bleibt erhalten, nur ohne Buffer dazwischen. Eine Unit kann ihren eigenen Parse nicht mehr beeinflussen: Grammatik-Mutation wirkt ab der **nächsten** Unit (parse-then-eval pro Unit).

### 1.3 Token-Klassifikation — vier Schichten, nur eine davon hart

Whitespace-Tokenisierung; `42 3.14 9e10 0xFF` automatisch `value`; Vorzeichen via NEG-Regel; Kommentar `//` bis Zeilenende (ADR 0047 — `;` gehört der Grammatik).

Die frühere Aussage „die lexikalische Schicht ist nicht bootstrappbar (harte Grenze)" ist zu grob und **gilt nicht mehr** (ADR 0041). Sie fasst vier trennbare Schichten zusammen, von denen genau eine unauflösbar ist:

| Schicht | Was sie tut | Vorbelegtes Zeichen | Auflösbar? |
| --- | --- | --- | --- |
| 0 · Chunking | Quelle in Chunks schneiden | Whitespace, `//` | `//` ja (BACKLOG 8) · Whitespace **nein** |
| 1 · Klassifikation | Chunk → Zahl oder Wort | keins (Ziffer führt) | ja (BACKLOG 12), Preis: Diagnose |
| 2 · Segmentierung | Chunks → Units | `\n` | ja (BACKLOG 1–2) |
| 3 · Parse | Units → Knoten | keins | entfällt — hier war nie etwas vorbelegt |

Whitespace ist nicht *ein* Sonderzeichen unter anderen, sondern die Voraussetzung dafür, dass „Chunk" überhaupt existiert. Alles andere ist Altlast mit Ablaufdatum. Insbesondere ist **Literalsyntax eine Grammatikfrage**: `"…"` kommt über das Pattern-Element `_quote` (§3.4a), nicht über den Lexer — `"` steht in keiner Zeile des Tokenizers (ADR 0041, 0044).

**Jedes Token trägt seinen Quelltext** (ADR 0043): seinen exakten Rohtext und den Whitespace-Lauf unmittelbar davor. Ohne das wäre `_quote` unmöglich — der Tokenizer vernichtet Whitespace, bevor irgendeine Grammatik existiert, `" a  b "` und `" a b "` wären für immer ununterscheidbar. Bewusst am Token statt als Offset in eine Quellentabelle: der REPL tokenisiert pro Eingabe und Makro-Rümpfe werden erst bei erster Aktivierung geparst (§5.2), ein Offset zeigte dann in einen weggeworfenen String. Am Token übersteht die Information jedes Herausschneiden eines Makro-Rumpfs. Nebenertrag: Fehlerpositionen überleben die Tokenisierung.

Weil die Klassifikation grammatikunabhängig ist, wird die **gesamte** Quelle vorab tokenisiert.

Ein **Pre-Scan** über den Tokenstrom bestimmt die Unit-Grenzen — Newline ist Separator bei leerer `_end`-Bilanz, die Bilanz ist rein lexikalisch zählbar. Das Ergebnis ist eine reine **Sequenz**; seit ADR 0027 gibt es weder Labels noch Sprungziele, die der Scan auflösen müsste (§6.3).

### 1.4 Core-Instruktionen

```
Dict
_store  <key> <any>                 key = wert
_del <key>                       löscht key

Arithmetik (reduzierend, ergeben <value>)
_add _sub _mul _div _mod _and _or _xor

Sequenz (§2, wertliefernd wie Arithmetik)
_len    <seq>                       Länge; auf einem Skalar 1
_nth    <seq> <i>                   Element i
_setnth <seq> <i> <any>             neue Sequenz mit i ersetzt
_append <seq> <any>                 neue Sequenz, ein Element länger

Kontrollfluss (strukturiert, §6)
_whilenot0 <key> <makro>              wiederhole makro solange key != 0
_whileneg <key> <makro>              wiederhole makro solange key <  0

Aktivierung
_exec  <key>                        Makro: aktivieren (§5.3) · String: als Quelltext treiben (§6.5)

IO
_print <any>
_input <key>                        eine Zeile stdin, als String
_read  <key> <pfad>                 ganze Datei unter <pfad> als String nach <key>
_write <key> <pfad>                 String aus <key> in die Datei unter <pfad>
```

**22 Opcodes.** Datei-I/O sind zwei Ops auf *ganzen* Dateien, keine Handles und keine Streams: ein Handle wäre ein neuer Werttyp (oder eine versteckte Tabelle neben Dict und Grammatik) plus vier Ops statt zwei, und eine Datei *ist* ein String, seit die Sequenz der Aggregattyp ist (ADR 0051). Der Preis — keine großen Dateien, kein zeilenweises Streamen — ist für einen Interpreter, dessen Dict eine Hashtable im Prozess ist, keiner.

`<pfad>` ist ein **Key, der einen String hält**, oder die Operandenform `_word <token>` — nie ein `"…"`-Literal: Core-Operanden werden als rohe Tokens gelesen, und `"…"` ist eine Grammatikregel (§3.4a, ADR 0041); der Kern weiß nicht, was ein Anführungszeichen ist. Die ProScript-Regel `import "…"` besitzt das Literal und reicht den fertigen String weiter. Pfade lösen gegen das **Arbeitsverzeichnis** auf, nicht gegen die importierende Datei: `_read` ist auch eine Daten-Op und weiß nicht, wer sie aufgerufen hat.

Genau dafür gibt es `_word` (ADR 0059): ein Programm, das seine eigene Sprache lädt, läuft **bevor** irgendeine Grammatik existiert — es kann also keine Regel benutzen, um einen Pfad zu schreiben. Der Bootstrap ist damit zwei Zeilen, und die brauchen nichts außer dem Kern:

```
_read PRS _word examples/proscript.prs
_exec PRS
```

**Kernbefehle schachteln nicht.** `_exec _read PRS _word <pfad>` ist ein Fehler, und bleibt es (ADR 0059). Operandenschlüsselwörter — `_get`, `_int`, `_float`, `_bind`, `_word` — sind eine **geschlossene Kategorie**: Schlüsselwort plus genau ein Token, von der Segmentierung als `j + 2` verbucht. Allgemeine Schachtelung würde die Aritätsbuchhaltung rekursiv machen, also genau die Eigenschaft aufgeben, für die die feste Arität bezahlt wird — und sie spart eine Zeile, weil ACC/OP das Ziel ohnehin explizit hält.

`_input` liefert eine Zahl **nicht** mehr von selbst — String→Zahl macht die Operandenform `_int`/`_float`, die dafür einen String-Fall hat. Damit kann `_input` nicht mehr an „keine Zahl" scheitern; der Fehler steht dort, wo der Nutzer die Konversion hinschreibt, und ist optional statt unausweichlich (ADR 0052). Der Rename von `_read` ist dabei **erzwungen, nicht kosmetisch**: feste Arität (unten) verbietet, dass ein Kopf ein- *und* zweistellig ist.

Der `<makro>`-Operand ist ein Key **oder** ein inline `_macro … _end` (ADR 0029) — der Rumpf wird also normalerweise direkt hingeschrieben. Er wird einmal gebaut und behält seine Identität über alle Iterationen (ADR 0010).

**Feste Arität** bleibt die Invariante für separatorfreie Segmentierung. Meta-Instruktionen variabler Länge (`_pattern`, `_macro`, …) terminieren mit `_end`; die Schachtelung trägt der Reader-Callstack.

**Arithmetik hat keine Typdimension.** Die `f`-Varianten (`_addf`/`_subf`/`_mulf`/`_divf`) gibt es nicht mehr (ADR 0035); die verbleibenden Ops promoten bei gemischt int/float. Float erzwingt der **Operand**: `_float` / `_int` sind Operandenformen wie `_get` (ADR 0042), keine Opcodes und keine Units. `_divf a b` schreibt sich `_div _float a b` — die Koerzierung ist rein, das Zurückschreiben macht wie immer die umgebende Operation. `_int` trunkiert Richtung Null.

Alle wertliefernden Ops (Arithmetik wie Sequenz) schreiben ihr Ergebnis in den **ersten Operanden** zurück und liefern es — das ACC/OP-Idiom der ProScript-Regeln (§9.2). Operanden komponieren nicht (ADR 0018).

**`_get <key>` — Operandenform, kein Opcode** (aus dem Prototyp übernommen): in jeder Argumentposition verwendbar, zählt als *ein* Argument (Arität gewahrt). Als Store-Ziel: ein Deref (`mem[X]` ist der Zielkey). In Wertposition: zwei Derefs (`mem[mem[X]]`). Realisiert den `key`-Pointer-Typ (§2).

### 1.5 Turing-Vollständigkeit

Unverändert über 2-Counter-Minsky-Maschine (zwei Dict-Keys, `_add`/`_sub`, `_whilenot0`). Weder die Interpretations-Umstellung noch der Wechsel von Sprüngen zu strukturierten Schleifen ändert daran etwas: eine Zähler-Schleife ist genau das, was die Konstruktion braucht.

---

## 2. Typsystem — vereinheitlicht

Die v2-Unterscheidung „abstrakte Typen leben nur in `B`" entfällt ersatzlos: **jeder Typ ist ein gewöhnlicher Dict-Wert**, speicherbar, zuweisbar, löschbar. `MyMacro = _macro … _end` ist eine normale Zuweisung; das Makro ist danach über `MyMacro` (oder jeden Key, der es hält) aktivierbar.

| Typ | Status | Bemerkung |
|---|---|---|
| `nil` | aktiv | Default; steht bei `_bind` für „beliebig" |
| `value` | aktiv | int/float; uint32-Packing bleibt Repr-Frage |
| `key` | **aktiv** | via `_get`; bare Identifier parsen als `key`-Atom (§4.4) |
| `char` | **aktiv** | ein Codepoint; wie `value`, aber auf int verengt |
| `listof <typ>` | **aktiv** | element-typisierte Sequenz (`VSeq`), parametrisch und rekursiv: `listof listof value` ist schreibbar. Bau via `_rep`/`_bindcollect` (§3.4), Konsum via `_len`/`_nth`/`_setnth`/`_append` (§1.4) |
| `string` | **aktiv** | kein eigener Typ, sondern **`listof char`** (ADR 0039). Dieselben vier Ops, `_nth` liefert einen int-Codepoint; nur die Ausgabe unterscheidet sich (`_print` dekodiert nach UTF-8) |
| `struct` | zukünftig | v4 |
| `macro` | aktiv | Tokenliste + **Grammatik-Version** (Capture, §5.1) |
| `pattern` | aktiv | first-class |
| `terminal` / `nonterminal` | aktiv | first-class |

`lbl` ist ersatzlos entfallen — mit den Sprüngen (ADR 0027) hat der Typ kein Ziel mehr.

**Der Element-Typ sitzt am Wert, nicht am Slot** (ADR 0036). Dasselbe Argument wie in §2.1: eine Angabe, die nur am `_store` hängt, überlebt weder das Ergebnis-Register noch einen Slot-Bind (§4.2). Konkret gebraucht wird sie bei `_print`, das sonst `[72 105]` nicht von `"Hi"` unterscheiden könnte — und bei der leeren Sequenz, die sonst typlos wäre.

**Wertsemantik** (ADR 0037): `_setnth`/`_append` liefern eine **neue** Sequenz, die Eingabe bleibt unverändert. `a = b` teilt keinen mutierbaren Zustand; eine Referenz ist ein `key`, kein Sequenz-Verhalten. Die Repräsentation ist eine persistente Map über `0 … len-1` — Structure-Sharing macht das billig und liegt vollständig hinter den vier Ops.

Typen werden **deklariert**, nicht aus Werten geraten: `_type <key> <typ>`, genau einmal pro Key (§3.3).

### 2.1 Verworfene Alternative: „alles ist ein Vektor"

Festgehalten, weil die Idee bei jeder Sequenz-Planung wiederkehrt: statt eines eigenen
Sequenz-Typs bekäme **jeder** Wert eine Länge (Skalar = Länge 1) und `_store` ein zusätzliches
Längen-Argument; `string` wäre der char-Fall, `long`/`double` fielen als Byte-Breiten ab. Zwei
Lesarten, beide verworfen:

- **Byte-Vektor** — kollabiert in „alles ist ein uint32": das erschöpfende ADT-Matching (§10)
  entfällt, Float bräuchte Soft-Arithmetik in ProScript, und byte-orientiertes Indizieren
  bräuchte doch wieder eine Stride, also den Element-Typ. (`long`/`double` sind ohnehin schon da —
  `Int of int` ist 63-bit, `Flt of float` ist ein double.)
- **Typisierter Vektor (APL-artig)** — der echte Gewinn wäre Rang-Polymorphie (`a + b` elementweise,
  also `map`/`zip` ohne jedes Iterations-Konstrukt). Preis: Längen-Matching und Broadcasting-Regeln
  an *jedem* Arithmetik-Opcode, um *einen* Wertkonstruktor zu sparen. Und die Vereinheitlichung
  bliebe halb — ein Vektor von `Macro`/`Pat`/`NT`/`Key` ist bedeutungslos, die halbe Wertemenge
  stünde dauerhaft auf Länge 1.

Entscheidend gegen den **Mechanismus**: eine Länge am `_store` statt am Wert überlebt weder das
Result-Register noch einen Slot-Bind noch den Element-Zugriff — §4.2 („Ergebnisse fließen als
Werte") wäre gebrochen. Die Länge muss also in den Wert; sobald sie das tut, braucht `_store` sie
nicht mehr und man ist beim element-typisierten Sequenz-Typ.

Übernommen wird die **Vereinheitlichung** (`string` ist der char-Fall der Sequenz) sowie
Rang-Polymorphie als **ProScript-Schicht** über `_len`/`_nth`/`_whilenot0` statt als Kern-Eigenschaft —
dieselbe Bewegung wie bei `if` (ADR 0026). Offen gehalten: `_len` auf einem Skalar liefert `1`
statt zu scheitern, damit „Skalar = Rang 0" später ohne Umbau wählbar bleibt.

---

## 3. Parsing-Schicht

§§3.1–3.6 aus v2 gelten unverändert im Mechanismus: reifizierte `_word`/`_bind` (kein Shadowing, kein Quoting-Sonderfall), Pattern-Konstruktoren mit `_end`, `_rule`/`_ruleright` mit Integer-Präzedenz, nud/led emergent aus `pattern[0]`, flache Grammatik mit Typ als Bind-Guard, Slot-Präzedenz emergent aus der Position. Drei Präzisierungen:

**Korrektur zu `slotPrec`:** folgt einem Slot direkt ein Terminal, parst er nicht bei `0` (so die v2-Spec), sondern beim **`loosest` floor** (−1). Regel-Präzedenzen sind konstruktionsbedingt nicht-negativ — der Tokenizer klassifiziert einen Chunk nur als Zahl, wenn er mit einer Ziffer beginnt (§1.3), `_rule -1 …` lexed also gar nicht. Der `0`-Boden schloss damit willkürlich die losesten Operatoren aus jedem terminal-gefolgten Slot aus: `( x = 1 )` war ein ParseError. Das Lockern ist gefahrlos, weil das folgende Terminal selbst keine led-Regel hat und den Fold ohnehin beendet. Siehe decisions.md 0020.

### 3.1 Grammatik als persistente, versionierte Map

Die Grammatik (Rule-Index nud/led) ist eine **persistente Map** — eine unveränderliche Datenstruktur mit *Struktur-Sharing*: eine Änderung erzeugt in O(log r) eine neue Version, die den unveränderten Teil mit der alten teilt; alte Versionen bleiben gültig und ein Snapshot kostet O(1) (in OCaml ist `Map` ohnehin persistent). Jede `_rule`-Installation erzeugt Version *v+1*, wirksam ab der nächsten Unit. Grammatik-Versionen sind die Cache-Keys von §8.

### 3.2 Regel-Installation captured den Makro-*Wert*

`_rule <prec> <pattern> <macro>` löst das Makro-Argument **zur Installationszeit** auf und legt den Wert in die Regel (Snapshot, keine Late-Binding-Namensauflösung). Ein späteres Umbinden des Namens ändert installierte Regeln nicht; wer die Regel ändern will, installiert neu. Begründung: hielte die Regel nur den Namen, würde jede Dict-Mutation potenziell die Grammatik-Semantik ändern — der Parse wäre nicht mehr pro Grammatik-Version deterministisch (§7.1) und das Caching (§8) bräche.

### 3.3 `_bind`-Typ aus der Deklaration (`_type`, declare-once)

`_type <key> <typ>` deklariert den Typ eines Keys — ein Meta-Head wie `_rule`, kein Opcode, mit einer eigenen Registry neben dem Dict (ADR 0040). Der Dict hält *Programm*zustand (§1.1); ein Typ ist keiner und überlebt jeden Wert, den der Key je trägt.

```
_type ACC value
_type LIST listof value
_type NAME string
```

`_bind <key>` liest den Slot-Typ **dort**, nicht mehr aus `mem[key]`. Damit fällt die alte Vorbelegungs-Pflicht weg (das frühere §9.1), und ein Key kann seinen Slot-Typ nicht mehr durch eine Zuweisung verlieren.

Regeln:

- **Genau eine Deklaration pro Key, für immer.** Ein zweites `_type` ist ein `BuildError`, auch mit identischem Typ — sonst könnte eine bereits installierte Regel ihre Bedeutung nachträglich ändern.
- **`_bind K` ohne Deklaration ist ein `BuildError`.** Kein stiller Default.
- Ein `_bindcollect`-Key wird mit seinem **ganzen** Typ deklariert (`listof value`); der Slot koerziert pro Element, das Ziel hält am Ende die Sequenz.
- Typausdrücke: `nil` `value` `key` `char` `macro` `pattern` `nt` · `listof <typ>` rekursiv · `string` als Zucker für `listof char`.
- **`term` ist kein Typ mehr** (ADR 0056). Ein Terminal *ist* sein Name, und ein Name ist seit ADR 0039 ein String — ein Wertkonstruktor, dessen ganzer Inhalt ein Name ist, trägt nichts, was `string` nicht trägt. `_word foo` liefert deshalb in Wert-, Operanden- und Ausdrucksposition denselben String. Das **Pattern-Element bleibt**: ein nacktes `"foo"` im Pattern ginge nicht, weil Pattern-Rümpfe vom Meta-Cursor gelesen werden, der die Grammatik nie ausführt — und `"…"` ist eine Grammatikregel (ADR 0041).

### 3.4 Optionale und wiederholende Sub-Patterns (`_opt`/`_rep`/`_bindcollect`)

Zwei Sub-Pattern-Konstrukte, `_end`-geschlossen analog `_pattern … _end` (nicht `[ … ]` — das
hielte `[`/`]` als Oberflächen-Terminals nicht frei):

- **`_opt _word <term> … _end`** — optionales, terminal-geführtes Sub-Pattern (LL(1), kein
  Backtracking): steht als nächstes Token genau `<term>`, wird das Sub-Pattern normal
  gematcht; sonst bindet **jeder** Slot darin `Nil`, ohne ein Token zu konsumieren. Löst Quirk 1
  (`if…then…else` und `if…then` koexistierten nicht in einer Regel, „youngest-wins" auf zwei
  Regeln) — eine Regel mit `_opt[ else … ]` deckt beide Formen ab.
- **`_rep _bindcollect <key> … _end`**, gefolgt von einem Stop-Terminal — matched sein Sub-Pattern
  wiederholt, bis das Stop-Terminal ansteht (oder die Unit endet); jeder `_bindcollect`-Slot sammelt
  seinen Wert über die Iterationen zu einer element-typisierten Sequenz (0 Iterationen → leere Sequenz).
  Gating: der Rumpf ist flach (kein verschachteltes `_opt`/`_rep`), braucht ≥1 Collect-Slot (jede
  Iteration muss mind. ein Token konsumieren — sonst Endlosschleife) und ein plain `_bind` ist darin
  verboten (nur `_bindcollect`). Macht Variable-Length-Konstrukte wie ein Listen-Literal
  `[ a b c ]` ausdrückbar.

Der Match bleibt seiteneffektfrei (§4.1): auch ein nicht genommener `_opt`-Zweig und jede
`_rep`-Iteration evaluieren und binden erst beim nachfolgenden `eval`. Da ein Match nun
variable Arität pro Regel hat (0 Kinder bei abwesendem `_opt`, N bei `_rep`), trägt der Parse-Baum
statt einer festen Kindliste eine **binding**-Liste pro Slot: `BVal` (normal/present), `BNil`
(abwesender `_opt`-Slot → `eval` bindet `Nil`, ohne zu evaluieren) und `BCollect` (ein
`_bindcollect`-Slot → `eval` bindet die coerced Elementliste als Sequenz).

### 3.4a Quotierte Slots (`_quote`) — Literalsyntax ist Grammatik

Das dritte Sub-Pattern-Konstrukt, wieder `_end`-geschlossen. Es bindet **einen string-Slot** mit
dem exakten Quelltext zwischen zwei Delimitern, die **aus der Grammatik kommen** — kein Zeichen
ist im Interpreter vorbelegt (ADR 0041, 0044):

```
_type STR string
STR_M = _macro STR _end
_rule 95 _pattern _quote _word " _bind STR _word " _end _end   STR_M
```

Die Form ist starr: genau ein Slot, terminal-geführt **und** terminal-gefolgt, keine
Verschachtelung, nicht innerhalb `_opt`/`_rep`, und der Slot muss `string` deklariert sein — alles
andere ist `BuildError`. Ein `_quote` als Kopf einer led-Regel gibt es nicht; das öffnende
Terminal wird der Head.

**Inhaltsregel:** der exakte Quelltext zwischen den Delimitern, abzüglich **höchstens eines**
Whitespace-Zeichens an jedem Ende — das ist der Trenner, der die Delimiter erst zu eigenen Tokens
macht. „Höchstens", nicht „genau": bei `" "` bedient ein einziges Space beide Enden, und erst
dadurch ist die Regel total.

| Quelle | Ergebnis |
| --- | --- |
| `" a  b "` | `a␣␣b` — der doppelte Space bleibt |
| `"  a  "` | `␣a␣` — je ein Rand-Space bleibt |
| `" "` | der leere String |

Das Ergebnis ist ein **Literal** wie eine Zahl auch, kein ausgewerteter Ausdruck — der Match
bleibt seiteneffektfrei (§4.1).

Damit ist auch der **Kommentar** eine gewöhnliche Regel, deren Makro seinen Slot wegwirft:

```
_type CMT string
_rule 95 _pattern _quote _word /* _bind CMT _word */ _end _end   nop
```

Zwei bewusste Grenzen. **Kein Escaping:** der Scan stoppt am ersten Schluss-Delimiter (LL(1), kein
Backtracking), `" a " b "` endet also nach `a`. Wer ein `"` im Text braucht, definiert einen
zweiten Delimiter-Satz (`""" … """`) — eine ProScript-Zeile; Escaping ist in dieser Sprache eine
Grammatikfrage. **Und `_quote` reicht nur so weit wie der Segmenter die Unit gibt:** einzeilig,
ohne `;`, und ohne die Wörter `_end`/`_macro`/`_pattern`/`_opt`/`_rep` im Text, weil die
`_end`-Bilanz blind gezählt wird (§1.3, Ebene 2). Das ist keine Schwäche von `_quote`, sondern das
Restprivileg der Ebenen 0 und 2 — Auflösung über BACKLOG 1–2, dann 8.

### 3.4b Aufgeschobene Slots (`_binddefer`)

`_binddefer <key>` bindet einen Slot **geparst, aber unausgewertet**: der Slot wird ganz normal
geparst — die Präzedenz bestimmt also wie sonst seine Ausdehnung — aber statt des Ergebnisses
bindet der Parser die konsumierte Token-Slice als synthetisches `_macro … _end` (ADR 0019). Der
Slot ist damit immer makro-typisiert, und das Regel-Makro entscheidet, **ob** und **wie oft** der
Operand läuft. Ein bereits explizit geschriebenes `_macro … _end` wird unverändert
durchgereicht — ein `_binddefer`-Slot nimmt also beide Schreibweisen.

Zwei Konstrukte, die ohne ihn nicht ausdrückbar waren:

```
_rule 31 _pattern _bind ACC _word and _binddefer OPD _end   AND_M   ; ACC falsch -> OPD läuft nie
_rule 100 _pattern _word while _binddefer COND _word do _bind BODY _end   WHILE_M   ; COND pro Iteration neu
```

`a and b or c` gruppiert dabei weiter korrekt als `(a and b) or c`: der aufgeschobene Slot parst
bei Regel-Präzedenz 31, `or` (30) bindet ihn also nicht mehr ein. Genau das kann ein roher
Token-Scan nicht leisten — deshalb wird geparst und erst *danach* verpackt.

Gating (beide `BuildError`): der **führende** Slot einer led-Regel kann nicht aufgeschoben werden
(er wird vom Pratt-Loop geparst, bevor die Regel überhaupt feststeht — seine Ausdehnung ist nicht
rekonstruierbar), und `_binddefer` ist innerhalb `_rep` verboten (bräche den flachen
Ein-Wert-pro-Iteration-Vertrag von §3.4).

Preis: die §4.1-Aliasing-Reihenfolge wird bewusst aufgeweicht. Ein aufgeschobener Ausdruck läuft
*nach* dem Binden aller Geschwister-Slots (und ggf. mehrfach), sieht sie also gebunden. Ein
Regel-Makro muss einen `_binddefer`-Slot deshalb **genau einmal** lesen und darf sich nicht darauf
verlassen, dass ein Dict-Key ein `exec` darauf überlebt — `AND_M` schreibt daher
`ACC = exec OPD` und liest das Ergebnis erst *nach* der Aktivierung.

Grenze: ein aufgeschobener Slot als **letztes** Pattern-Element parst bei der Regel-Präzedenz
(`slotPrec`, §2). Bei einer Statement-Regel mit prec 100 lässt das nichts mehr zu — der
`else`-Zweig von `if` braucht deshalb weiterhin ein explizites `_macro … _end`. Das ist eine
Eigenschaft von `slotPrec`, nicht von `_binddefer`. Folgt dem Slot dagegen ein **Terminal**, parst
er beim `loosest` floor (§2) und nimmt auch Zuweisungen auf.

### 3.4c Ausdrucks-Block `{ … }`

Aus `_binddefer` fällt ein Makro-**Literal** ab: der Slot bindet die Slice als Makro, und ein
Regel-Makro, das zu genau diesem Slot-Key reduziert, hebt es in Ausdrucksposition — das
makro-typisierte Gegenstück zu `IDENT_M` bei Klammern.

```
BLOCK_M = #nop
BLOCKLIT_M = _macro BLOCK_M _end
_rule 90 _pattern _word { _binddefer BLOCK_M _word } _end   BLOCKLIT_M
```

`x = { a ++ }` legt ein Makro ab, `exec x` führt es aus — beliebig oft. Weil `}` als Terminal
folgt, greift der `loosest` floor: `{ a = 1 + 1 }` ist gültig.

`{ … }` ist aber **kein** allgemeiner Ersatz für `_macro … _end`. Drei unabhängige Grenzen:
ein aufgeschobener Slot fasst genau **einen Ausdruck**; Core-Ops (`_print 100`) sind **Units**,
keine Ausdrücke; und ein mehrzeiliges `{ … }` überlebt die **Segmentierung** nicht, die rein
lexikalisch ist (§1.3) und `_macro`/`_pattern`/`_opt`/`_rep` als Block-Öffner fest kennt. Für
Statement-Rümpfe bleibt `_macro … _end` die Form. Siehe decisions.md 0020.

### 3.4d Statement-Trenner `:`

EOL ist in Protos nicht das Ende eines *Ausdrucks*, sondern die **Instruktionsgrenze**: die
Unit-Folge ist der Instruktionsstrom, und eine Unit ist die kleinste Einheit, die geparst und
ausgewertet wird. EOL als Terminator zu entfernen würde jede Datei zu einer einzigen Unit machen.
(Bis ADR 0027 kam ein zweites Argument dazu — Sprungziele waren Unit-Indizes. Das ist entfallen;
ob EOL deshalb lockerbar wird, hängt an der lazy Segmentierung, ADR 0028.)

Ein Trenner *innerhalb* einer Unit ist davon unberührt und als Regel definierbar:

```
STMT     = NIL
STMTREST = NIL
SEQ_M = _macro STMTREST _end
_ruleright 0 _pattern _bind STMT _word : _bind STMTREST _end   SEQ_M
```

Zwei Eigenschaften sind erzwungen, nicht gewählt. **Infix, nicht postfix:** eine Postfix-Regel
(`_bind STMT _word :`) endet nach dem `:`; `led_loop` sieht dann eine nud-Regel, bricht die Faltung ab,
und `parse_expr` meldet Resttokens — Verkettung ist so unmöglich. **Präzedenz 0:** der Trenner muss
loser binden als alles andere, sonst wird er in den Operanden der umgebenden Regel gezogen. Deshalb
ist `=` in ProScript auf 10 gerückt (`#jmp` gab es damals noch, es ist mit ADR 0027 entfallen);
läge `=` weiter auf 0, parste es seinen rechten
Slot beim `loosest` floor und läse `x = ( 1 : … )`.

Der Gewinn liegt dort, wo kein Newline hinkann — vor allem in `{ … }` (§3.4c), dessen Slice aus
einer bereits EOL-begrenzten Unit stammt und deshalb nie eines enthalten kann:
`{ i ++ : print i : i ++ }`. Grenze: `:` **trennt, terminiert nicht** — `a : b :` ist ein
ParseError, weil der rechte Operand Pflicht ist. Siehe decisions.md 0021.

### 3.5 Inline `_macro`/`_pattern` als Operand

Ein `_macro`/`_pattern` konnte bisher nicht direkt als Operand/Zuweisungs-RHS stehen — Bauen ist
ein Build-Zeit-Akt (`body_id`-Vergabe, Grammatik-Freeze), das reine, seiteneffektfreie Parsing
(§4.1) hat dafür keine nud. Fix: die Pratt-nud für `_macro`/`_pattern` erfasst nur den rohen
`… _end`-Token-Slice (inkl. Wrapper) plus eine leere Memo-Zelle — Parsing bleibt rein. `eval`
baut den Wert beim ersten Erreichen und **merkt sich ihn** (build-once): jede weitere Aktivierung
desselben Parse-Baum-Knotens (z. B. über eine Rückwärts-Schleife) liefert **dieselbe** Makro-
Identität, statt wie ein benannter `_macro` bei jeder Neuauswertung eine neue zu prägen — eine
bewusste, dokumentierte Abweichung von §4.1 (warmer Rumpf-Parse-Cache in Schleifen). Die
Grammatik-Erfassung friert dabei beim ersten `eval` ein, nicht bei der Textstelle.

Ermöglicht `a = _macro … _end` und `if c then _macro … _end` ohne Vorbindung an einen Key.

---

## 4. Evaluationsmodell — parse-then-eval, Post-Order

Ersetzt das Reduktionsmodell aus v2 §4 (Three-Address-Emission). Die Aliasing-Analyse aus v2 §4.2 bleibt korrekt — die Auflösung wird einfacher.

### 4.1 Pro Unit: erst vollständig parsen, dann evaluieren

`parse(0)` produziert **seiteneffektfrei** einen Parse-Baum (Knoten = Regel + Kind-Ergebnisse). Match schreibt keine Slot-Keys, evaluiert nichts, ruft in verworfenen Pfaden (`_opt`/`_rep`, später PEG) nichts auf — die v2-§4.3-Invariante, unverändert. Erst nach vollständigem Parse läuft `eval` über den Baum.

### 4.2 Eval in Post-Order, Werte statt Temps

```
eval(node):
  vals = [eval(child) für jeden gebundenen Slot]   ; Kinder ZUERST, vollständig
  für (slotkey, v) in zip(slots, vals): mem[slotkey] = v
  result = run_body(node.rule.macro)               ; Aktivierung, §5.3
  return result
```

Weil jedes Kind vollständig evaluiert **bevor** der Elternknoten seine Slot-Keys schreibt, sind `ACC`/`OP` reines Scratch — dieselbe Post-Order-Disziplin wie v2, aber die Ergebnisse fließen als Werte über die Eval-Rekursion statt über gensym-Temps im Dict. `T$`-Temps, Snapshot-Stores und der Buffer entfallen. Trace `3 * ( 28 / 7 )`: DIV-Knoten evaluiert komplett zu 4 (ACC/OP dabei beliebig verwüstet), *dann* schreibt MUL `ACC=3, OP=4` → 12. ✓

> **Caveat — die Invariante deckt nur *geflossene* Werte, nicht bare Key-Operanden.** Ein
> nackter Bezeichner als Operand evaluiert zu `Key k` (verzögerter Deref, §4.4); der Deref
> passiert erst beim Bind, verschränkt mit den Slot-Stores der Geschwister. Ist dieser Key
> selbst ein Slot-Key, klobbert ein früherer Geschwister-Bind ihn vorher. Konkret: `x + ACC`
> bindet den linken Slot `ACC ← x`, *dann* dereferenziert es den rechten Operanden `ACC` — der
> jetzt `x` ist. **Regel für ProScript-/Makro-Autoren: `ACC`/`OP` (die Slot-Keys) dürfen nicht
> selbst als Operand in einer Expression auftauchen, die sie bindet.** Muss ein Makro den alten
> `ACC` als Operand nutzen (z. B. `GT_M`/`LE_M`: `OP - ACC`), rettet es ihn erst in einen
> Hilfs-Key: `TEMP = ACC` · `ACC = OP - TEMP`. Echte gensym-Hygiene für Slot-Namen bleibt v4 (§11).

### 4.3 Ergebnis-Semantik: letzter Nicht-nil-Wert, jetzt dynamisch

Die v2-Regel „das Substitut ist das Reduktionsergebnis des Rumpfs, Effekt-Instruktionen ergeben nil" bleibt — aber statt der statischen `result_key`-Approximation der Spec (zur Installationszeit aus dem letzten Rumpf-Element geraten) gilt sie jetzt **wörtlich zur Laufzeit**: jeder Frame führt ein Result-Register, das jede Nicht-nil-Unit-Auswertung überschreibt; der Frame-Rückgabewert ist sein Endstand. Damit funktioniert die Semantik auch bei Rümpfen mit Branches (der statische Ansatz konnte nur das textuell letzte Element raten). `ASSIGN_M`-Trick (nachgestelltes bare Atom) bleibt gültig.

### 4.4 Bind-Koerzierung: lvalue/rvalue über den Slot-Typ

Mit aktivem `key`-Typ braucht `a = 5` vs. `a + 1` eine Regel: bare Identifier parsen als **`key`-Atom** (kein Lookup beim Parsen — Parse bleibt rein syntaktisch, §7.1). Die Auflösung passiert beim **Bind**, typgesteuert:

- Slot-Typ `key` (z. B. `VAR` in ASSIGN) → bindet den Key **roh**.
- Slot-Typ `value` (z. B. `ACC`/`OP`) → **ein Deref** beim Bind (`mem[key]`); undefinierter Key = Laufzeitfehler.
- Slot-Typ `nil` → roh (beliebig).

Das ist die lvalue/rvalue-Unterscheidung, realisiert im vorhandenen Typ-Guard-Mechanismus — kein neues Konstrukt. `ASSIGN_M = _store _get VAR VAL` schreibt durch den in `VAR` gehaltenen Key: echte Variablen, `a = b = 5` funktioniert ohne Sonderfälle.

---

## 5. Makros als Operative

### 5.1 Definition: Tokenliste + Grammatik-Capture

`_macro … _end` erzeugt einen Wert aus (a) dem **rohen, unausgewerteten** Token-Rumpf und (b) der **aktuellen Grammatik-Version** (O(1)-Snapshot der persistenten Map). Für einen Rumpf gilt damit *die Grammatik der Definitionsstelle* — Closure-Semantik, das Analogon zu lexikalischem Scoping, nur über der Grammatik statt über Variablen. Rümpfe sind voll grammatikbewusst (Direction B als Normalfall): `=`, Arithmetik, Makro-Aufrufe, alles was die Capture-Version kennt.

Zwei Parse-Regimes, beide prinzipiell begründet:

| | Top-Level-Units | Makro-Rümpfe |
|---|---|---|
| Grammatik | **aktuelle** Version (live, inkrementell) | **Capture**-Version (eingefroren) |
| Konsequenz | Selbstentfaltung Zeile für Zeile | deterministischer Re-Parse, Cache invalidiert nie |

### 5.2 Rumpf-Parse: lazy, gecacht

Der Rumpf wird bei der **ersten Aktivierung** mit der Capture-Version geparst (Unit-Segmentierung im Rumpf wie Top-Level: Arität für Core-Ops, `_end`-Bilanz, Zeilen). Cache-Key ist die **Wert-Identität des Makros** (nicht der Name — Namen sind umbindbar) zusammen mit der Capture-Version; da die Version im Wert eingefroren ist, invalidiert der Cache **nie**. Jede weitere Aktivierung läuft auf dem gecachten Parse — funktional identisch zur v2-Kompilierung, nur lazy statt eager.

**Wann genau ein Makro captured** (ADR 0031): ein **Literal** — ein inline `_macro … _end` als Operand — friert die Grammatik ein, unter der sein Quelltext *geparst* wurde; es entsteht genau einmal (memoisiert, §7c), seine Stelle läuft aber beliebig oft, weshalb „bei der Erzeugung" dort kein benennbarer Zeitpunkt wäre. Eine **ausgeführte Definition** (`M = _macro … _end`) friert dagegen die Grammatik ein, die gilt, *wenn sie läuft* — jede Ausführung erzeugt einen neuen Wert, also ist das in sich stimmig. In einem Rumpf heißt das: die Capture-Version eines inline `_macro` ist die des umgebenden Rumpfes.

### 5.3 Aktivierung

Aktivierung (durch `_exec <key>` oder als Regel-Reduktion in §4.2) heißt:

```
push Frame { body-parse, result=nil }
führe die Units des Rumpfs der Reihe nach aus (rekursiv: kann parsen, definieren, aktivieren)
pop; Rückgabewert = Result-Register
```

Der Frame trägt seit ADR 0024–0027 **keinen Instruction Pointer und keine Labeltabelle** mehr — der
Rumpf ist eine Sequenz, es gibt nichts anzuspringen. Was vom Frame-Stack bleibt, ist das Tiefenlimit
und die Identitätskette, die eine `RunError` als Kontext nennt (`in macro#1 <- macro#2 <- top-level`,
ADR 0032).

- `_exec` ist damit **Call, kein Splice** — der v2-Sonderpfad `emit_core_seq`/Splice-Sealing entfällt.
- Slot-Binding macht die Regel-Reduktion (§4.2) *vor* dem Push; `_exec` bindet nichts (Aufrufer setzt Slots selbst) — wie im Prototyp.
- **Rekursion** funktioniert wie bei jeder interpretierten Funktion: ein Makro, dessen Regel zur Capture-Zeit installiert war (oder das sich per `_exec` über seinen eigenen Key ruft), darf sich selbst aktivieren; divergiert nur ohne Abbruchbedingung. Die Expansions-Divergenz des Compile-Modells existiert nicht mehr.
- Makro-ruft-Makro ist der Normalfall, keine P3-Erweiterung.

### 5.4 Hygiene-Status

Slot-Keys sind global und Scratch per Post-Order-Disziplin (§4.2) — das ist Konvention plus Invariante, keine echte Hygiene. Rekursive Makros, die *über einen Aktivierungspunkt hinweg* Zustand in festen Keys halten wollen, müssen ihn selbst retten (Dict-basiert). Echte gensym-Hygiene für Slot-Namen bleibt v4 (§11); Labels sind durch Frames bereits hygienisch (§6).

---

## 6. Kontrollfluss

### 6.1 Zwei strukturierte Schleifen, sonst nichts

Der gesamte Kontrollfluss ruht auf zwei Kern-Instruktionen fester Arität:

```
_whilenot0 <key> <makro>      ; wiederhole, solange key != 0
_whileneg <key> <makro>      ; wiederhole, solange key <  0
```

Die Bedingung ist ein **Key**, kein Makro (ADR 0024): sie wird vor jeder Iteration neu aus dem Dict gelesen. Eine Iteration ist **genau eine Makro-Aktivierung** — derselbe Pfad wie `_exec`, also mit Frame-Push/Pop, Tiefenlimit und Ergebnis-Register-Semantik (§5.3). Die Instruktion selbst reduziert zu `nil`. Null Iterationen sind der Normalfall, wenn der Key die Bedingung schon beim Eintritt verletzt.

Die Polarität ist positiv (ADR 0025): `_whilenot0` liest wie `while key`, nicht invers. Das spart in ProScript an jeder Bedingungs-Auswertung eine Negation.

### 6.2 `break` und die Einmal-Schleife

Es gibt kein `break`-Konstrukt — der Rumpf schreibt einfach den Bedingungs-Key:

```
_whilenot0 i _macro
    _print i
    _sub i 1
    ...                     ; irgendwo: _store i 0  ⇒  Abbruch nach dieser Iteration
_end
```

Aus derselben Mechanik fällt die **Einmal-Schleife** ab: setzt die erste Rumpfzeile den Key auf einen die Bedingung verletzenden Wert, läuft der Rumpf genau einmal. Das ist die Bedingung als Kontrollstruktur — und damit die Basis, auf der ProScript `if`/`else`, die Bool-Primitive und die short-circuit-Logik baut (§9.2). Eine eigene `_ifz`-Instruktion braucht der Kern deshalb nicht (ADR 0026).

Auch Rekursion mit Abbruchbedingung ist so ausdrückbar: der rekursive `_exec` sitzt im Rumpf einer Einmal-Schleife, deren Key die Abbruchbedingung trägt.

### 6.3 Kein nicht-lokaler Ausstieg

Ein Makro-Rumpf ist eine **Sequenz**, keine adressierbare Unit-Folge. Es gibt keinen Instruction Pointer, keine Labeltabelle, keinen `lbl`-Wert und folglich auch keinen Sprung über Frame-Grenzen (ADR 0027). Was damit entfällt: `longjmp`-Semantik, `return` aus tiefer Verschachtelung, Unwind-Hooks. Kontrollfluss verlässt den Frame, in dem er begonnen hat, nur durch das normale Ende einer Aktivierung.

Der Preis ist bewusst bezahlt; der Gegenwert ist strukturell. Ohne Vorwärtssprünge kann kein Code übersprungen werden, ohne Rückwärtssprünge wird keine Unit zweimal erreicht — die Unit-Folge ist damit nicht mehr adressierbar, und genau diese Zirkularität hatte die Segmentierung eifrig und rein lexikalisch gezwungen (§1.3). Sie darf jetzt lazy werden — und ist es auf Top-Level auch: Units werden einzeln gezogen, jede erst dann begrenzt, wenn die vorige fertig ausgewertet ist (ADR 0033). Die Grenzenfindung selbst bleibt vorerst rein lexikalisch; sie *könnte* jetzt aber die Grammatik befragen, und genau daran hängen Delimiter-Tabelle und mehrzeilige Blöcke (ADR 0028, offen — `BACKLOG.md`).

### 6.4 Top-Level-Kontrollfluss

Das Top-Level ist selbst ein Frame; seine Unit-Folge wächst mit dem Lesen und wird **in Lesereihenfolge genau einmal** abgearbeitet. Jede Unit parst mit der Grammatik, die zu ihrem Zeitpunkt gilt (§5.1) — Unit *i* kann also die Regel installieren, die Unit *i+1* braucht. Da keine Unit erneut erreicht wird, gibt es weder eine Re-Parse-Situation noch einen Unit-Cache (ADR 0030).

### 6.5 `_exec` trägt zwei Semantiken

`_exec` unterscheidet nach dem Typ seines Operanden:

- **Makro** → Aktivierung: Frame pushen, Rumpf laufen lassen, Ergebnis-Register zurückgeben (§5.3). Der Rumpf ist unter dem eingefrorenen `cap` geparst (§5.1).
- **String** → **verschachtelter Top-Level**: der Text wird tokenisiert und wie §6.4 getrieben, Unit für Unit parsen-dann-auswerten. Kein Frame-Rumpf, keine Capture.
- **nil** → No-op (ADR 0015), damit ein Regel-Makro einen optionalen Sub-Slot bedingungslos `_exec`en kann.

Die Fallunterscheidung ist verteidigbar, weil Quelltext **keine** Capture hat: er wurde nie an einer Grammatik gebaut. Sie ist trotzdem eine Fallunterscheidung an einem Kopf und steht deshalb hier.

**Warum Import nicht über einen Makro-Rumpf geht** (ADR 0053): ein Rumpf wird bei der ersten Aktivierung *vollständig* segmentiert und unter *einer* eingefrorenen Grammatik geparst (§5.2, ADR 0031). Eine importierte Datei, die eine Regel installiert, sähe sie für ihre eigenen späteren Units nicht — Import wäre auf Dateien beschränkt, die keine Syntax wachsen lassen, also auf den uninteressanten Fall. Nur der Live-Trieb löst das.

Dict, Grammatik und Body-Id-Zähler sind dabei **geteilt, nicht gestapelt**: was die getriebene Quelle installiert, bleibt installiert und gilt auch für die folgenden Units des aufrufenden Stroms. Genau das macht `import` (§9, ProScript-Regel über `_read` + `_exec`) zu mehr als einem Dateikopierer — und heißt zugleich, dass es **keine Idempotenz** gibt: zweimal importiert ist zweimal ausgeführt.

**Fehler behalten ihre Position.** Sobald mehrere Quellen im Spiel sind, ist „Zeile 12" ohne Dateinamen nicht auflösbar; jedes Token trägt deshalb neben seiner Zeile eine Quellenbezeichnung (ADR 0054), die die Fehlerformatierung mit ausgibt. Sie sitzt am Token und nicht am Strom, damit ein lazy geparster Makro-Rumpf sie überlebt — dasselbe Argument, das die Spans ans Token gelegt hat (ADR 0043).

**Und der getriebene Strom kennt seine Datei.** `_exec` sieht nur einen String; der Pfad ist zu dem Zeitpunkt längst weg. Damit ein Fehler in einer importierten Datei nicht bei jedem Import denselben Namen trägt, merkt sich `_read`, aus welcher Datei ein Key seinen String bezogen hat, und `_exec` benennt den Strom danach (ADR 0061). Das ist reine Diagnostik — kein Programm kann die Zuordnung lesen, und sie verfällt, sobald der Key etwas anderes hält.

---

## 7. Formaler Status

### 7.1 Grammatik-Klassifikation

Unverändert: einzelne Regel CF-Produktion; eingefrorene Version eine (per Pratt deterministisch disambiguierte) CFG; das Gesamtsystem eine adaptive Grammatik. Der Parse bleibt **rein syntaktisch** — bare Identifier werden zu `key`-Atomen ohne Dict-Lookup (§4.4), Typen sind Bind-Guards, Regel-Makros sind zur Installationszeit gecaptured (§3.2). Also: Parse-Erfolg hängt pro Version *nicht* am Laufzeit-Dict; nur *welche* Version gilt, ist Laufzeiteffekt.

### 7.2 Wand-Trivialität und die Interpreter-Roadmap

Wand 1998 (*The Theory of Fexprs is Trivial*): sind unausgewertete Operanden first-class beobachtbar, ist die einzige allgemein korrekte Programmäquivalenz die syntaktische Identität — **es gibt im Allgemeinen keine gültigen statischen Optimierungen**. Für die Roadmap heißt das:

- **#1 (dieses Konzept, OCaml, from scratch):** direkter Interpreter, Korrektheit vor Geschwindigkeit. Der bestehende Prototyp wird nicht migriert; Wertemodell, Frames und Cache sind strukturell anders.
- **#3 (JIT):** kann nicht statisch kompilieren, sondern muss **spekulieren und deoptimieren**: Maschinencode wird unter Annahmen erzeugt (Grammatik-Version stabil, Makro-Wert-Identität stabil, Slot-Typen stabil) und mit *Guards* abgesichert; bricht eine Annahme, fällt die Ausführung auf den Interpreter zurück (Deoptimierung — Standardtechnik dynamischer VMs, vgl. JavaScript-Engines). Die eingefrorene Capture-Version pro Makro ist dafür das ideale Guard-Objekt: sie ändert sich nie, nur die Wert-Identität kann wechseln.

### 7.3 Konformitäts-Oracle

Buffer-Diffing (Spec §8) entfällt mit dem Buffer. Oracle-Artefakte jetzt: **End-Dict `D`** (sortiert, mit Typ-Tags), **IO-Trace** (`_print`-Ausgaben in Reihenfolge), optional **Parse-Dumps** pro Unit/Rumpf (Baum + Grammatik-Version) für Parser-Regression. Der Korpus (12 grüne Fälle) wird auf diese Artefakte umgestellt; die Fälle selbst bleiben gültig.

---

## 8. Komplexität

*n* = Programmtokens, *T* = ausgeführte Core-Operationen (per Turing-Vollständigkeit unabhängig von *n*), *m* = Rumpflänge, *r* = Regelanzahl, *k* = Unit-Länge.

| Komponente | naiv | mit Cache |
|---|---|---|
| Tokenisierung + Pre-Scan | O(n), einmalig | — |
| Parse pro Unit (Pratt, head-indiziert) | O(k) | Top-Level: O(1) bei stabiler Grammatik-Version |
| Makro-Aktivierung | O(m) Re-Parse | O(1) amortisiert (Cache invalidiert nie, §5.2) |
| Label-Lookup | O(m) Scan | O(1) (Tabelle memoisiert) |
| Regel-Lookup / Grammatik-Snapshot | O(log r) / O(1) | — |
| Frame-Push/Pop | O(1) | — |

Gesamt **O(n + Σ Erstparses + T)** mit konstantem Overhead pro Schritt — asymptotisch gleichwertig zum v2-Kompilationsmodell; ohne Caching Degradation zu O(n + T·m). Speicher: O(n + Stacktiefe + |D| + Parse-Caches); Grammatik-Versionen sind per Struktur-Sharing fast gratis. Die „Magie der Selbstentfaltung" kostet also weder Berechenbarkeit noch Asymptotik, sondern statische Optimierbarkeit (§7.2) und die strikte Parse-/Laufzeit-Phasentrennung.

---

## 9. ProScript

ProScript ist der Bootstrap: das erste Protos-Programm, das aus dem Kern die Oberflächensprache aufspannt. Es liegt als `examples/proscript.prs` bei den Beispielprogrammen und ist **kein Interpreterbestandteil** — ein Programm lädt es selbst (`_read` + `_exec`, oben), der Interpreter kennt keinen Schalter dafür (ADR 0058). Geführte Lesung: `docs/examples.md`.

Konventionen unverändert (interne Keys GROSS, Makros `X_M`, Labels `X_L`). Änderungen gegenüber v2 §8 sind markiert.

### 9.1 Slot-Keys deklarieren

```
_type ACC value
_type OP  value
_type VAR key               ; key-Typ → VAR bindet roh (lvalue, §4.4)
_type VAL nil
_type LIST listof value     ; Bauslot: coerciert pro Element (§3.4)
_type LSEQ nil              ; Leseslot: coerciert nicht (ADR 0063)
```

Der Typ eines Slot-Keys ist **kein Dokumentationsakt, sondern eine Schranke** — er entscheidet
mit, was der statische Bind-Guard (§4.4) durchlässt. `LIST` und `LSEQ` bezeichnen dieselbe
Sequenz und unterscheiden sich nur in der Richtung: präzise dort, wo gebaut wird, offen dort,
wo gelesen wird.

Die frühere Vorbelegung mit Dummy-Werten (`ACC = 0`, `RUNMACRO = nop`, `LIST = 0`) ist ersatzlos entfallen — sie existierte nur, damit `_bind` einen Typ zu lesen hatte (§3.3). Die Keys bekommen ihren Wert jetzt erst beim Bind.

### 9.2 Makros und Regeln

Arithmetik, NEG, Klammern, Präzedenzen: unverändert wie v2 §8.2/8.3. Geändert:

```
_store ASSIGN_M _macro _store _get VAR VAL VAL _end   ; Durchschreiben (§4.4), bare VAL = Ergebnis
_ruleright 10 _pattern _bind VAR _word = _bind VAL _end      ASSIGN_M   ; 10, nicht 0 — siehe §3
```

Die Bool-Algebra-Regeln aus dem Sprint (`aadff83`) bleiben mechanisch unverändert gültig — sie sind gewöhnliche `_rule`-Regeln und profitieren nur davon, dass Rumpf-Grammatikbewusstsein jetzt Normalfall ist.

Conditionals sind **eine** Regel (§3.4 löst Quirk 1), `then`/`else` nehmen inline `_macro`-Operanden (§3.5):

```
IFELSE_M = _macro
    RUNELSE = true
    _whilenot0 ACC _macro         ; laeuft genau einmal, wenn ACC != 0
        ACC = 0                 ; break
        RUNELSE = false
        _exec IFMACRO
    _end
    _whilenot0 RUNELSE _macro     ; sonst genau einmal der else-Zweig
        RUNELSE = 0             ; break
        _exec ELSEMACRO         ; abwesend (_opt) -> Nil -> _exec Nil = No-op
    _end
_end
_rule 100 _pattern _word if _bind ACC _word then _bind IFMACRO _opt _word else _bind ELSEMACRO _end _end IFELSE_M
```

`_exec` auf `Nil` ist ein No-op (statt Fehler): Schleife und Vergleich können auf einem Makro-Slot
nicht prüfen, ob `_opt` ihn abwesend auf `Nil` gesetzt hat (sie brauchen eine Zahl) — der No-op macht
das unbedingte `_exec ELSEMACRO` für beide Formen sicher.

Listen-Literal via `_rep`/`_bindcollect` (§3.4):

```
LIST_M = _macro LIST _end
_rule 90 _pattern _word [ _rep _bindcollect LIST _end _word ] _end LIST_M
```

`[ 1 2 3 ]` bindet `LIST` als `listof value`, `[ ]` als leere Sequenz desselben Typs. Das Makro
**reduziert zu `LIST`**, wie `IDENT_M` zu `ACC`: das Literal ist ein Ausdruck mit einem Wert, also
direkt bindbar (`S = [ 1 2 3 ]`) und direkt iterierbar. Solange die Sequenz inert war (ADR 0013),
war der Rumpf leer und das Literal deponierte nur — siehe ADR 0045 für die Korrektur und ihre
allgemeine Lehre.

**Zugriff ist ebenfalls Regel, kein Konstrukt.** Lesen und Schreiben sitzen auf `_len`/`_nth`/
`_setnth` und sind drei Zeilen Grammatik:

```
_type LSEQ nil                      ; Leseslot: coerciert NICHT (ADR 0063)
LIST_LEN_M = _macro _len LSEQ _end
_rule 85 _pattern _word lengthof _bind LSEQ _end                              LIST_LEN_M
LIST_GET_M = _macro _nth LSEQ LIST_INDEX _end
_rule 92 _pattern _bind LSEQ _word [ _bind LIST_INDEX _word ] _end            LIST_GET_M
LIST_SET_M = _macro _setnth _get LIST_VAR LIST_INDEX LIST_VAL   LIST_VAL _end
_rule 45 _pattern _bind LIST_VAR _word ( _bind LIST_INDEX _word ) _word = _bind LIST_VAL _end   LIST_SET_M
```

Kein Scratch-Key nötig: der erste Operand *ist* der Slot-Key, und ein Slot hält eine Kopie
(Sequenzen sind persistent, ADR 0037) — `_len LSEQ` überschreibt also den Slot und liefert die
Länge, ohne die Sequenz des Aufrufers anzufassen.

Zwei Details sind erzwungen und nicht Geschmack. Der **Leseslot ist `nil`**, während `LIST` beim
Literal `listof value` bleibt: Präzision gehört dorthin, wo eine Sequenz *gebaut* wird, nicht wo
sie gelesen wird — sonst fallen Strings und Literale aus dem Zugriff (ADR 0063). Und **geschrieben
wird mit runden Klammern**, weil pro Token genau eine led-Regel erreichbar ist; ein Setter auf `[`
würde den Getter nicht ergänzen, sondern löschen (ADR 0062, BACKLOG 14).

**Iteration ist eine Regel, kein Konstrukt** — dieselbe Bewegung, die ADR 0026 für `if` gemacht
hat. Eine Zählschleife aus `_whilenot0` über den beiden Zugriffsregeln, kein neuer Opcode:

```
FOR_M = _macro
    ITID  = 0
    ITREM = lengthof ITSEQ          ; Countdown UND Schleifenkey
    _whilenot0 ITREM _macro
        ITCUR = ITSEQ [ ITID ]
        _store _get ITVAR ITCUR     ; ITVAR ist key-typisiert, hält also den Key (§4.4)
        _exec ITBODY
        ++ ITID
        -- ITREM
    _end
_end
_rule 100 _pattern _word for _bind ITVAR _word in _bind ITSEQ _word do _bind ITBODY _end   FOR_M
```

Zwei Zeilen darin sehen austauschbar aus und sind es nicht. `_whilenot0` **statt `while … do`**:
über `while` geschrieben wäre das Makro kürzer, aber `while` hielte dann seine eigenen Slots für
die ganze Schleife belegt, und jedes `while` im `for`-Rumpf wäre ein verschachteltes `while` —
der Fall, den §9.3 ausschließt. Und `_store _get ITVAR ITCUR` **statt `ITVAR = …`**: eine
Zuweisung bände `ITVAR` selbst als lvalue und schriebe das Element in den Slot statt in `x`.

Weil `string` nur der char-Fall der Sequenz ist (§2), läuft **dieselbe** Regel über Text:
`for c in " abc " do …` liefert Codepoints. Grenze: `for` schachtelt nicht — die Scratch-Keys sind
global, wie bei `ACC`/`OP` (Hygiene ist v4).

**`struct` ist Grammatik, kein Wertkonstruktor**: ein Feld ist eine Regel Name → Index über einer
Sequenz, eine `_rule`-Zeile pro Feld und Richtung.

```
PT_X_M = _macro _nth PVAR 0 _end
_rule 95 _pattern _bind PVAR _word .x _end            PT_X_M      ; lesen:    p .x
SETX_M = _macro _setnth _get SVAR 0 SVAL _end
_rule 20 _pattern _word setx _bind SVAR _word to _bind SVAL _end   SETX_M   ; schreiben: setx p to 5
```

Der Feldname steht **im Head-Terminal** (`.x`, nicht `. x`) — Regeln werden nach ihrem Head
indiziert und ohne Backtracking angewandt (§2), bei geteiltem Head `.` schattete die jüngste
Feldregel alle älteren. Dass `.x` ein einziges Token ist, kostet nichts: getrennt wird nur an
Whitespace (§1.3). Lesen und Schreiben brauchen aus demselben Grund verschiedene Heads.

Increment/Decrement operieren auf einem lvalue (`_bind VAR`, key-typisiert → bindet roh, §4.4).
Pre gibt den neuen, Post den alten Wert zurück:

```
PRE_INC_M  = _macro _add _get VAR 1 _end                           ; ++x -> neuer Wert
POST_INC_M = _macro _store TEMP _get VAR   _add _get VAR 1   TEMP _end   ; x++ -> alter Wert
_rule 91 _pattern _word ++ _bind VAR _end   PRE_INC_M                   ; prefix (nud)
_rule 91 _pattern _bind VAR _word ++ _end   POST_INC_M                  ; postfix (led)
```

Post braucht **hohe** Parse-prec (91): der Key-Guard (§4.2) akzeptiert als lead-slot nur ein
nacktes Atom, also muss `++` direkt an den Bezeichner binden. Prefix (nud) und Postfix (led)
teilen sich den Token `++` konfliktfrei — die nud/led-Rolle folgt aus `pattern[0]`.

Das Zurückschreiben geschieht **sofort** bei Auswertung des Teilbaums (Post-Order, links→rechts),
nicht deferred bis zu einem sequence-point wie in C. Beobachtbar bei Mehrfachreferenz:
`a++ * a` mit `a=5` liefert `5 * 6 = 30` (das zweite `a` liest bereits den erhöhten Wert), nicht
`25`. Das ist bewusst gewählt (wohldefiniert statt C-UB) und **unabhängig** von `_binddefer`
(§3.4b): `_binddefer` verzögert Operanden-*Reads*, hier geht es um Write-Ordering.
Siehe decisions.md 0017.

`exec` hebt das **Ergebnis-Register eines Makros in Ausdrucksposition** — so wird ein
Makro-Resultat speicherbar (`x = exec inc`):

```
RUNMACRO = #nop                                  ; macro-typisiert -> _bind bindet ein Makro
RUN_M = _macro _exec RUNMACRO _end
_rule 95 _pattern _word exec _bind RUNMACRO _end   RUN_M
```

Nötig, weil `_exec` ein Core-Op ist: es *reduziert* zwar bereits zu seinem Ergebnis (Result-
Register), aber Core-Op-Operanden sind flach (`AName`/`ADeref`/`ALit`) und komponieren nicht —
`_store x _exec inc` und `x = _exec inc` sind beide keine gültige Syntax. Der `exec`-Operator
fängt das Ergebnis so ein, wie `a + b` das von `ADD_M` einfängt (Aktivierung → Result-Register).
Komposition ist damit bewusst Aufgabe der Grammatik-Schicht, nicht des Kerns. Siehe decisions.md 0018.

### 9.3 Kontrollfluss aus der Bedingung

`if` und `while` sind keine Kern-Konstrukte, sondern ProScript-Regeln über der Einmal- bzw. echten Schleife (§6.2). Das Muster in seiner kleinsten Form — ein Rumpf, der genau dann einmal läuft, wenn `ACC` nicht 0 ist:

```
_store FLAG 0
_store RUN_M _macro
    _store FLAG 0           ; break: sofort nach dieser Iteration Schluss
    ...                     ; der eigentliche Zweig
_end
_store FLAG _get ACC
_whilenot0 FLAG RUN_M
```

`while … do …` ergänzt das um einen `_binddefer`-Bedingungsslot (§3.4b): der Parser wickelt die nackte Bedingung in ein Makro, das die Schleife pro Iteration neu auswertet und ihr Ergebnis in den Bedingungs-Key schreibt.

**Zwei Konstrukte dürfen sich keinen Rumpf-Slot teilen.** `while` liest seinen Rumpf in *jeder*
Iteration frisch aus dem Dict, ein `if` im Rumpf bindet seinen Rumpf-Slot aber bei *jeder*
Aktivierung neu — teilen sich beide einen Key, führt die Schleife ab der zweiten Runde den
if-Zweig statt ihres eigenen Rumpfes aus und terminiert nicht. Kein Fehler, ein Hänger; deshalb
hat `while` einen eigenen `WBODY_M`. Das ist keine Eigenheit dieser beiden Regeln, sondern die
allgemeine Form der Scratch-Key-Grenze: *jedes* Konstrukt, dessen Slot eine fremde Aktivierung
überleben muss, braucht ihn für sich allein. Welche Verschachtelungen daraus zulässig sind, führt
`docs/examples.md` als Tabelle; die eigentliche Auflösung ist Makro-Hygiene (§11).

---

## 10. Interpreter #1 — Strukturvorgaben (from scratch)

Kein Port des Prototyps. Tragende Strukturen:

- **Grammatik**: persistente Map (OCaml `Map`), Versionen als Werte, Snapshot in Makro-Werten.
- **Frames**: expliziter Stack `{body_id; body; result}` — seit ADR 0027 ohne `ip` und ohne Labeltabelle; Top-Level ist Frame 0 mit wachsender Unit-Folge.
- **Parse-Cache**: `(Makro-Wert-Identität) → Rumpf-Parse` (Version steckt im Wert). Einen Top-Level-Cache gibt es nicht mehr — ohne Rückwärtssprünge wird keine Unit zweimal erreicht (ADR 0030).
- **Werte-ADT**: v2-Spec §1 minus Buffer-Belange und minus `Lbl` (ADR 0027); `Macro of tok list * grammar_version`, dazu `VSeq of ttag * seq` (element-typisiert, ADR 0036).
- Modul-Schnitt sinngemäß wie Spec §10, `emit.ml` entfällt, dafür `frame.ml`.

Erschöpfendes ADT-Matching bleibt das Argument für OCaml: die Element×Rolle×Typ-Kombinatorik ist durch Frames und die Meta-Schicht eher gewachsen.

---

## 11. Offene Punkte / v4

- **Sequenzen sind fertig.** Kern (`_len`/`_nth`/`_setnth`/`_append`), parametrischer Element-Typ,
  `string`, die Literalsyntax via `_quote` (§3.4a) sowie Iteration und `struct` als ProScript-Regeln
  (§9.2) sind **erledigt**. Offen bleibt allein **strukturelle Gleichheit auf der Oberfläche**:
  `==` vergleicht heute Zahlen, nicht Sequenzen.
- **`_struct` / PEG**: geordnete Wahl mit Backtracking; Fallstricke wie v2 §3.7 (Verdeckung, Linksrekursion, beobachtbares Backtracking — Match-Seiteneffektfreiheit §4.1 ist die Vorbereitung).
- **Nicht-lokaler Ausstieg**: `return`/`break` über Frame-Grenzen fehlt seit ADR 0027 ersatzlos. Ein strukturiertes Escape-Handle (statt des alten `lbl`) wäre der Wiedereinstieg; Continuations mit Wiedereintritt lägen dahinter.
- **Echte Makro-Hygiene** für Slot-Keys (Labels stellen sich nicht mehr, es gibt keine, §6).
- **Fehler-Reproduzierbarkeit**: pro Unit die Parse-Version protokollieren (`--parse-dump` tut das bereits).
- **Tokenizer**: `3*(4)` ohne Spaces.
- **Tooling**: Highlighting kennt die Syntax prinzipbedingt nicht; ein „Grammatik-Version-Dump nach ProScript" könnte semi-statisches Highlighting speisen.
- **Lazy Segmentierung / mehrzeilige Blöcke**: der Mechanismus steht (Top-Level zieht Units einzeln, ADR 0033); offen ist nur noch, *woran* eine Grenze erkannt wird — Delimiter-Tabelle, EOL-Status, Quirk-3-Rest (ADR 0028/0020/0023, gesammelt in `BACKLOG.md`).
