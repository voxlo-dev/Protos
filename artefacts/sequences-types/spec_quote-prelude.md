# Spec — `_quote`, `tok`-Spans & Prelude-Schicht

Date: 2026-08-08 · Status: accepted · Plan: `artefacts/sequences-types/sprint-plan.md`

*Pflichtenheft* für `dynamic-workflow`. Wegwerf-Artefakt: die dauerhafte Wahrheit wandert am
Docs-Schritt nach `konzept.md` / `architecture.md` / `decisions.md`.

Teil **2 von 2** des Sprints. Teil 1 (`artefacts/sequences-types/spec_types-sequences.md`) ist
**done** und liefert die Voraussetzung: `string` ≡ `TSeq TChar` existiert als Typ, hat aber keine
Literalsyntax.

## Goal / problem

Nach Spec 1 entsteht ein String **nur** über `_append` von Codepoints
([corpus/string-as-chars](corpus/string-as-chars/in.src)). Das ist die Lücke, die AD-8 schließt —
und zwar ohne dem Interpreter ein Zeichen vorzubelegen: `"` steht danach in keiner Zeile von
`lib/lex.ml`, die Literalsyntax kommt aus der Grammatik.

Das ist nicht bloß Bequemlichkeit. AD-8s Prinzip lautet, dass sich in Protos *beliebige* Syntax
bootstrappen lassen muss; §1.3 nennt die lexikalische Schicht pauschal „nicht bootstrappbar", was
zu grob ist. Von den vier Ebenen ist nur Whitespace unauflösbar. `"` gehört nicht dazu.

Der Mechanismus stößt dabei auf eine harte Grenze, die AD-8 schon benennt: **ein Tokenstrom kann
Originaltext prinzipiell nicht rekonstruieren.** [lex.ml:65-70](lib/lex.ml:65) vernichtet den
Whitespace in `flush()`, bevor irgendeine Grammatik existiert — `" a  b "` und `" a b "` wären für
immer ununterscheidbar. Deshalb ist der *erste* Teil dieser Spec kein Feature, sondern eine
Datenstruktur-Änderung: das Token muss seinen Quelltext kennen.

Dazu kommt die Prelude-Schicht, die den Sequenz-Kern aus Spec 1 endlich benutzbar macht:
Iteration und `struct`-Feldzugriff — beides ohne einen einzigen neuen Opcode.

## Scope

- **In:** `tok` trägt Rohtext + vorangehenden Trenner · `_quote` als `_end`-geschlossenes
  Pattern-Element · String-Literale und `/* … */`-Kommentare als reine Prelude-Regeln ·
  Iteration als Prelude-Regel · `struct`-Feldzugriff als Prelude-Muster (Korpus-Demo) ·
  ADR 0016 bekommt seinen Endstatus · Korpus für alles davon
- **Out:** `;` aus dem Tokenizer werfen (BACKLOG 8, hängt an 1–2) · grammatikbewusste
  Segmentierung (BACKLOG 1–2) · `_t` → `_word` (BACKLOG 7) · `_unpack`/`_unpackmacro`
  (BACKLOG 6) · Rang-Polymorphie · Makro-Hygiene (v4) · der Bind-Guard aus BACKLOG 9

**Escaping ist bewusst nicht drin.** Der Scan stoppt am ersten Schluss-Delimiter, `" a " b "` endet
also nach `a`. Das ist LL(1) ohne Backtracking und damit dieselbe Disziplin wie `_opt`/`_rep`. Wer
ein `"` im Text braucht, definiert eine zweite `_quote`-Regel mit anderen Delimitern (`""" … """`)
— eine Prelude-Zeile. Escaping ist in dieser Sprache eine Grammatikfrage, kein Interpreter-Feature;
festgehalten als Grenze, ohne Demo-Fall.

## Approach

### 1. Das Token trägt seinen Quelltext (ADR 0043)

```ocaml
type tkind = TNum of num | TWord of string | TNL
type tok = { k : tkind; sep : string; raw : string }
```

- `raw` — der exakte Quelltext des Chunks. Für `TWord w` ist das `w` selbst, für `TNum` ist es
  **nicht** redundant: `1.50` und `1.5` sind derselbe `Flt 1.5`, aber verschiedener Text.
- `sep` — der zusammenhängende Whitespace-Lauf unmittelbar **vor** dem Token. `;`-Kommentartext
  gehört nicht dazu (er wird beim Chunking verworfen, bevor `sep` beginnt).

**Warum am Token und nicht als Offset in eine Quellentabelle** (AD-8, hier nur bestätigt): die
Prelude wird in *eine* Quelle konkateniert ([main.ml:57](bin/main.ml:57)), der REPL tokenisiert pro
Eingabe ([main.ml:155](bin/main.ml:155)), und Makro-Rümpfe werden erst bei erster Aktivierung
geparst (§5.2). Ein Offset zeigte dann in einen längst weggeworfenen String. Am Token übersteht die
Information jedes `Array.sub` in einen Makro-Rumpf ohne Buchführung — und damit auch das
`_ntdefer`-Rewrapping in [parse.ml:106-111](lib/parse.ml:106), das eine geparste Slice in ein
synthetisches `_macro … _end` verpackt. Ein `_quote` innerhalb eines `{ … }`-Blocks rekonstruiert
deshalb korrekt.

**Warum ein Record und nicht `TWord of string * span`:** ~97 Match-Stellen über `lib/`, `bin/` und
`test/`. Als Konstruktor-Argument müsste jede einzelne ein `_` für den Span mitschleppen; als
Record-Feld matcht man weiter erschöpfend auf `t.k` und der Span steht nur da, wo er gebraucht
wird. Die AGENTS.md-Regel (keine `_`-Catch-alls auf zentralen ADTs) bleibt gewahrt — sie gilt für
Konstruktoren, `{ k = …; _ }` verdeckt keine Fallunterscheidung.

Synthetische Tokens (das `_macro`/`_end`-Paar in `defer_wrap`) bekommen `sep = " "` und
`raw = k`. Ein Smart-Constructor `Types.tw : string -> tok` hält das an einer Stelle.

**Verhalten ändert sich nicht.** Das ist das Prüfmittel: nach diesem Paket muss der Korpus
byte-identisch sein — `--bless` darf **null** Diff produzieren.

### 2. `_quote` als Pattern-Element (ADR 0044)

```ocaml
| PQuote of string * slot * string   (* öffnendes Terminal, Slot, schließendes Terminal *)
```

Das Tripel als eigener Konstruktor statt `PQuote of pelem list`: das Gating aus dem Plan (genau ein
Slot, terminal-geführt **und** terminal-gefolgt) ist damit strukturell erzwungen statt zur Laufzeit
geprüft. Was nicht diese Form hat, kommt gar nicht erst durch `read_pelems`.

Oberfläche (bestätigt: `_nt`-Notation, konsistent mit jedem anderen Slot):

```
_type STR string
STR_M = _macro STR _end
_expr 95 _pattern _quote _t " _nt STR _t " _end _end   STR_M
```

**Inhaltsregel.** Inhalt = (Σ über die inneren Tokens von `sep ^ raw`) ++ `sep` des
Schluss-Delimiters, dann **höchstens ein** Whitespace-Zeichen vorn und hinten entfernt.

| Quelle | roher Zwischenraum | Ergebnis |
| --- | --- | --- |
| `" a  b "` | `␣a␣␣b␣` | `a␣␣b` |
| `"  a  "` | `␣␣a␣␣` | `␣a␣` |
| `" "` | `␣` | leer |

„Höchstens", nicht „genau" — bei `" "` bedient ein einziges Space beide Enden. Erst damit ist die
Regel total, wie der Plan sie verlangt (`" "` → der leere String). Der Grund für den Abzug
überhaupt: dieser Whitespace ist der Trenner, der die Delimiter erst zu eigenen Tokens macht.

**Der Match bleibt rein.** Das Ergebnis ist ein `NLit (VSeq (TChar, …))` — ein String-Literal ist
genau so ein Literal wie eine Zahl, und `NLit (Val n)` gibt es seit jeher. Der §4.1-Invariant
(„der Match bindet nichts, wertet nichts aus") ist unberührt; hier wird ein unveränderlicher Wert
konstruiert, kein Zustand berührt. Der Slot wird direkt als `BVal (s, NLit …)` gebunden und
umgeht `guard` — sein Typ ist strukturell bekannt und wurde zur Build-Zeit gegen die Deklaration
geprüft.

**UTF-8:** `String.get_utf_8_uchar` (Stdlib, OCaml ≥ 4.14; hier 5.5) dekodiert den Inhalt zu
Codepoints. Die Gegenrichtung existiert bereits in [oracle.ml:33](lib/oracle.ml:33).

**Build-Gating** (`BuildError` jeweils):
- was nicht exakt `_quote _t <open> _nt <key> _t <close> _end` ist
- der Key ist nicht `string` deklariert
- `_quote` innerhalb `_opt` oder `_rep` (v1: keine Verschachtelung; `walk_opt` erwartet ein
  PTerm-geführtes Sub-Pattern, `walk_rep` einen flachen Rumpf)
- ein `PQuote` als Head eines **led**-Patterns — nur nud, das führende Terminal wird zum Head

**Parse-Gating** (`ParseError`): kein Schluss-Delimiter vor Unit-Ende; ein `TNL` innerhalb des
Quotes (das ist die Segmentierungsgrenze, siehe unten).

**Bekannte Grenze, bewusst akzeptiert** (AD-8): `_quote` reicht nur so weit wie der Segmenter die
Unit gibt. Also einzeilig, ohne `;`, und ohne die Wörter `_end`/`_macro`/`_pattern`/`_opt`/`_rep`
im Text, weil [consume_to_eol](lib/lex.ml:123) blind die `_end`-Bilanz zählt. Das ist keine
Schwäche von `_quote`, sondern das Restprivileg der Ebenen 0 und 2 (BACKLOG 1–2, 8). Ein negativer
Korpus-Fall nagelt die Grenze fest, damit BACKLOG 1 später einen Fall zum Umdrehen hat.

### 3. Prelude-Schicht

**String-Literal und Kommentar** — beide dieselbe Bauart, beide reine Prelude:

```
_type CMT string
NOP_M = _macro _end
_expr 95 _pattern _quote _t /* _nt CMT _t */ _end _end   NOP_M
```

Der Kommentar ist damit eine gewöhnliche Regel, deren Makro den Slot wegwirft. Genau der Payoff,
den AD-8 versprochen hat, und die Vorbedingung für BACKLOG 8 (`;` aus dem Tokenizer werfen).
Er ist ein *Ausdruck*, kein Chunk-Level-Skip — also eine eigene Unit oder ein Operand, nicht
beliebig mittendrin. Solange `;` existiert, ist das kein Verlust.

**Iteration** — über `_whilenz` + `_nth` + `_len`, kein neuer Opcode (AD-5):

```
_type ITVAR  key      ; Schleifenvariable, lvalue
_type ITSEQ  nil      ; die Sequenz
_type ITBODY macro
FOR_M = _macro
    ITIDX = 0
    ITREM = ITSEQ
    _len ITREM                  ; ITREM <- Länge (schreibt in den ersten Operanden, §6.1)
    _whilenz ITREM _macro
        ITCUR = ITSEQ
        _nth ITCUR ITIDX
        _store _get ITVAR ITCUR ; Schleifenvariable schreiben (ITVAR hält den Key)
        _exec ITBODY
        ITIDX = ITIDX + 1
        ITREM = ITREM - 1
    _end
_end
_expr 100 _pattern _t for _nt ITVAR _t in _nt ITSEQ _t do _nt ITBODY _end   FOR_M
```

Zwei Details, die beim Durchrechnen aufgefallen sind und in der Prelude kommentiert gehören:

- **`ITSEQ` muss `nil`-deklariert sein, nicht `listof value`.** Sonst ist `for x in [ 1 2 3 ] do …`
  ein `ParseError`: der statische Bind-Guard hält jeden Regel-Ausdruck für einen Wert (BACKLOG 9).
  `nil` ist der „irgendwas"-Slot mit genau einem Deref — dieselbe Rolle, die `VAL` und `STMT` schon
  spielen. Keine Umgehung des Guards, sondern die Verwendung der Slot-Sorte, die hier passt.
  **Nachtrag aus der Umsetzung:** das ist richtig, aber es war nicht der einzige Blocker.
  `LIST_M` hatte einen **leeren Rumpf** und reduzierte damit zu nil — das Literal deponierte
  seine Sequenz nur in `LIST`. Altlast aus `patterns-inline`, wo die Sequenz noch inert war
  (ADR 0013). Ein `nil`-Slot allein hätte über nil iteriert. Gefixt als eigenes Paket
  (`LIST_M = _macro LIST _end`, analog `IDENT_M`).
- **Schachtelung geht nicht.** `ITIDX`/`ITREM`/`ITCUR`/`ITSEQ` sind globale Scratch-Keys; ein
  `for` im Rumpf eines `for` klobbert sie. Dieselbe Klasse wie die ACC/OP-Aliasing-Regel; echte
  Hygiene ist v4 (§11). Als Grenze dokumentieren, nicht kaschieren.

Ein Skalar hat Länge 1 (AD-5), also läuft `for x in 5 do …` eine Iteration und scheitert dann am
`_nth`. Ebenfalls dokumentiert, nicht abgefangen — „Skalar = Rang 0" soll wählbar bleiben.

**`struct`** — Feldzugriff ist eine Regel Name → Index über einer Sequenz, eine `_expr`-Zeile pro
Feld. Kein Kern-Support, kein neuer Wertkonstruktor. Lesen:

```
_type PVAR nil
FLD_X_M = _macro _nth PVAR 0 _end
_expr 95 _pattern _nt PVAR _t . _t x _end   FLD_X_M
```

Schreiben bekommt eine **eigene Oberfläche**, kein `p . x = 5`: beide Regeln hätten den Head `.`,
und [led_loop](lib/parse.ml:23) nimmt ohne Backtracking die erste — die zweite wäre unerreichbar.
Also eine nud-Regel:

```
_type SVAR key
_type SVAL nil
SET_X_M = _macro _setnth _get SVAR 0 SVAL _end
_expr 95 _pattern _t set _nt SVAR _t . _t x _nt SVAL _end   SET_X_M
```

`_setnth _get SVAR …` schreibt sein Ergebnis in den ersten Operanden zurück, also in den Key, den
`SVAR` hält — die Wertsemantik aus ADR 0037 wird damit für den Aufrufer wieder zur
In-Place-Änderung. Das bleibt Korpus-Demo, nicht Prelude: Feldnamen sind pro Programm verschieden.

### 4. ADR 0016 — Endstatus

**Entscheidung: die permissive Form wird bestätigt**, ADR 0016 geht von `proposed` auf `accepted`.
Das Komma bleibt optionaler Trenner-Zucker; `[ a b ]`, `[ a, b ]` und `[ a, b, ]` bleiben alle
gültig.

Begründung, die im ADR nachzutragen ist: die strikte Form braucht drei Dinge, die alle drei
Neubau sind — ein FIRST-gegatetes Sub-Pattern (unser `_opt` ist für LL(1) bewusst terminal-gegated,
ADR 0014), Konkatenation mehrerer `_ntcollect`-Slots auf einen `dst`
([eval.ml:227](lib/eval.ml:227) lässt heute den letzten gewinnen), und leere Sequenz statt `Nil`
bei abwesendem `_opt`. Das ist ein eigener Sprint. Ihn hier anzuhängen, wäre genau die Sorte
Sprint-Dehnung, gegen die ADR 0022 wörtlich argumentiert — und `_quote` plus die Span-Änderung
füllen diesen Teil bereits.

Der Sprint-Plan hat als Akzeptanz „ADR 0016 bekommt einen Endstatus" formuliert, nicht „wird
strikt". Bestätigen ist eine Auflösung, kein Ausweichen; die Restarbeit steht danach als eigenes
BACKLOG-Item mit den drei benannten Bauteilen.

## Behaviour delta

| vorher | nachher |
| --- | --- |
| Strings entstehen nur aus Codepoints via `_append` | `x = " Hallo "` — Literalsyntax aus der Grammatik |
| Kommentare nur `;` (Chunk-Ebene, im Interpreter verdrahtet) | `/* … */` zusätzlich, als gewöhnliche Prelude-Regel |
| Whitespace ist nach `tokenize` unwiederbringlich weg | jedes Token kennt seinen Rohtext und seinen vorangehenden Trenner |
| Fehlerpositionen gehen nach `tokenize` verloren | Position ist aus den Spans wieder herleitbar |
| Sequenzen sind lesbar, aber nicht iterierbar | `for x in L do …` als Prelude-Regel, kein neuer Opcode |
| Feldzugriff gibt es nicht | `p . x` / `set p . x v` als Regelmuster über einer Sequenz |
| ADR 0016 `proposed` | `accepted` (permissiv), Rest als BACKLOG-Item |

Unverändert: das Wertemodell, die Opcode-Zahl (bleibt 21), `;`, jede bestehende Regel.

## Components

| Datei | Änderung |
| --- | --- |
| [types.ml](lib/types.ml) | `tok` wird Record über `tkind`; Smart-Constructor; `pelem` gewinnt `PQuote of string * slot * string` |
| [lex.ml](lib/lex.ml) | `tokenize` füllt `sep`/`raw`; alle Match-Stellen auf `t.k` |
| [build.ml](lib/build.ml) | `_quote`-Arm in `read_pelems` inkl. Gating; `pattern_has_slot` um `PQuote`; Match-Stellen |
| [parse.ml](lib/parse.ml) | `walk`-Arm für `PQuote` (Scan + Inhaltsregel + UTF-8-Dekodierung); `opt_slots`; Head-Ableitung in `install_rule`; Match-Stellen |
| [oracle.ml](lib/oracle.ml) | `pelem_str` um `PQuote`; Token-Kind-Match |
| [main.ml](bin/main.ml) | Token-Match-Stellen |
| [prelude.txt](prelude/prelude.txt) | String-Literal-Regel, `/* … */`, `for … in … do` |
| `corpus/` | neue Fälle (siehe Verification); alle bestehenden neu blessen, weil die Prelude wächst |

Keine Modulgrenze verschiebt sich — §12 des Interpreter-Specs bleibt wie er ist.

## Strategy

- **Test:** core · **e2e:** no
- **Modules to test:** `lex.ml` (Span-Befüllung, `sep` über Kommentar-Grenzen hinweg) ·
  `build.ml` (`_quote`-Gating, alle vier `BuildError`-Wege) · `parse.ml` (die Inhaltsregel an den
  drei Whitespace-Fällen, leerer String, UTF-8 jenseits ASCII, fehlender Schluss-Delimiter) ·
  plus Korpus als unabhängiges Orakel für die Prelude-Schicht
- **Implementation — technique:** direct
- **Implementation — execution:** subagent-driven (dynamic)

## Implement packages

Reihenfolge ist bindend: A liefert die Datenstruktur, ohne die B nicht existieren kann; C–E setzen
auf B auf. **Commit nach jedem Paket, Korpus nach jedem Paket neu blessen und den Diff lesen.**

1. **`tok` trägt seinen Span** — Record-Umbau, `tokenize` füllt `sep`/`raw`, ~97 Match-Stellen
   compilergeführt nachziehen, Smart-Constructor für synthetische Tokens.
   *Gate: `--bless` produziert null Diff.*
   Files: `lib/types.ml`, `lib/lex.ml`, `lib/build.ml`, `lib/parse.ml`, `lib/oracle.ml`,
   `bin/main.ml`, `test/test_protos.ml`
2. **`_quote` als Pattern-Element** — `PQuote`, Build-Gating, `walk`-Arm mit Inhaltsregel und
   UTF-8-Dekodierung, Head-Ableitung, `pelem_str`. Korpus: `quote-literal`,
   `quote-whitespace`, `quote-reserved` (negativ).
   Files: `lib/types.ml`, `lib/build.ml`, `lib/parse.ml`, `lib/oracle.ml`, `corpus/`
3. **Prelude: String-Literal + `/* … */`** — zwei Regeln in die Prelude. Der Bless-Diff ist hier
   groß aber einförmig (jeder Fall bekommt dieselben neuen Dict-Einträge) — genau deshalb ein
   eigenes Paket. Files: `prelude/prelude.txt`, `corpus/`
4. **Prelude: Iteration** — `for … in … do` plus die dokumentierten Grenzen. Korpus:
   `seq-iteration` (summiert eine Liste), zusätzlich über einen String iterieren.
   Files: `prelude/prelude.txt`, `corpus/`
5. **`struct`-Demo + ADR 0016** — Korpus-Fall `struct-fields` (lesen und schreiben), ADR 0016 auf
   `accepted` mit der Begründung, neues BACKLOG-Item für die strikte Form.
   Files: `corpus/`, `docs/decisions.md`, `BACKLOG.md`

ADR-Nummern: **0043** (`tok` trägt seinen Quelltext), **0044** (`_quote`). Höchste vergebene ist
0042 — vor dem Finalisieren gegen `docs/decisions.md` gegenprüfen, es kann inzwischen eine
dazugekommen sein.

## Acceptance criteria

- [ ] `"` kommt in keiner Zeile von `lib/lex.ml` vor
- [ ] Paket 1 produziert null Korpus-Diff
- [ ] `x = " Hallo "` bindet einen String; `_len` = 5, `_nth … 0` = 72
- [ ] `" a  b "` behält den doppelten Space; `"  a  "` behält je einen Rand-Space; `" "` ist leer
- [ ] `" 1.50 "` liefert den Text `1.50`, nicht `1.5` (der Rohtext-Beweis)
- [ ] ein Literal mit Zeichen jenseits ASCII überlebt Hin- und Rückweg
- [ ] `_quote` auf einem nicht-`string`-deklarierten Key ist ein `BuildError`
- [ ] `_quote` mit fehlendem Schluss-Delimiter ist ein `ParseError`
- [ ] `" _end "` ist ein Fehler — die heutige Segmentierungsgrenze, festgenagelt als negativer
      Korpus-Fall, damit BACKLOG 1 später einen Fall zum Umdrehen hat
- [ ] `/* … */` ist komplett aus der Prelude definiert, ohne jeden Interpreter-Support
- [ ] ein Korpus-Fall summiert eine Liste per `for`, ein zweiter iteriert über einen String
- [ ] `for` fügt dem Kern keinen Opcode hinzu (weiterhin 21)
- [ ] `p . x` liest ein Feld, `set p . x v` schreibt es — kein Kern-Support, kein neuer
      Wertkonstruktor
- [ ] ADR 0016 hat einen Endstatus; die strikte Form steht als BACKLOG-Item mit ihren drei Bauteilen
- [ ] Korpus nach `--bless` handgeprüft, pro Paket einzeln gelesen

## Verification

```bash
dune build && dune test
```

`dune test` fährt beide Netze: die Alcotest-Fälle (98, wachsend) und das Korpus-Gate (27,
wachsend). Nach jedem Paket:

```bash
dune exec bin/main.exe -- --corpus corpus --prelude prelude/prelude.txt --bless
```

`--bless` überschreibt das handfreigegebene Orakel — der Diff **muss** vor dem Commit gelesen
werden (§9). Erwartete Diff-Signaturen, damit jede Abweichung auffällt:

| Paket | erwarteter Diff |
| --- | --- |
| 1 | **keiner** |
| 2 | nur die drei neuen Fälle |
| 3 | in *jedem* Fall dieselben neuen Dict-Einträge (die zwei neuen Regeln + ihre Makros), sonst nichts |
| 4 | dieselbe Einförmigkeit plus die neuen Fälle |
| 5 | nur die neuen Fälle |

Hat ein Diff zwei Erklärungen, war das Paket zu grob geschnitten.

## Open questions

- **`sep` bei `;`-Kommentaren** — der Kommentartext wird beim Chunking verworfen, `sep` ist also
  nur der Whitespace danach. Innerhalb eines Quotes ist der Fall unerreichbar (ein Kommentar läuft
  bis EOL, und EOL beendet die Unit), aber die Invariante gehört in einen Kommentar in `lex.ml` —
  sonst repariert sie irgendwann jemand kaputt.
- **`raw` für `TWord` ist redundant** (immer gleich `w`). Behalten, weil die Rekonstruktion damit
  ein Fold ohne Fallunterscheidung ist; falls Paket 1 zeigt, dass es stört, ist ein
  `raw : string option` die Alternative — Implementierungsfrage.
- **Präzedenz der String-Literal-Regel** — 95 als Primärausdruck vorgeschlagen (wie `exec`). Ob
  ein Literal überhaupt eine Präzedenz *braucht*, entscheidet Paket 3 am konkreten Verhalten.
