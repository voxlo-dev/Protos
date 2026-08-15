# Plan — Sequenzen & Typsystem (Arrays, Strings, `_type`)

Date: 2026-08-04
Sprint: `sequences-types`

*Lastenheft* (was & warum), Produkt-/Sprachebene. Erzeugt von `plan`; Eingabe für `spec-design`.
Sprache: Deutsch wie das Schwester-Artefakt `structured-control/sprint-plan.md` und `konzept.md`,
auf die dieser Plan durchgehend verweist.

## Vision / goal

Listen sind seit dem `patterns-inline`-Sprint **inert**: baubar über `_rep`/`_ntcollect`, bindbar,
druckbar — aber nicht lesbar, nicht schreibbar, nicht iterierbar. Strings fehlen im Wertemodell
vollständig. ADR 0022 hat beides bewusst zu einem eigenen Sprint gebündelt und das Instruktionsset
**offen gelassen**, damit Listen und Strings *gegeneinander* entworfen werden statt nacheinander.

Dieser Sprint löst das ein: **eine** element-typisierte Sequenz, von der `string` der char-Fall ist,
plus das Typsystem-Upgrade, das den Element-Typ überhaupt erst ausdrückbar macht. Der Kern wächst
dabei um **netto zwei Opcodes** (19 → 21), weil vier Float-Varianten als das entlarvt werden, was
sie sind: Koerzierungen, keine Operationen.

Leitlinie ist die Minimalitäts-Sorte, die dieses Projekt tatsächlich praktiziert (ADR 0026): der
Kern schrumpft, indem Arbeit in die **Meta-/Grammatik-Schicht** wandert — nicht, indem sie in
manuelle Disziplin des Nutzers wandert. Iteration, `struct`, Fixgrößen-Allokation und geteilte
Referenzen sind deshalb Prelude, nicht Kern.

## Scope

**Drin:**

- Typsystem-Upgrade: `_type` / declare-once statt last-write-wins
- Numerik-Aufräumung: `_addf`/`_subf`/`_mulf`/`_divf` raus, `_float`/`_int` rein
- Sequenz-Kern: `_len` / `_nth` / `_setnth` / `_append`
- Strings als char-Fall der Sequenz; String-Literale über `_quote` — ein Pattern-Element, **kein**
  Lexer-Eingriff — plus die `tok`-Spans, die es exakt machen
- Prelude-Schicht: Iteration, `struct`-Feldzugriff, strikte Trenner-Syntax (ADR 0016)
- Korpus-Erweiterung für alles davon

**Explizit raus:**

- `_t` → `_word` — Parser-Chirurgie obendrauf auf einen ohnehin großen Sprint; ADR 0022 sagt
  wörtlich „do not stretch this sprint further". → BACKLOG (neues Item 7), zusammen mit
  `_unpackmacro`, das ohnehin darauf aufbaut
- `_unpack` / `_unpackmacro` — BACKLOG Item 6. (`_pack` **entfällt ersatzlos**: es war „quotierte
  Tokens einsammeln", und genau das macht `_quote` — deklariert in der Grammatik statt als
  Core-Head, siehe AD-8)
- Grammatikbewusste Segmentierung — sie würde `_quote` von einzeilig auf beliebig heben, ist aber
  BACKLOG 1–2 mit drei konkurrierenden Mechanismen und hängt an der künftigen Funktionssyntax
- Block-Delimiter, EOL-Lockerung, Quirk-3-Rest — BACKLOG Items 1–3 (ein Knoten, nicht stückweise)
- Pointer / `_alloc`, „alles ist ein Vektor" — verworfen, siehe AD-3 und `konzept.md` §2.1
- Echte Makro-Hygiene, PEG / `_struct`, nicht-lokaler Ausstieg — bleiben v4

## User stories

- Als Protos-Programmierer will ich **über eine Liste iterieren**, ohne dass der Kern ein
  Iterations-Konstrukt kennt, damit die Sprache klein bleibt und ich die Schleife selbst formen kann.
- Als Protos-Programmierer will ich **Text verarbeiten** (Literal, Länge, Zeichen lesen), ohne dass
  dafür ein zweites Instruktions-Set existiert, das nur für Strings gilt.
- Als Protos-Programmierer will ich **benannte Felder** (`p.x`), ohne dass der Kern `struct` kennt.
- Als Protos-Programmierer will ich **Slot-Typen deklarieren** statt sie durch eine Dummy-Zuweisung
  zu erraten, damit die Prelude nicht mit `RUNMACRO = nop` beginnen muss.
- Als Sprachdesigner will ich, dass die **Instruktionszahl beim Wachsen der Sprache sinkt statt
  steigt**, wo immer eine Instruktion sich als Koerzierung entpuppt.

## Features

- **`_type <key> <typ>` — declare-once** — deklariert den Typ eines Keys, statt ihn aus dem
  Live-Dict-Wert zu schnappen (§3.3). Ersetzt die Vorbelegungs-Warze (`RUNMACRO = nop`, `OPD = nop`,
  `LIST = 0`) und macht **parametrisierte Element-Typen** erst ausdrückbar (`listof value`,
  `listof char`). Akzeptanz: die Prelude kommt ohne Dummy-Vorbelegung aus; ein zweites `_type` auf
  denselben Key ist ein `BuildError`.
- **Numerik ohne Typdimension** — `_add`/`_sub`/`_mul`/`_div` promoten wie bisher; die vier
  `f`-Varianten entfallen; `_float x` / `_int x` koerzieren explizit. Akzeptanz: `_divf a b` ist
  durch `_div _float a b` ersetzbar, der Korpus-Fall `compare-matrix` bleibt grün.
- **Sequenz lesen & schreiben** — `_len s`, `_nth s i`, `_setnth s i v`, `_append s v`. Alle
  wertliefernd wie `_add` (Core-Op-Operanden komponieren nicht, ADR 0018 — Ergebnis wird per
  Makro/Regel eingefangen). Akzeptanz: `[ 1 2 3 ]` ist auslesbar, erweiterbar und aktualisierbar.
- **Strings** — `string` ist die Sequenz über Zeichencodes. **Keine** String-Instruktionen:
  `_len`/`_nth`/`_append` gelten unverändert; `_nth` liefert einen int-Codepoint, damit kein
  `char`-Typ nötig wird. Akzeptanz: mit der Prelude-Regel aus AD-8 ist `_len " abc "` = 3 und
  `_nth " abc " 0` = 97.
- **`_quote` — Literale sind gebootstrappt, nicht vorbelegt** (AD-8) — ein Pattern-Element, dessen
  Delimiter aus der Grammatik kommen. Akzeptanz: `"` steht in **keiner** Zeile von `lib/lex.ml`;
  die Prelude definiert die Regel selbst; ein zweites `_pattern` mit `/*`/`*/` liefert Kommentare
  ohne jeden Interpreter-Support.
- **Iteration als Prelude-Regel** — `for x in L do …` o. ä. über `_whilenz` + `_nth` + `_len`.
  Akzeptanz: kein neuer Opcode; ein Korpus-Fall summiert eine Liste.
- **`struct` als Prelude** — Feldzugriff `p.x` ist eine Regel Name → Index über einer Sequenz.
  Akzeptanz: kein Kern-Support, kein neuer Wertkonstruktor.
- **Strikte Trenner-Syntax** (ADR 0016) — löst den `proposed`-Status auf: Komma wird vom optionalen
  Zucker zum echten Trenner, oder die Entscheidung wird bewusst bestätigt. Akzeptanz: ADR 0016
  bekommt einen Endstatus.

## Refactors

- **`VList` wird eine persistente Sequenz** — heute `VList of value list` (types.ml:60), also eine
  OCaml-Liste mit O(n)-Zugriff. Wird auf eine Struktur mit Structure-Sharing umgestellt (dieselbe
  Eigenschaft, die die Grammatik-Map schon hat, §3.1) → `_nth`/`_setnth` in O(log n). Nutzerwert:
  Iteration ist O(n log n) statt O(n²).
- **`ttag` wird parametrisch** — `TList` trägt den Element-Typ, statt ihn zu verschweigen.
  Berührt den Bind-Guard (§4.4) und `_nt`s Typ-Snapshot (§3.3); hängt an `_type`, daher danach.

## Architecture & domain decisions

Sieben Entscheidungen, alle in diesem Chat vorbereitet und bestätigt. ADR-Nummern ab **0034**
(höchste vergebene ist 0033, gegen `decisions.md` gegengeprüft). ADR **0022** wird von AD-3/AD-5
**abgelöst**; ADR **0016** bekommt hier seinen Endstatus.

### AD-1 (→ 0034) — Grunddatentypen: echte `int`/`float`/`string` im Interpreter

Verworfen: **„alles ist ein uint32"**. Es tötet das erschöpfende ADT-Matching, das laut `AGENTS.md`
und §10 *der* Grund für OCaml ist — `Macro`/`Pat`/`NT`/`Key` sind die Substanz der Sprache und
werden ohne Objekttabelle nicht zu Maschinenworten; mit Tabelle ist das uint32 nur ein schlechteres
Tagged Value. Und „Float wird gebootstrapt" heißt Soft-Arithmetik in Prelude-Makros — es bläht genau
das Artefakt auf, das klein und lesbar bleiben muss.

Ebenfalls verworfen: **Strings als `Term`/Token**. `Term` ist semantisch ein Grammatik-Terminal,
ein whitespace-getrenntes Wort ohne Leerzeichen und ohne leere Form. Die Doppelnutzung wäre die
erste Stelle, an der das ADT aufhört zu sagen, was ein Wert *ist*.

### AD-2 (→ 0035) — Arithmetik verliert die Typdimension

`_add`/`_sub`/`_mul` promoten heute schon bei gemischten Operanden (types.ml:38–40); die
`f`-Varianten **erzwingen** nur Float. Das ist eine Koerzierung, keine Operation. Also: vier
Opcodes raus, `_float` und `_int` rein (`_int` wird für Indizes ohnehin gebraucht).
`_divf a b` ≡ `_div _float a b`. Netto −2, und Arithmetik hat danach *keine* Typdimension mehr.

### AD-3 (→ 0036) — Element-typisierte Sequenz statt Pointer

Verworfen: **Pointer + `_alloc`**. Nominell billiger (~3 Opcodes weniger), real teurer: der Dict ist
heute ein *Namensraum* (`key → value`, persistente Map), `_alloc` macht daraus zusätzlich einen
*Adressraum* — zwei disjunkte Speichermodelle, plus Freelist, plus Dangling/Double-Free/Leak als
neue Fehlerklassen. Metadaten bräuchten trotzdem `struct`. Und manuelles `free` in einer Sprache
ohne lokale Variablen (§1.1) und ohne nicht-lokalen Ausstieg (ADR 0027) heißt: jedes `_alloc`
braucht ein handgeschriebenes `_delete` in einem Makro, das nicht einmal früh aussteigen kann.

Verworfen: **„alles ist ein Vektor"** — bereits als dokumentierte Alternative in `konzept.md` §2.1
festgehalten, inklusive des entscheidenden Mechanismus-Arguments (eine Länge am `_store` statt am
Wert überlebt weder Result-Register noch Slot-Bind, §4.2). Übernommen wird davon die
Vereinheitlichung (`string` = char-Fall) und Rang-Polymorphie **als Prelude-Schicht**.

### AD-4 (→ 0037) — Wertsemantik mit Structure-Sharing; Referenz ist ableitbar

`a = b` auf einer Sequenz **teilt keinen mutierbaren Zustand**. `VList` bleibt unveränderlich
(Fortschreibung des Status quo), bekommt aber Structure-Sharing; `_setnth`/`_append` liefern eine
**neue** Sequenz. §1.1 („aller Programmzustand lebt im Dict") und §4.2 („Ergebnisse fließen als
Werte") bleiben damit wörtlich wahr.

**Das entscheidende Argument ist die Asymmetrie der Ableitbarkeit:**

- Wert-Kern → **Referenz ist ein Key.** Protos hat den `key`-Typ mit `_get` bereits first-class
  (§1.4/§4.4). Eine geteilte, mutierbare Sequenz ist ein Dict-Key, der eine Sequenz hält: zwei Keys
  mit demselben Key-Wert aliasen, `_setnth` schreibt durch `_get` zurück, alle Halter sehen es.
  Null Kern-Support, reine Prelude-Regel.
- Referenz-Kern → **Wert braucht eine handgeschriebene Deep-Copy.** O(n)-Schleife, bei
  verschachtelten Sequenzen rekursiv mit Laufzeit-Typprüfung — und `a = b` lässt sich nicht
  automatisch kopierend machen, ohne `ASSIGN_M` selbst umzubauen.

Dieselbe Bewegung wie bei `if` (ADR 0026): der Kern liefert das komponierbare Primitiv, die Prelude
den Komfort.

### AD-5 (→ 0038) — Sequenz-Kern sind vier Opcodes; Iteration und Allokation sind abgeleitet

`_len` · `_nth` · `_setnth` · `_append`. Bewusst **nicht** im Kern:

- **Iteration** — ableitbar als Prelude-Regel über `_whilenz` + `_nth` + `_len` (Muster ADR 0026).
- **`_list <n>`** (Fixgrößen-Allokation) — ableitbar als n-maliges `_append` von `Nil`. Umgekehrt
  ginge es *nicht*: ohne `_append` gäbe es überhaupt kein Wachstum. `_append` ist damit das
  primitivere Konstrukt und ersetzt `_list` im Kern.
- **`_head`/`_tail`** — gestrichen, aus `_nth` + Länge herleitbar.
- **Rang-Polymorphie** (`a + b` elementweise) — Prelude, nicht Kern; sonst zahlten Längen-Matching
  und Broadcasting-Regeln an *jedem* Arithmetik-Opcode.

Offen gehalten: **`_len` auf einem Skalar liefert `1`** statt zu scheitern, damit „Skalar = Rang 0"
später ohne Umbau wählbar bleibt.

### AD-6 (→ 0039) — `string` ist der char-Fall der Sequenz; null String-Instruktionen

`_len`/`_nth`/`_setnth`/`_append` gelten unverändert; `_nth` liefert einen int-Codepoint, also
braucht es keinen `char`-Typ. Die interne Repräsentation darf zweigleisig sein (kompakter String
vs. Sequenz von Werten) — das ist eine Repr-Frage im Sinne von §2 und für die Sprache unsichtbar.

**Korrigiert gegenüber der ersten Fassung:** hier stand, String-Literale seien ein Eingriff in die
lexikalische Schicht und `"` müsse in den Lexer. Das ist zurückgenommen — siehe AD-8. Die Literal-
*Syntax* ist gebootstrappt; `string` als **Typ** bleibt Kern und ist von der Syntaxfrage unberührt.

### AD-7 (→ 0040) — `_type` kommt **vor** der Sequenz-Konsumption

Kein separates Item, sondern die Voraussetzung. `_nt <key>` zieht den erwarteten Typ heute aus dem
aktuellen Dict-*Wert* (§3.3), weshalb die Prelude Slot-Keys vorbelegen muss. Bei parametrisierten
Sequenzen wird das unhaltbar — `NIL_LIST` *wovon*? Declare-once löst Element-Typ und
Vorbelegungs-Warze in einem Zug. Daher Reihenfolge: `_type` → Numerik → Sequenz → Strings → Prelude.

### AD-8 (→ 0041) — `_quote`: Literalsyntax ist gebootstrappt, kein Zeichen ist vorbelegt

Die späteste und folgenreichste Entscheidung des Sprints. Sie kehrt die erste Fassung von AD-6 um.

**Prinzip:** in Protos darf sich *beliebige* Syntax bootstrappen lassen — also darf kein Zeichen im
Interpreter vorbelegt sein. §1.3 nennt die lexikalische Schicht pauschal „nicht bootstrappbar";
das ist zu grob. Vier Ebenen, und nur eine ist unauflösbar:

| Ebene | Zeichen | auflösbar? |
| --- | --- | --- |
| 0 Chunking | Whitespace, `;` | `;` ja · **Whitespace nein** |
| 1 Klassifikation | Ziffer-führt | ja |
| 2 Segmentierung | `\n`, `_end`-Bilanz | ja → BACKLOG 1–2 |
| 3 Parse | keine | — |

Whitespace ist kein Sonderzeichen unter anderen, sondern die Bedingung dafür, dass „Chunk"
existiert. Alles übrige ist Altlast. `"` tritt dieser Menge **nicht** bei.

**Mechanismus:** `_quote` ist ein `_end`-geschlossenes Sub-Pattern analog `_opt`/`_rep`, dessen
Delimiter aus der Grammatik kommen. Es bindet **einen string-Slot**, nicht eine Liste — das
Regel-Makro ist die Identität, die Prelude baut nichts zusammen:

```
_pattern _quote _t " STRING _t " _end   ID_M
```

Verworfen: **`_ntcollect` tokenisierend verallgemeinern.** Zwei unabhängige Gründe.
- Es sammelt heute *geparste Ausdrücke* (§3.4) — `[ a+1 b*2 ]` funktioniert deshalb. Tokenisierend
  gemacht, verlöre es das und bräuchte ein `_untoken`, um es zurückzuholen. `_ntcollect` sammelt
  Ausdrücke, `_quote` sammelt Text: zwei Elemente, zwei Jobs.
- **Ein Tokenstrom kann Originaltext prinzipiell nicht rekonstruieren.** Whitespace wird in
  [lex.ml:74](lib/lex.ml:74) vernichtet, bevor irgendeine Grammatik existiert: `flush()` merkt
  nicht, ob dort ein Space, drei Spaces oder ein Tab stand. `" a  b "` und `" a b "` wären für
  immer ununterscheidbar. Derselbe Argumenttyp wie in §2.1 — Mechanik, nicht Geschmack.

**Deshalb Spans, und deshalb *im Token*.** `_quote` schneidet Originaltext, also muss das Token
seinen Quelltext kennen. Nicht als Offset in eine Quellentabelle: die Prelude wird zwar in *eine*
Quelle konkateniert ([main.ml:57](bin/main.ml:57)), aber der REPL tokenisiert pro Eingabe
([main.ml:155](bin/main.ml:155)) und Makro-Rümpfe werden erst bei erster Aktivierung geparst
(§5.2) — ein Offset zeigte dann in einen längst weggeworfenen String. Das Token trägt seinen
**Rohtext und den vorangehenden Trenner** selbst; damit übersteht die Information jedes
`Array.sub` in einen Makro-Rumpf ohne Buchführung. Nebenertrag: die Fehlerpositionen, die heute
nach `tokenize` verloren gehen, sind wieder da.

**Inhaltsregel:** Inhalt ist der exakte Quelltext zwischen den Delimitern, **abzüglich genau eines
Whitespace-Zeichens an jedem Ende** — das ist der Trenner, der die Delimiter überhaupt erst zu
eigenen Tokens macht. Total und vollständig ausdrucksstark: `" a  b "` → `a  b`, `"  a  "` → `␣a␣`,
`" "` → der leere String.

**Folgen:**
- **`_pack` entfällt ersatzlos.** Es war „quotierte Tokens einsammeln" — als Core-Head wäre es
  selbst wieder ein vorbelegter Mechanismus. BACKLOG 6 schrumpft auf `_unpack`/`_unpackmacro`.
- **`_unword` wird nicht gebraucht.** Es war nur nötig, um die von einem tokenisierenden
  `_ntcollect` weggeworfene Zahl-/Wort-Klassifikation ([classify_chunk](lib/lex.ml:39))
  wiederherzustellen. Was davon bleibt, ist die banale Funktion String→Zahl, die `_read` ohnehin
  braucht — kein Meta-Feature. Es ist **nicht** dasselbe wie `_unpack`: das liegt auf Ebene 3,
  speist den Parser zur Laufzeit und kollidiert mit §1.2. Bleibt BACKLOG 6 mit eigenem ADR.
- **Verworfen: unbekannte Tokens automatisch als String parsen.** Keys entstehen zur Laufzeit durch
  `_store`; ob `foo` ein Key ist, hinge also davon ab, *wann* man hinsieht, und ein `_store foo 1`
  drehte still die Bedeutung jedes späteren `foo` um. Grammatikänderungen sind in Protos
  *deklariert* (`_pattern`) — das wäre eine beiläufige. Dazu würde jeder Tippfehler zu gültigem
  Text. Das berechtigte Ziel dahinter (`_t`/`_word` überflüssig machen) liefert BACKLOG 7
  statisch und ohne Zeitabhängigkeit.

**Bekannte Grenze, bewusst akzeptiert:** `_quote` reicht nur so weit, wie der Segmenter die Unit
gibt. Heute also einzeilig, ohne `;`, und ohne die Wörter `_end`/`_macro`/`_pattern`/`_opt`/`_rep`
im Text, weil [consume_to_eol](lib/lex.ml:118) blind die `_end`-Bilanz zählt. Das ist keine
Schwäche von `_quote`, sondern die Restprivilegien der Ebenen 0 und 2. Auflösungskette:

```
_quote                  → einzeilig, ohne Reservewörter, ohne ;
+ BACKLOG 1–2           → beliebiger Text außer ;
+ ; aus dem Tokenizer   → beliebiger Text; /* … */ ersetzt ; als Kommentar
```

## Instruktions-Bilanz

| Posten | Δ |
| --- | --- |
| `_addf` `_subf` `_mulf` `_divf` raus | −4 |
| `_float` `_int` rein | +2 |
| `_len` `_nth` `_setnth` `_append` rein | +4 |
| Strings, `char`, `struct`, Iteration, `_list`, Rang-Polymorphie | ±0 (abgeleitet) |
| String-Literale, Kommentare (`_quote`, AD-8) | ±0 (Pattern-Element, kein Opcode; `_pack` entfällt) |
| **19 → 21** | **+2** |

`_quote` steht bewusst *nicht* in dieser Tabelle als Posten: es ist ein Pattern-Element neben
`_opt`/`_rep`, kein Opcode. Die Meta-Schicht wächst um eins, der Kern nicht — genau die Bewegung,
die ADR 0026 als die richtige Minimalitäts-Sorte benennt.

## Korpus

Neue Fälle mindestens für: Sequenz lesen/schreiben/anhängen, Iteration über eine Liste,
`struct`-Feldzugriff, `_type`-Doppeldeklaration (negativ, `BuildError`), `_float`/`_int`-Koerzierung.

Für AD-8 eigene Fälle, weil dort die Regressionen unsichtbar wären: Literal + `_len`/`_nth`;
**Whitespace-Treue** (`" a  b "` behält den doppelten Space, `" "` ist leer, `"  a  "` behält je
einen Rand-Space); ein `/* … */`-Kommentar, komplett aus der Prelude definiert; und negativ ein
Reservewort im Quote (`" _end "`), das die heutige Segmentierungsgrenze festnagelt, damit BACKLOG 1
später einen Fall zum Umdrehen hat. Bestehende Fälle, die `_addf` & Co. benutzen, wandern
auf die Koerzierungsform — `--bless` nur mit Handreview (§9).

## Open questions

- **Repräsentation der persistenten Sequenz** — RRB-/Vektor-Trie vs. etwas Einfacheres. O(log n) ist
  das Ziel, aber die konkrete Struktur ist eine `spec-design`-Frage, keine Sprachfrage.
- **Namensgebung** — `_setnth`/`_append` sind Arbeitstitel; `_nth` ist gesetzt (steht schon so in
  §11). Falls die Sequenz sprachlich „Vektor" statt „Liste" heißen soll, ist das hier zu klären,
  bevor es in Korpus und Prelude einzieht.
- **Element-Typ-Tiefe** — reicht `listof value` (eine Ebene), oder muss `listof listof value`
  ausdrückbar sein? Betrifft `_type`s Grammatik, nicht den Sequenz-Kern.
- **`_quote`-Gating** — welche `BuildError`s erzwingt `build_pattern`? Vorschlag: genau ein Slot,
  terminal-geführt *und* terminal-gefolgt (beide Delimiter Pflicht), keine Verschachtelung, nicht
  innerhalb `_rep`. Analog zu den bestehenden Regeln in [build.ml:118](lib/build.ml:118) —
  Implementierungsfrage, keine Sprachfrage.
- **Kein Escaping in `_quote`** — der Scan stoppt am ersten Schluss-Delimiter, `" a " b "` endet
  also nach `a`. Bewusst so (LL(1), kein Backtracking); zu bestätigen, ob das für v1 reicht oder
  ob die Prelude einen zweiten Delimiter-Satz definieren soll (`""" … """`).
