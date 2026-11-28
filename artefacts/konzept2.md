# Selbst-erweiternde Rewriting-Sprache — Konzeptpapier (v2)

Eine minimale Sprache, die ihre Oberflächensyntax zur Laufzeit definiert und neu parst. Ein kleiner dictionary-basierter Kern wird über eine Meta-Schicht (`_t`/`_nt`/`_pattern`/`_macro`/`_expr`) in eine benutzer-erweiterbare Syntax gebootstrappt. Gegenüber v1 ist der Default-Parser radikal minimiert; mehr Syntax wandert in die Prelude. Geistesverwandte: Forth (immediate words), Lisp/Racket (Reader-Makros), Pratt-Parser (Operator-Präzedenz), PEG (geordnete Wahl, für später).

Dieses Papier ersetzt v1. Die wesentlichen Änderungen gegenüber v1: `returnkey` gestrichen, `_t`/`_nt`-Reifizierung statt Formklassifikation, flache typgeguardete Grammatik, Reduktion als Three-Address-Emission.

---

## 1. Kernmaschine

### 1.1 Dictionary-Modell

Ein globales Dictionary `mem: key → value`. Kein Stack, keine Frames, keine Locals auf Kernebene — sämtlicher Zustand lebt im Dict. Kommunikation zwischen Makro-Rümpfen läuft ausschließlich über das Dict.

### 1.2 Zwei Instruktions-Tiers

Die Sprache hat zwei klar getrennte Auswertungs-Tiers. Das ist keine Inkonsistenz, sondern die tragende Struktur (vgl. Forth immediate vs. compiled words, Lisp Makro vs. Funktion):

- **Immediate (Meta)** — feuert zur Build-Zeit, baut Werte oder mutiert die Grammatik *sofort*. `_t _nt _ntcollect _pattern _optpattern _reppattern _macro _expr _exprright`. Diese Instruktionen müssen immediate sein, damit `_expr` die Grammatik *zwischen* den Zeilen verändert und die jeweils nächste Zeile bereits mit der erweiterten Grammatik geparst wird.
- **Deferred (Core)** — landet als Core-Op im flachen Buffer und läuft erst in Phase 2. `_store _delete` Arithmetik `_label _brz _brlz` IO.

Konsequenz, die explizit zu halten ist: „alles ist uniforme Reduktion" gilt *nicht*. Es gibt zwei Tiers. Das ist sauber, aber es ist eine bewusste Designaussage, kein Implementierungsdetail.

### 1.3 Token-Klassifikation (lexikalisch fix)

Tokenisiert wird nach Whitespace. Operatoren müssen whitespace-getrennt stehen (`3 * ( 4 )`, nie `3*(4)`; insbesondere `"+"`-artige Mehrzeichen-Terminals brauchen umgebende Spaces). Ein späterer, klügerer Tokenizer kann zusammengeschriebene Sonderzeichen trennen — derzeit out of scope.

Automatisch als `value` geparst: `42 3.14 9e10 0xFF`. Vorzeichen *nicht* — `-7` wird über die Prefix-Regel `NEG` gebootstrappt, nicht lexikalisch.

Die lexikalische Schicht ist fix und liegt *unterhalb* der Reduktionsmaschine. Die Maschine arbeitet auf bereits klassifizierten Tokens und kann unterhalb der Tokengrenze nichts mehr aufbrechen. Was lexikalisch fix ist (Zahlformen, Whitespace-Split) vs. was bootstrappbar ist (alle Operatoren, Klammern, Listen), ist damit eine harte, bewusst gezogene Grenze — nicht durch `_parse` hintergehbar.

### 1.4 Core-Instruktionen

```
Dict
_store  <key> <any>                 key = wert; jeder Typ wird übers Dict angelegt
_delete <key>                       löscht key

Arithmetik (reduzierend, ergeben <value>)
_add  <value> <value>               (int)   A + B
_addf <value> <value>               (float) A + B
        _sub/f _mul/f _div/f _mod _and _or _xor

Branching
_label <key>                        benanntes Label an aktueller Buffer-Position
_brz   <key> <label>                branch nach <label> wenn key == 0
_brlz  <key> <label>                branch nach <label> wenn key < 0

IO
_print <any>
_read  <key>                        key = <eingelesenes wort>
```

Core-Instruktionen haben **feste Arität**. Das ist die Invariante, die separatorfreie Makro-Rümpfe ermöglicht: der Expander segmentiert einen Rumpf ohne Delimiter, weil jede Instruktion ihre Argumentzahl kennt. Meta-Instruktionen mit variabler Länge (`_pattern`, `_macro`, …) werden stattdessen mit `_end` terminiert; deren Schachtelung trägt ein **Callstack** im Interpreter.

### 1.5 Turing-Vollständigkeit

Über 2-Counter-Minsky-Maschine bestätigt: zwei Dict-Keys als Zähler, `_add`/`_sub` für inc/dec, `_brz` für zero-test-and-branch. Genügt.

---

## 2. Typsystem (Basis)

Werte sind getaggt; Typmismatch ist ein Laufzeitfehler. Vieles ist eingeplant, aber noch nicht aktiv — die Base-Instruktionen für Listen/Structs fehlen.

| Typ | Status | Bemerkung |
|---|---|---|
| `nil` | aktiv | Default-Dict-Belegung; steht bei `_nt` für „beliebig" |
| `value` | aktiv | int/float/char/bool als ein uint32; echte Subtypen später bootstrappbar (`_store false 0`, `_store true 1`) |
| `key` | teilw. | key → key im Dict (Pointer), zukünftig |
| `list` | zukünftig | technisch list of `value`; bootstrappt String; braucht neue Base-Instruktionen |
| `struct` | zukünftig | list of list/value; für Typsystem-Erweiterung und OOP |
| `macro` | aktiv | Ergebnis von `_macro` (abstrakt) |
| `pattern` | aktiv | Ergebnis von `_pattern`/`_optpattern`/`_reppattern` (abstrakt) |
| `terminal` | aktiv | Ergebnis von `_t` |
| `nonterminal` | aktiv | Ergebnis von `_nt`/`_ntcollect` |

Default-Dict-Belegung (nil ist nicht bootstrappbar):

```
NIL       -> <nil>
NIL_LIST  -> <list:nil>
```

---

## 3. Parsing-Schicht

### 3.1 Reifizierte Terminale und Nichtterminale

Der zentrale Schritt gegenüber v1: Terminal- und Nichtterminal-Status sind **explizit reifizierte Werte**, nicht aus der Zeichenform abgeleitet.

```
_t <token>            -> <terminal>      matcht genau dieses Token
_nt <key>             -> <nonterminal>   parst rekursiv; Ergebnis wird nach <key> gebunden
_ntcollect <key:list> -> <nonterminal>   wie _nt, sammelt aber über collectkey in eine Liste
```

`_nt` merkt sich zur Pattern-Bauzeit den **erwarteten Typ** (aus dem aktuellen Dict-Typ des Keys) und den **Zielkey**. Der Key muss daher vorbelegt sein (`_store ACC 0`).

Das löst zwei v1-Probleme auf einmal:

1. **Kein Shadowing von Base-Instruktionen mehr.** `_t _add` macht `_add` *lokal in dieser Regel* zum Terminal, ohne die Instruktion programmweit abzuschalten. In v1 deaktivierte ein Operator-Terminal, der zufällig einen Base-Namen trug, diese Instruktion global.
2. **Kein Quoting-Sonderfall für Sonderzeichen.** Terminal-Identität ist „das Token nach `_t`", egal welche Zeichenform. `"+"` braucht keine lexikalische Sonderbehandlung mehr (nur die Whitespace-Trennung aus §1.3).

### 3.2 Pattern-Konstruktoren

```
_pattern    [ <nonterminal> | <terminal> | <pattern> ] _end   -> <pattern>
_optpattern [ … ] _end   -> <pattern>   0..1
_reppattern [ … ] _end   -> <pattern>   0..n  (iterativ)
```

Pattern-Elemente dürfen selbst Patterns sein (Schachtelung); der Callstack trägt die `_end`-Bilanz. `_reppattern` ist iterativ und damit der Ersatz für linksrekursive Listenregeln (siehe §3.7). Das frühere `_parselist` als Sonderinstruktion entfällt — Listen sind komponierte Patterns.

### 3.3 Regel-Installation

```
_expr      <prec> <pattern> <macro>     links-assoziativ (default für Infix)
_exprright <prec> <pattern> <macro>     rechts-assoziativ
```

- `<prec>` — Integer, **höher bindet stärker**. Pflicht.
- Assoziativität über zwei Instruktionsnamen statt Flag-Feld. Nur für **binäre Infix-Regeln (led)** semantisch relevant; bei nud (Prefix/Circumfix) ignoriert.
- `_expr` ist explizit links-assoziativ. Es gibt **keinen** mehrdeutigen bare-Default — Arithmetik nutzt `_expr` (links), `=` nutzt `_exprright`.
- Kein `returnkey` mehr (siehe §4).

`_struct`/PEG ist bewusst noch *nicht* Teil der Oberfläche. Es lohnt erst bei mehreren geordneten Alternativen für dieselbe Kategorie mit Backtracking (Statement-Formen). Einzelne Circumfix-/Listen-Literale sind nud und werden von Pratt erledigt — sie backtracken nie. Ergebnistyp (`list`, Daten) ist orthogonal zur Disziplin (Pratt vs. PEG, Kontrolle): eine Pratt-Regel darf `list` zurückgeben.

### 3.4 nud / led — emergent aus Pattern-Kopf

Dieselbe Token-Identität (`-`) kann prefix oder infix sein; die Rolle ergibt sich aus `pattern[0]`, keine Annotation nötig:

| Rolle | `pattern[0]` | Beispiel |
|---|---|---|
| **led** (Infix/Postfix, linker Operand existiert) | `_nt` (Value-Slot) | `_nt ACC _t + _nt OP` |
| **nud** (Prefix/Circumfix, kein linker Operand) | `_t` (Terminal) | `_t - _nt ACC` |

### 3.5 Flache Grammatik, Typ als Laufzeit-Guard

Bewusste Designentscheidung: `_expr` nennt den **Ergebnistyp der Regel nicht**. Es gibt daher *kein* Bucketing der Regeln nach Ergebnistyp und damit **eine flache Ausdrucksgrammatik**. Der Typ an `_nt ACC` ist ein **Laufzeit-Guard beim Bind**, kein parse-steuernder Dispatch.

Konsequenz: `3 + [ 1 , 2 ]` *parst* — der Typfehler fällt erst, wenn `_add` seine value-Operanden prüft. Das ist kohärent und maximal minimal. Der Preis: kein typgesteuertes Überladen (zwei Regeln gleicher Oberfläche, per Operandentyp getrennt) — derzeit nicht gebraucht.

Diese Entscheidung wird hier explizit festgehalten, weil sie sonst implizit ist und genau die Stelle ist, die bei späterem Überladen-Wunsch beißt. Will man Bucketing doch: Ergebnistyp ans Installer-Feld zurück, oder aus typisierten Base-Instruktionen inferieren.

### 3.6 Slot-Präzedenz — emergent aus Pattern-Struktur

Mit welchem `minPrec` rekursiert ein `_nt`-Slot? Fällt aus der Position:

- **Offener Slot** (rechtestes Element, kein folgendes `_t`) → erbt die Regel-prec. `_nt OP` in ADD, `_nt ACC` in NEG.
- **Delimitierter Slot** (es folgt ein `_t`) → `minPrec 0`, volle Subexpression. `_nt ACC` in `( ACC )`, alle `_ntcollect` in der Liste (`,`/`]` folgen).

Damit ist Prefix-Bindungsstärke über `<prec>` steuerbar, ohne Extra-Feld: `- 2 * 3` mit NEG-prec 3 → offener Slot erbt 3, `*` (prec 2) bindet nicht → `(-2) * 3`. Niedrigere NEG-prec gäbe `-(2*3)`.

### 3.7 Drei Fallstricke (für später, wenn PEG kommt)

- **Geordnete-Wahl-Verdeckung**: `a / a b` matcht nie `a b`. Spezifischere/längere Alternative zuerst registrieren. PEGs Preis für garantierte Eindeutigkeit (statt globaler LL(1)-Konflikteigenschaft).
- **Linksrekursion nur in STRUCT verboten**: EXPR-„Linksrekursion" (led) erledigt Pratt iterativ. STRUCT-Linksrekursion bricht → `_reppattern`/Separator statt linksrekursiver Regeln. Echte LR bräuchte Warth et al. 2008 (out of scope).
- **Backtracking ist beobachtbar**: bei verworfenen Pfaden keine Seiteneffekte. Siehe §4.3 — Match ist seiteneffektfrei, Reduce läuft nur auf dem Gewinner.

---

## 4. Reduktionsmodell — Three-Address-Emission

### 4.1 Kein returnkey, Ergebnis = Reduktion des Makro-Rumpfs

`returnkey` aus v1 ist gestrichen. Mit reduzierender Arithmetik war er nicht nur redundant, sondern aktiv falsch (das Makro schrieb keinen Key mehr, returnkey lieferte den veralteten Inhalt).

Neue Regel: **das Substitut einer Reduktion ist das Reduktionsergebnis des Makro-Rumpfs.** Der Rumpf reduziert links→rechts; Exec-Instruktionen ergeben nil; der Wert des Makros ist der letzte Nicht-nil-Wert. Seiteneffekt-Instruktionen reduzieren also zu nil → keine Substitution.

Beispiele: `ADD_M = _add ACC OP` → der `_add`-Wert. `NOP_M = ACC` (bare key) → ACCs Wert. Assign braucht ein nachgestelltes reduzierendes Atom: `ASSIGN_M = _store VAR VAL VAL` — erst der Store (Effekt, nil), dann bare `VAL` als Ergebnis, damit `a = b = 5` funktioniert.

### 4.2 Die Aliasing-Falle

Slot-Keys (`ACC`/`OP`) sind feste Dict-Keys. Würde die Match-Phase Werte *während* des rekursiven Parsens in diese Keys schreiben und das Makro eager feuern, clobbern verschachtelte Reduktionen einander — exakt der v1-§3.2-Bug. Naiver Trace `3 * ( 28 / 7 )`:

```
MUL bindet ACC=3, dann OP rekursiv:
  ( … ) → ACC=28, OP=7, DIV → ACC=4      ; ACC=3 ist überschrieben
MUL: _mul ACC OP → 4 * 4 = 16            ; falsch, erwartet 12
```

Constant-Folding versteckt den Bug; sobald ein Operand ein Laufzeit-Key ist, kann ohnehin nicht zur Compile-Zeit gefaltet werden. Reduktion **muss Core-Code emittieren, nicht ausführen.**

### 4.3 Die Auflösung

**Reduktion = Three-Address-Emission in Post-Order, ein gensym-Result-Temp pro Knoten. Slot-Keys sind reines Scratch.**

Jeder Reduktionsschritt emittiert in den Buffer:

```
_store ACC <linkesTemp>     ; Slot-Keys ERST hier schreiben
_store OP  <rechtesTemp>
<makrorumpf>                ; Core-Ops
_store T_n ACC              ; Snapshot ins frische Result-Temp
```

Span ← `T_n` (frischer Key, value-slot-fähig). Weil Post-Order linearisiert — ein Knoten beendet load→compute→snapshot, bevor der Elternknoten seine Temps liest — sind `ACC`/`OP` beliebig wiederverwendbar, ohne save/restore. Korrekter Trace:

```
DIV-Knoten:  ACC=28t, OP=7t, _div  → T1
CAPS:                              → T2 (= T1)
MUL-Knoten:  ACC=3t,  OP=T2, _mul  → T3   ✓  3 * 4 = 12
```

Die invariante Disziplin, die alles trägt:

> **Match hält gematchte Werte/Temps auf einem Parser-internen Stack. Slot-Keys werden vom Parser während der Rekursion nie gelesen, sondern nur im atomaren Reduce-Schritt geschrieben — nach vollständigem, seiteneffektfreiem Match.**

Damit sind Aliasing *und* (für `_ntcollect`) Reentrancy gelöst: jede Listen-Reduktion sammelt in ein frisches List-Temp, `COLLECT` ist Scratch → `[ [ 1 ] , [ 2 ] ]` funktioniert ohne Reentrancy-Bug. Die gensym-Maschinerie ist dieselbe wie für Label-Sealing (§5.4), nur auf Result-Temps erweitert.

### 4.4 `_ntcollect`-Einschränkung

Welche Kategorie `_ntcollect` rekursiv parst, steckt im **Element-Typ** der Liste, nicht im Typ `list` selbst. Solange `list` generisch „list of value" ist, ist `_ntcollect` hartcodiert auf „collect value". Sobald Listen einen parametrisierten Element-Typ tragen, fällt das raus.

---

## 5. Ausführungsmodell — zwei Phasen

Index-basierte Sprünge sind mit Makro-Expansion unvereinbar (Expansion verschiebt den Indexraum). Daher strikte Trennung.

### 5.1 Phase 1 — Compile / Expand (top-down)

- Immediate-Instruktionen (`_macro`/`_pattern`/`_expr`/…) feuern sofort, mutieren Grammatik bzw. bauen Werte.
- Normale Zeilen werden mit der *aktuell gültigen* Grammatik geparst und zu Core-Ops expandiert, die in einen flachen Buffer geschrieben werden.
- `_label` emittiert ein benanntes Label an der aktuellen Buffer-Position.

Eine Zeile wird genau dann geparst, wenn ihre Syntax bereits definiert ist — der v1-Pre-Pass-vs-wachsende-Grammatik-Konflikt löst sich auf.

### 5.2 Phase 2 — Run

Der flache Core-Buffer läuft. `_brz`/`_brlz` lösen ihre Label-Namen by-name über den expandierten Stream auf.

### 5.3 Label-Auflösung (lazy, by name)

Labels werden namentlich gegen den fertigen Buffer aufgelöst, nicht über einen Vorab-Index-Scan der Quellzeilen. Forward-Refs funktionieren, Index-Verschiebung durch Expansion ist irrelevant. Result-Temps (§4.3) und Label-gensyms teilen denselben Namensraum-Mechanismus.

### 5.4 Makro-Scope für Labels (Sealing)

Jede Expansion instanziiert die `_label`-Namen ihres Rumpfs zu frischen versteckten Buffer-Labels (gensym); rumpfinterne Branches werden auf diese Instanz umgeschrieben. Folgen:

- Zwei Expansionen → disjunkte Label-Sätze, keine Duplikate.
- **Kein Raussprung**: ein statischer Branch sucht sein Ziel nur im lokalen Scope; fehlt der Name, Compile-Fehler — kein Durchfallen auf globale Labels.
- **Kein Reinsprung**: gensym-Namen sind außen nie sichtbar.

Ein Makro ist damit eine abgeschlossene Kontrollfluss-Box. Bewusst akzeptiert: kein *statischer* Sprung aus einem Makro heraus; Cross-Boundary-Kontrollfluss gehört auf Nutzerebene.

### 5.5 Indirekte (computed) Sprünge — separater Mechanismus

`_jmp` aus der Prelude ist kein statisches Label, sondern register-indirekt (`_brz ZERO JMPTO`, `JMPTO` hält das Ziel). Indirekte Sprünge sind absichtlich unbeschränkt und vom Sealing **nicht** erfasst. Dafür braucht es einen Operandentyp **Buffer-Index als `value`**: ein Label-Name wird zur Link-Zeit zum Index aufgelöst und in `JMPTO` gelegt.

Damit ist der v1-`<label>`-Typkonflikt aufgelöst — **kein** abstrakter First-class-`<label>`-Typ: statische Branches lösen by-name über den Buffer (§5.3), computed Jumps nutzen einen `value` (Buffer-Index). Beide Mechanismen strikt getrennt halten, sonst hebelt `_jmp` die Scope-Garantie unbemerkt aus.

---

## 6. Formaler Grammatik-Status

| Betrachtung | Klasse |
|---|---|
| Einzelne `_expr`-Regel | CF-Produktion `N → (Terminal \| Slot)*` |
| Eingefrorene Momentaufnahme des Regelsatzes | CFG, mehrdeutig |
| Vollständiges, sich mutierendes System | adaptive grammar, **nicht** CF |

Die Mehrdeutigkeit der Momentaufnahme wird *außerhalb* der CFG durch Präzedenz + Assoziativität deterministisch aufgelöst (Pratt), nicht durch Scan-Reihenfolge.

Weil `_nt`-Slots beim Parsen **rein syntaktisch** matchen (kein `mem`-Lookup; der Typ ist Bind-Guard, kein Parse-Dispatch), hängt der Parse-Erfolg nicht am Laufzeit-Dict. Die Momentaufnahme ist echt kontextfrei. Nur dass `_expr` die Produktionsmenge *zwischen* Zeilen ändert, macht das Gesamtsystem adaptiv.

---

## 7. Parse-Algorithmus (eine Funktion)

```
Regel-Objekt: { prec, assoc, pattern, macro,
                role = nud|led aus pattern[0], head = erstes Terminal/Slot-Head }
Rule-Index:   nud: head-Terminal → Regel ; led: head → Regel

parse(minPrec):
  left = nud()                              ; Literal / bare key / nud-Regel per head
  while (r = led-Regel mit peek == r.head und r.prec > minPrec):
     left = emit_reduce(r, left)            ; left ← frisches Temp T_n
  return left

match(r, left?):                            ; SEITENEFFEKTFREI, schreibt keine Slot-Keys
  frame = []
  for el in r.pattern:
     _t t         → expect(t)
     _nt k        → v = parse(slotPrec(el, r)); typecheck(v, typeof k); frame += (k, v)
     _ntcollect k → v = parse(slotPrec(el, r)); frame.collect[k] += v
     _opt p       → versuche p, bei Fail überspringen   (kein reduce)
     _rep p       → greedy solange p matcht              (kein reduce)
  return frame                              ; left besetzt den ersten _nt bei led

reduce(r, frame):                           ; ATOMAR, nach vollständigem Match
  for (k, v) in frame:        emit(_store k v)     ; Slot-Keys jetzt erst (Scratch)
  for (k, vs) in frame.collect: emit build list temp from vs
  emit(macro_body(r))                              ; Core-Ops in den Buffer
  T = gensym()
  emit(_store T <macro_result>)                    ; §4.1: letzter Nicht-nil-Wert
  return T

slotPrec(el, r):
  folgt el ein _t  → 0           (delimitiert, volle Subexpression)
  sonst            → r.prec      (offen, erbt; bei _exprright: r.prec - 1)
```

Phase 1 ruft `parse(0)` pro Top-Level-Statement und schreibt den emittierten Core-Strom in den Buffer.

---

## 8. Prelude

Best practice (nur Prelude): interne Keys GROSS, Makros `X_M`, Patterns implizit (inline), Labels `X_L`.

### 8.1 Slot-Keys vorbelegen

`_nt` snapshottet den Typ seines Keys zur Pattern-Bauzeit, daher Vorbelegung Pflicht.

```
_store ACC 0
_store OP  0
_store VAR 0
_store VAL NIL
_store COLLECT NIL_LIST
_store NEGONE _sub 0 1
```

### 8.2 Makros

```
_store ADD_M    _macro _add ACC OP _end
_store SUB_M    _macro _sub ACC OP _end
_store MUL_M    _macro _mul ACC OP _end
_store DIV_M    _macro _div ACC OP _end
_store NEG_M    _macro _mul ACC NEGONE _end
_store NOP_M    _macro ACC _end                 ; Identität, reduziert zu ACC
_store ASSIGN_M _macro _store VAR VAL VAL _end  ; Effekt + reduzierendes Atom
_store COLLECT_M _macro COLLECT _end            ; reduziert zur gesammelten Liste
```

### 8.3 Regeln und Expressions (höhere prec bindet stärker)

```
_expr      1 _pattern _nt ACC _t + _nt OP _end       ADD_M     ; led
_expr      1 _pattern _nt ACC _t - _nt OP _end       SUB_M
_expr      2 _pattern _nt ACC _t * _nt OP _end       MUL_M
_expr      2 _pattern _nt ACC _t / _nt OP _end       DIV_M
_expr      3 _pattern _t - _nt ACC _end              NEG_M     ; nud (prefix)
_expr      9 _pattern _t ( _nt ACC _t ) _end         NOP_M     ; circumfix
_exprright 0 _pattern _nt VAR _t = _nt VAL _end      ASSIGN_M  ; rechts-assoziativ

; Listen-Literal:  [ value ( , value )* ]?     — nud, Ergebnistyp list
_expr 10 _pattern _t [
           _optpattern
             _ntcollect COLLECT
             _reppattern _t , _ntcollect COLLECT _end
           _end
         _t ] _end                                   COLLECT_M
```

### 8.4 Move (Instruktion, kein Ergebnis)

```
_store MOVTO 0
_store TEMP  0
_store MOV_M _macro _and MOVTO 0 _or TEMP MOVTO _end
_expr 0 _pattern _t #mov _nt TEMP _nt MOVTO _end      MOV_M
```

### 8.5 Jump (indirekt — §5.5)

```
_store JMPTO 0
_store ZERO  0
_store JMP_M _macro _brz ZERO JMPTO _end
_expr 0 _pattern _t #jmp _nt JMPTO _end               JMP_M   ; JMPTO erwartet Buffer-Index
```

### 8.6 Beispiel-Reduktion

```
3 * ( 28 / 7 ) - 10 + 2
_print ACC                   ; 4
```

Höchste Bindungsstärke zuerst: `28 / 7 → 4`; `( 4 ) → 4`; `3 * 4 → 12`; `12 - 10 → 2` (links); `2 + 2 → 4`. Jeder Schritt emittiert über ein frisches Temp (§4.3), referenziell stabil.

Zuweisung rechts-assoziativ: `a = b = 5` parst als `a = ( b = 5 )`.

---

## 9. Offene Punkte / v3

- **`_struct` / PEG**: geordnete Wahl für Statement-Formen mit mehreren Alternativen + Backtracking. Erst einführen, wenn echt gebraucht; Fallstricke §3.7.
- **Parametrisierter List-Element-Typ**: hebt die `_ntcollect`-Hartcodierung (§4.4) auf; Voraussetzung für `string` als `list of char`.
- **List/Struct-Base-Instruktionen**: fehlen; blockieren `list`/`struct`/`key`-Pointer.
- **`_untoken`**: derzeit nur Single-Char (`<token> → <value>`), sonst Laufzeitfehler. Mehrzeichen braucht `list`.
- **Makro-Hygiene**: derzeit nur `_`/GROSS-Konvention; echte gensym-Hygiene für Slot-/Register-Namen später (Result-Temps und Labels sind schon gensym).
- **Fehler-Reproduzierbarkeit**: bei mutierender Grammatik festhalten, welche Grammatik-Version eine Zeile geparst hat. Die Prelude hat eine echte Bootstrap-Ordnungsabhängigkeit (Regel muss vor Erstnutzung stehen).
- **Tooling**: statisches Highlighting kennt die Syntax prinzipbedingt nicht (geteilter Preis der Mächtigkeit).
- **Tokenizer**: zusammengeschriebene Sonderzeichen trennen (`3*(4)`), damit `"+"`-Spacing entfällt.
