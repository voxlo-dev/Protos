# Plan — Datei-I/O, Import & Core-Namen

Date: 2026-08-15
Sprint: `file-io-names`

*Lastenheft* (was & warum), Produkt-/Sprachebene. Erzeugt von `plan`; Eingabe für `spec-design`.
Sprache: Deutsch wie die Schwester-Artefakte `sequences-types/sprint-plan.md` und `konzept.md`,
auf die dieser Plan durchgehend verweist.

## Vision / goal

Protos kann seit `sequences-types` Text als Wert halten — aber Text kommt nur über `_read` von
stdin herein (und selbst der liefert eine Zahl), und heraus kommt gar nichts außer `_print`. Ein
Protos-Programm kann heute nichts lesen, nichts schreiben und nichts nachladen: der Interpreter ist
sprachlich fertig, aber **abgeschlossen von der Welt**.

Dieser Sprint macht ihn feature-complete in dem Sinn, der zählt: eine Datei rein, eine Datei raus,
und — als Kür — Protos-Quelle als Datei nachladbar. Damit hört „die Prelude" auf, *eine* Datei zu
sein, die der Interpreter per CLI-Flag vorschaltet, und wird zu etwas, das ein Programm **selbst
anfordert**. Das ist keine Bequemlichkeit, sondern die Selbsterweiterungs-These einen Schritt
weiter: eine Sprache, die ihre eigene Syntax wachsen lässt, sollte auch selbst bestimmen, *welche*.

Dazu kommt die Namens-Altlast. Der Instruktionssatz ist über vier Sprints gewachsen und trägt
Namen aus Ären, die es nicht mehr gibt — `_whilenz` beschreibt eine Branch-on-Zero-Flag-Semantik,
die mit ADR 0027 gestorben ist; `_expr` installiert keine Expression, sondern eine Regel; `_t`/`_nt`
sind BNF-Vokabular für etwas, das kein Nichtterminal ist. Ein Kern, dessen ganze These Minimalität
ist, kann sich falsche Namen am wenigsten leisten: er hat keine Bibliothek, hinter der sie
verschwinden.

## Scope

**Drin:**

- Datei-I/O: `_read <key> <pfadstring>` und `_write <key> <pfadstring>` — ganze Datei als String
- `_read` (stdin) wird zu `_input` und liefert einen **String** statt einer Zahl
- Import-Bootstrap: `_exec` auf einem String tokenisiert und treibt live; Prelude-Zuckerregel
  `import "…"` darauf
- Core-Renames: `_delete`→`_del`, `_whilenz`→`_whilenot0`, `_whilelz`→`_whileneg`,
  `_expr`→`_rule`, `_exprright`→`_ruleright`, `_nt`→`_bind`, `_ntcollect`→`_bindcollect`,
  `_ntdefer`→`_binddefer`
- Backlog 7: `_t`→`_word`, der `Term`-Wertkonstruktor verschwindet (ein Terminal *ist* ein String)
  und `_word` gilt **in jeder Position**, nicht nur im Pattern
- Quellenidentität in Fehlermeldungen — sobald mehrere Dateien geladen sind, ist „Zeile 12" ohne
  Dateinamen nicht mehr auflösbar
- Korpus-Erweiterung für alles davon

**Explizit raus:**

- **Prelude-Aufteilung in Schichten** — der Mechanismus (`import`) kommt, die Zerlegung von
  `prelude/prelude.prs` in `core`/`arith`/`control`/`text` nicht. Bewusst: das Splitten ändert
  `out.dict` jedes `+prelude`-Korpusfalls und ist reine Umzugsarbeit, die den Import-Mechanismus
  nicht validiert. Ein Korpusfall, der eine Datei importiert, tut das vollständig. → BACKLOG
- `_and`/`_or`/`_xor` → `_bitand`/… — namentliche Kollision mit den logischen `and`/`or` der
  Prelude ist real, aber nicht dringend; bewusst nicht mitgenommen, um den Rename-Blast-Radius
  klein zu halten
- `_unpack` (Backlog 6, riskante Hälfte) — betritt den Parser zur Laufzeit auf einer
  *Token*-Sequenz. `_exec`-auf-String löst das Import-Problem, ohne diese ADR zu brauchen.
  `_unpackmacro` wird durch AD-6 billiger, bleibt aber draußen
- Der Knoten Backlog 1–3 + 8 (Block-Delimiter, EOL, Quirk-3-Rest, `//`) — ein Sprint für sich,
  ADR 0028/0023 sagen wörtlich „should be decided together, not piecemeal"
- Backlog 4 (Makro-Rümpfe parsen live) — genau der Grund, warum Import **nicht** über einen
  Makro-Rumpf geht (AD-3). Bleibt ein eigener Sprint
- Backlog 11 (`_type` löst sich in `_collect <sorte> _slot X` auf) — der Rename in diesem Sprint
  ist bewusst *nur* ein Rename; die Komposition ist eine semantische Änderung. Kosten offen
  benannt: Backlog 11 benennt dieselben drei Köpfe später ein zweites Mal um

## User stories

- Als Protos-Programmierer will ich **eine Datei einlesen und schreiben**, damit ein Programm mit
  Daten arbeiten kann, die es nicht selbst erzeugt hat.
- Als Protos-Programmierer will ich **eine Zeile von stdin als Text** bekommen und selbst
  entscheiden, ob sie eine Zahl ist — statt dass der Kern das für mich rät und sonst abbricht.
- Als Protos-Programmierer will ich **ein anderes Protos-Programm nachladen**, damit ich
  wiederverwendbare Regeln in eine eigene Datei legen kann.
- Als Sprachdesigner will ich, dass die Prelude **nicht mehr privilegiert** ist: was das CLI-Flag
  `--prelude` tut, muss die Sprache selbst ausdrücken können.
- Als Protos-Leser will ich, dass **jeder Core-Name sagt, was er tut**, damit ich den
  Instruktionssatz aus `konzept.md` §1.4 lesen kann, ohne die ADR-Historie zu kennen.
- Als Protos-Programmierer will ich, dass ein Fehler mir sagt, **in welcher Datei** er passiert
  ist, sobald mehr als eine geladen ist.

## Features

- **`_read <key> <pfadstring>`** — liest die ganze Datei als String in `key`. Akzeptanz: eine im
  Korpusfall mitgelieferte Textdatei landet zeichenweise identisch im Dict; eine fehlende Datei
  ist ein `RunError` mit dem Pfad im Text.
- **`_write <key> <pfadstring>`** — schreibt den String aus `key` in die Datei. Akzeptanz:
  `_write` gefolgt von `_read` auf denselben Pfad liefert den Ausgangsstring (Round-Trip).
- **`_input <key>`** — stdin, eine Zeile, als **String**. Akzeptanz: `_input X` gefolgt von
  `_int X` ergibt die Zahl; eine nicht-numerische Zeile ist kein Fehler mehr, sondern ein String.
- **Import** — `_read SRC "lib.prs"` dann `_exec SRC` lädt und führt Protos-Quelle aus, mit voller
  Selbsterweiterung: eine Regel, die die geladene Datei installiert, gilt für die *folgenden* Units
  derselben Datei und für alles danach. Akzeptanz: ein Korpusfall importiert eine Datei, die eine
  Grammatikregel installiert, und benutzt diese Regel anschließend.
- **`import "…"` als Prelude-Regel** — der Zucker über `_read` + `_exec`, kein Core-Support.
  Akzeptanz: `import` steht in keiner Zeile OCaml.
- **Fehler nennen ihre Datei** — die §10-Fehlerspalte trägt neben Zeile und Frame-Kette die
  Quelle. Akzeptanz: ein Fehler in einer importierten Datei nennt deren Pfad, nicht den des
  Hauptprogramms.

## Refactors

- **Core-Namen sagen, was sie tun** — die vollständige Tabelle in AD-5. Nutzerwert: `konzept.md`
  §1.4 wird ohne ADR-Historie lesbar, und die Prelude hört auf, Vokabular aus gelöschten
  Mechanismen zu zitieren.
- **Ein Terminal ist ein String** (Backlog 7, AD-6) — der `Term`-Wertkonstruktor und der
  `TTerm`-Slot-Typ verschwinden aus dem Wertemodell. Nutzerwert: ein Meta-Wert weniger, der
  Bind-Guard bekommt eine Kategorie weniger zu unterscheiden, und `_unpackmacro` (Backlog 6) wird
  danach nahezu geschenkt, weil Token↔String trivial wird.
- **Der stdin-Pfad verliert seine Zahlenlogik** — `int_of_string`-mit-Fallback-auf-`float_of_string`
  ([eval.ml:296](lib/eval.ml#L296)) definiert das Zahlenformat heute als „was die OCaml-Runtime
  zufällig akzeptiert". Mit AD-2 fällt das ersatzlos weg; die Koerzierung macht `_int`/`_float`.

## Architecture & domain decisions

Sechs Entscheidungen. ADR-Nummern ab **0051** (höchste vergebene ist 0050, gegen `decisions.md`
gegengeprüft — vor dem Finalisieren erneut prüfen). ADR **0022**s offener Instruktionssatz bleibt
geschlossen; **Backlog 7** wird von AD-6 aufgelöst.

### AD-1 (→ 0051) — Datei-I/O ist zwei Ops auf ganzen Dateien, keine Handles

`_read <key> <pfadstring>` und `_write <key> <pfadstring>` lesen bzw. schreiben die **ganze** Datei
als String. Keine Handles, keine Streams, kein Öffnen und Schließen.

- **Warum:** ein Handle wäre ein neuer Werttyp (oder eine Int-Tabelle im Interpreter, also
  verstecktes globales Zustandsgerät neben Dict und Grammatik) plus vier Ops statt zwei. Die
  Sequenz ist bereits der Aggregattyp, und eine Datei *ist* ein String — das ist die einzige
  Formulierung, die ohne neues Wertemodell auskommt.
- **Preis, bewusst getragen:** keine großen Dateien, kein zeilenweises Streamen. Für einen
  Interpreter, dessen Dict eine Hashtable im Prozess ist, ist das kein realer Verlust.

### AD-2 (→ 0052) — `_read` (stdin) wird `_input` und liefert einen String

Der Rename ist **erzwungen, nicht kosmetisch**: feste Arität ist die Invariante, die separatorfreie
Segmentierung möglich macht (konzept §1.4, §1.3). `_read <key>` (1 Operand) und
`_read <key> <pfad>` (2 Operanden) können darum nicht derselbe Kopf sein.

Zugleich verliert der stdin-Pfad seine Zahlenkonversion: `_input` liefert die Zeile als String.
String→Zahl macht die schon existierende Operandenform `_int`/`_float` (ADR 0042), die dafür einen
String-Fall bekommt.

- **Warum:** vor `sequences-types` gab es keinen Wert, in dem eine Zeile Text Platz gehabt hätte —
  die Zahlenkonversion war eine Notlösung. Jetzt ist sie eine Typverletzung: `_read` heißt „lies",
  nicht „lies und parse". Backlog 6 hat diesen Rest schon benannt („what remains of it is
  string→number, which `_read` needs anyway") und ihn ausdrücklich **nicht** als Meta-Feature
  eingestuft.
- **Konsequenz:** `_input` kann nicht mehr an „not a number" scheitern. Der Fehler wandert an die
  Koerzierung, wo er hingehört, und wird optional statt unausweichlich.

### AD-3 (→ 0053) — Import ist `_exec` auf einem String, live getrieben

Ein String-Operand von `_exec` wird tokenisiert und wie ein **verschachtelter Top-Level**
getrieben (`drive_frame0`, [eval.ml:339](lib/eval.ml#L339)) — nicht als Frame aktiviert.

- **Warum nicht über einen Makro-Rumpf:** `ensure_body` ([eval.ml:184](lib/eval.ml#L184))
  segmentiert und parst den **ganzen** Rumpf bei der ersten Aktivierung unter dem eingefrorenen
  `cap` (ADR 0031). Eine importierte Datei, die Grammatik installiert, sähe ihre eigenen Regeln für
  spätere Units desselben Rumpfs nicht — Import wäre auf Dateien beschränkt, die *keine* Syntax
  wachsen lassen, also genau auf den uninteressanten Fall. Das zu ändern ist Backlog 4, ein
  eigener Sprint.
- **Warum kein eigener `_load`-Kopf:** ein zusätzlicher Core-Head, der I/O und Ausführung koppelt,
  in einer Sprache, deren These Minimalität ist (ADR 0026). `_read` + `_exec` hält beides getrennt
  und macht Codeladen zu einer Komposition statt zu einem Primitiv.
- **Preis, bewusst getragen:** `_exec` trägt zwei Semantiken — Makro heißt Aktivierung unter
  eingefrorenem `cap`, String heißt Live-Trieb. Das ist verteidigbar: Quelltext hat keine Capture,
  weil er nie an einer Grammatik gebaut wurde. Aber es ist eine Fallunterscheidung am selben Kopf
  und gehört so in `konzept.md` §6.5.
- **Keine Idempotenz:** ein zweimal importiertes File läuft zweimal. Für linear geschichtete
  Preludes ist das kein Problem; ein Load-Once-Register kann nicht auf `_read` sitzen (das muss
  eine Datendatei mehrfach lesen dürfen). Offen, siehe unten.

### AD-4 (→ 0054) — Eine Quelle hat eine Identität, und Fehler nennen sie

Sobald `_exec` fremde Quelle treiben kann, ist die §10-Fehlerspalte unvollständig: „Zeile 12" ohne
Dateinamen ist in einem Programm mit Imports nicht auflösbar. Der Tokenstrom bekommt eine
Quellenbezeichnung, die die Fehlerformatierung mit ausgibt.

- **Anschluss:** ADR 0048 hat aus genau diesem Grund entschieden, Prelude und Quelle als *getrennte*
  Tokenströme zu fahren statt sie zu konkatenieren — damit Zeilennummern etwas bedeuten. Diese
  Entscheidung ist die Fortsetzung: die Zeile bedeutet erst dann etwas, wenn dabeisteht, worin.
- **Reichweite:** die Bezeichnung sitzt am Strom, nicht am Token (ein `line`-Feld hat `tok` schon).
  Ein Makro-Rumpf, der bei Aktivierung geparst wird, muss sie überleben — dieselbe Anforderung, die
  ADR 0043 die Spans ans Token statt in eine Quellentabelle gelegt hat. In der Spec zu klären.

### AD-5 (→ 0055) — Core-Renames, in einem Zug

| heute | neu | Grund |
| --- | --- | --- |
| `_read <key>` | `_input <key>` | AD-2 — Arität kollidiert mit dem Datei-`_read` |
| `_delete` | `_del` | Länge; steht neben `_store` |
| `_whilenz` | `_whilenot0` | „nz" ist Branch-on-Zero-Vokabular aus der `_brz`-Ära (tot seit ADR 0027). Erster Core-Name mit Ziffer — lexikalisch folgenlos, weil auf dem *ersten* Zeichen klassifiziert wird (§1.3) und das `_` ist |
| `_whilelz` | `_whileneg` | dito |
| `_expr` | `_rule` | installiert eine Grammatikregel, keine Expression |
| `_exprright` | `_ruleright` | dito; Assoziativität bleibt vorerst im Namen |
| `_nt` | `_bind` | benennt kein Nichtterminal, sondern die *Handlung*: parse hier und binde an den Key. Verb wie `_store`/`_append`; das interne Gegenstück heißt `slot` ([types.ml:109](lib/types.ml#L109)) |
| `_ntcollect` | `_bindcollect` | „collect" trifft es genauer als ein Mengenwort — gesammelt wird ein *Vorgang*, nicht ein Alles |
| `_ntdefer` | `_binddefer` | behält ADR 0019s Vokabular; „defer" beschreibt den Zeitpunkt, den es tatsächlich verschiebt |
| `_t` | `_word` | AD-6 |

- **Warum jetzt und in einem Zug:** AD-6 fasst die Pattern-Element-Menge ohnehin an. Renames einzeln
  über Sprints zu verteilen heißt, die Prelude und den Korpus mehrfach anzufassen — bei einem
  Projekt, dessen Regressionsnetz *der Korpus* ist, ist ein Umbenennungs-Diff pro Sprint das
  Reviewbare, mehrere sind es nicht.
- **Bewusst nur Rename:** keine Änderung an Semantik oder Arität. Backlog 11 will die `_bind`-Familie
  später in `_collect <sorte> _slot X` zerlegen und benennt zwei der Köpfe damit ein zweites Mal um.
  Das ist der akzeptierte Preis dafür, dass dieser Sprint keine Parser-Komposition anfasst.
- **Blast-Radius:** jeder Name steht in `lib/oracle.ml` (Serialisierung), `lib/build.ml`/`lib/eval.ml`
  (Dispatch), `prelude/prelude.prs`, `docs/konzept.md` §1.4 und in jedem `out.dict`/`out.parse` des
  Korpus. Der Korpus wird **pro Paket** geblesst, nie einmal am Ende.

### AD-6 (→ 0056) — Ein Terminal ist ein String; das Pattern-Element bleibt

Backlog 7 wird aufgelöst, aber in der Form, die ADR 0041 nicht bricht:

- **Der `Term`-Wertkonstruktor und der `TTerm`-Slot-Typ verschwinden.** `_word foo` liefert den
  String `"foo"` in jeder Position. Damit fällt ein Meta-Wert aus dem Modell, das geplante
  `_token` erübrigt sich, und `_unpackmacro` (Backlog 6) wird nahezu geschenkt.
- **„In jeder Position" heißt: `_word` bekommt einen `nud`.** Heute ist `_t` ein reiner Meta-Kopf,
  den der Pratt-Parser nicht kennt — `x = _t moin` scheitert an `trailing token "moin"`, weil `_t`
  als gewöhnliches Wort geschluckt wird und `moin` übrig bleibt. Der `nud` baut über den
  bestehenden `NBuild`-Mechanismus (ADR 0010, wie inline `_macro`) einen String-Literalknoten;
  danach ergibt `x = _word moin` den String `"moin"`. **Ohne diese Hälfte ist die Entscheidung nur
  halb wahr** und der Fehler bleibt stehen — sie ist deshalb Teil von AD-6, nicht optional.
- **Dispatch-Folge, in der Spec zu klären:** `has_meta_block` (ADR 0006/0011) routet eine Unit mit
  Meta-Kopf heute nach `UMeta`. Ein `_word` in Ausdrucksposition muss davon ausgenommen sein,
  genau wie inline `_macro`/`_pattern` es schon sind.
- **Das Pattern-Element bleibt** — als `_word foo` (aus `_t foo`), nicht als nacktes `"foo"`.
  Backlog 7 hatte „ein String im Pattern heißt: matche dieses Terminal" formuliert; das geht nicht:
  Pattern-Rümpfe liest der Meta-Cursor in [build.ml:177](lib/build.ml#L177), nicht der Pratt-Parser.
  String-Literale sind seit ADR 0041 eine **Grammatikregel** (`_quote`), und die Grammatik läuft im
  Meta-Cursor nicht. `"foo"` im Pattern verstünde nur ein Meta-Layer, der `"` wieder lexikalisch
  kennt — genau das Privileg, das ADR 0041 abgeschafft hat.
- **Der Name `_word`, nicht `_str`:** er quotiert genau ein Token; `"…"` besitzt beliebigen Text.
- **Risiko, offen benannt:** `PTerm` sitzt im Rule-Head-Index ([build.ml:245](lib/build.ml#L245),
  [build.ml:250](lib/build.ml#L250)), in den `_opt`/`_rep`-Struktur-Checks
  ([build.ml:200](lib/build.ml#L200), [build.ml:225](lib/build.ml#L225)) und im Match
  ([parse.ml:82](lib/parse.ml#L82)) — die Stelle, an der eine Regression am wenigsten sichtbar ist.
  Backlog 7 nennt genau das als Grund der Zurückstellung. Der Korpus ist hier die Absicherung, nicht
  die Unit-Tests.

## Instruktions-Bilanz

Heute 21 Core-Opcodes. `_write` kommt hinzu, `_read` bekommt seine zweite (Datei-)Form, `_input`
ist der umbenannte stdin-Fall — netto **+1 (21 → 22)**. Kein Opcode für Import (`_exec` erweitert
seinen Operandentyp), keiner für `import` (Prelude-Regel), keiner für String→Zahl (Operandenform).

Der `_t`-Wegfall reduziert das **Wertemodell** um einen Konstruktor, ohne den Opcode-Zähler zu
berühren — die Sorte Minimalität, die dieses Projekt praktiziert (ADR 0026): Arbeit wandert in die
Meta-/Grammatikschicht, nicht in die Disziplin des Nutzers.

## Korpus

- **Datei-Round-Trip** — `_write` dann `_read` auf denselben Pfad, Ergebnis im Dict.
- **Datei fehlt** — `out.error` mit `RunError`.
- **`_input`** — braucht stdin und ist damit im Korpus nur über eine `args`-Erweiterung testbar;
  fällt sonst an die Unit-Tests. In der Spec zu entscheiden.
- **Import mit Grammatikwachstum** — eine importierte Datei installiert eine Regel, das
  importierende Programm benutzt sie. *Der* validierende Fall für AD-3.
- **Import-Fehler** — ein Fehler in der importierten Datei nennt deren Pfad (AD-4).
- **`_word` in Ausdrucksposition** — `x = _word moin` bindet den String `"moin"`; heute ein
  `ParseError`. Der direkte Regressionstest für die zweite Hälfte von AD-6.
- **Renames** — kein eigener Fall; jeder bestehende `+prelude`-Fall ist der Test, weil `out.dict`
  und `out.parse` die Namen tragen. Blessing **pro Paket**.

Schreibende Fälle brauchen eine Aufräumregel und einen Pfad, der nicht ins Repo leckt — der
Korpus-Runner ist ein `dune test`-Gate und muss reproduzierbar bleiben.

## Open questions

1. **Relativ wozu löst ein Pfad auf?** Gegen das aktuelle Arbeitsverzeichnis (einfach, vorhersagbar,
   aber ein importiertes Prelude kann seinen Nachbarn nicht finden) oder gegen die **importierende
   Datei** (komponierbar, aber `_read` weiß nicht, wer es aufgerufen hat — die Information müsste
   an AD-4s Quellenidentität hängen). Empfehlung: mit AD-4 zusammen entscheiden, nicht davor.
2. **Idempotenz beim Import** — heute keine (AD-3). Sobald zwei Dateien dieselbe dritte importieren,
   läuft die zweimal. Braucht dieser Sprint ein Load-Once, oder reicht die dokumentierte Regel
   „Preludes linear schichten"? Empfehlung: dokumentieren, nicht bauen — solange die Prelude nicht
   aufgeteilt ist (bewusst draußen), entsteht kein Diamant.
3. **Schreibrechte im Korpus** — wohin schreibt ein `_write`-Fall, und wer räumt auf? Betrifft den
   Runner in `bin/main.ml`, nicht die Sprache.
