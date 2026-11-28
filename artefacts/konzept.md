# Selbst-erweiternde Dict-Sprache — Konzeptpapier

Eine minimale Sprache, die ihre eigene Oberflächensyntax zur Laufzeit definiert und neu parst. Ein kleiner stack-/dictionary-basierter Kern wird über drei Meta-Instruktionen (`#macro`, `#parse`, `#expr`) in eine benutzer-erweiterbare Syntax gebootstrappt. Geistesverwandte: Forth (immediate words), Lisp/Racket (Reader-Makros, `#lang`), Raku (mutierbare Grammatiken).

---

## 1. Kernmaschine

### 1.1 Dictionary-Modell

Ein globales Dictionary `mem: key → value`. Es gibt keine Stacks, Frames oder lokalen Variablen auf Kernebene — jeder Zustand lebt im Dict.

### 1.2 Token-Klassifikation

Tokenisiert wird **nach Whitespace**. Operatoren müssen daher whitespace-getrennt stehen (`3 * ( 4 )`, nicht `3*(4)`) — wie in Forth. Jedes Token fällt in genau eine von vier Klassen:

| Klasse | Form | Value-Slot-fähig |
|---|---|---|
| Int-Literal | `42`, `-7` | ja |
| Float-Literal | `3.14` | ja |
| String-Literal | `"…"` | ja |
| Key | `[A-Za-z_][A-Za-z0-9_]*` oder `<…>` | ja |
| **Terminal** | enthält Sonderzeichen (`+`, `(`, `++`, `#jmp`, …) | **nein** |

Die ersten vier Klassen können einen Value-Slot einer Parse-Regel besetzen. **Terminals** können das nie — sie matchen ausschließlich gegen die `"…"`-Elemente einer Regel. Damit ist es unmöglich, dass `(` jemals `mem["("]` auslöst; es gibt keine reservierten Tokens, die Partition ergibt sich rein aus der Zeichenform.

Wichtige Konsequenz: Ein Key in einem Value-Slot wird beim **Parsen nur syntaktisch** akzeptiert (gültiger Identifier), nicht im Dict nachgeschlagen. Die Auflösung zu einem Wert passiert erst bei der Makro-Ausführung. Damit ist Parsen vom Laufzeit-Dict entkoppelt (siehe §6).

### 1.3 Core-Instruktionen

Alle Core-Instruktionen haben **feste Arität**. Das ist die Invariante, die separatorfreie Einzeiler-Makros (§2.1, Kurzform) erst ermöglicht; die Block-Form braucht sie nicht (Newline-getrennt).

```
#str   <key> ( <key> | literal )    key = wert
#del   <key>                         löscht key
#mark  <key>                         benanntes Label an aktueller Buffer-Position
#add   <key> ( <key> | literal )     A = A + B   (int)
#addf  <key> ( <key> | literal )     A = A + B   (float)
       sub/f, mul/f, div/f, mod, and, or, xor
#brz   <key> <to>                    branch nach <to> wenn key == 0
#brlz  <key> <to>                    branch nach <to> wenn key < 0
#print <key>
#read  <key>
```

Sprungziele `<to>` sind **Label-Namen** (resolved zur Link-Zeit, §5.3), nicht mehr roh Zeilenindizes.

### 1.4 Turing-Vollständigkeit

Bestätigt über Simulation einer 2-Counter-Minsky-Maschine: zwei Dict-Keys als Zähler, `#add`/`#sub` für inc/dec, `#brz` für zero-test-and-branch. Inkrement, Dekrement-bei-Nichtnull und Verzweigung bei Null genügen.

---

## 2. Meta-/Erweiterungsschicht

### 2.1 `#beginmacro` / `#macro`

Ein Makro ist eine benannte Sequenz von Instruktionen, ohne Argumente und ohne Rückgabewert — sämtliche Kommunikation läuft über das zentrale Dict.

**Block-Form (kanonisch):**

```
#beginmacro <name>
    <instr>
    <instr>
    …
#endmacro
```

Der Rumpf besteht aus gewöhnlichen Zeilen zwischen `#beginmacro` und `#endmacro`. Jede Rumpfzeile wird mit der **aktuell gültigen Grammatik** geparst und rekursiv expandiert. Damit darf eine Rumpfzeile selbst ein bereits definiertes Makro oder eine Custom-Instruktion aufrufen — **verschachtelte Expansion**. Newlines trennen die Instruktionen; arität-basierte Segmentierung entfällt.

**Einzeiler-Kurzform (Sugar):**

```
#macro <name> <body…>          body bis Zeilenende
```

Äquivalent zu einem einzeiligen Block, praktisch für triviale Rümpfe. Mehrere Core-Instruktionen stehen separatorfrei in einer Zeile; die Segmentierung greift auf die Fixe-Arität-Invariante (§1.3) zurück. Diese Kurzform ist deshalb auf fixe-Arität-Core-Instruktionen beschränkt — mehrzeilige oder verschachtelte (Custom-Instruktion aufrufende) Rümpfe gehören in die Block-Form.

```
#macro addM #add _acc _op            ; Kurzform, fixe-Arität-Core
#beginmacro movM                     ; Block-Form
    #and _movto 0
    #or  _temp _movto
#endmacro
```

**Rekursion / Terminierung:** Rumpfzeilen referenzieren nur *bereits definierte* Makros (top-down, §4.1) — Zyklen sind unmöglich, die Expansion terminiert garantiert. Lexikalisch verschachtelte *Definitionen* (`#beginmacro` im Rumpf eines `#beginmacro`) sind in v1 nicht erlaubt; das erste `#endmacro` schließt den Block. (Verschachtelte *Aufrufe* sind erlaubt und der eigentliche Gewinn der Block-Form.)

### 2.2 `#parse` / `#parseright`

```
#parse      <name> <prec> <pattern…>     ; links-assoziativ (default)
#parseright <name> <prec> <pattern…>     ; rechts-assoziativ
```

- `<prec>` — Präzedenz als Integer. **Höher bindet stärker.** Pflichtfeld für jede Regel, die einen Operator-Token einführt.
- `<pattern…>` — Folge aus Value-Slots (`<key>`/Literal) und Terminals (`"token"`).
- Assoziativität wird über zwei Instruktionsnamen statt über ein Flag-Feld ausgedrückt (`#parse` = links, `#parseright` = rechts). Sie ist nur für **binäre Infix-Regeln** semantisch relevant; bei Prefix/Postfix/Circumfix wird sie ignoriert.

### 2.3 `#expr`

```
#expr <parser> <macro> {<returnKey>}     returnKey optional
```

Verbindet eine Parse-Regel mit einem Makro und einem optionalen Return-Key.

- **Mit** Return-Key → **Expression**: die reduzierte Spanne wird nach Makro-Ausführung durch das **Literal** von `returnKey` ersetzt.
- **Ohne** Return-Key → **Instruktion**: Seiteneffekt-only, keine Substitution.

---

## 3. Parsing-Modell (Reduktion)

Das Modell ist token-rewriting, kein recursive descent. Der Ausdruck wird als Token-Strom wiederholt reduziert, bis ein Atom übrig ist.

### 3.1 Reduktionsschritt

Wenn Regel `R` an einer Spanne matcht:

1. Die gematchten Value-Slot-Tokens werden in die Slot-Keys geladen (Wert-Auflösung erst hier).
2. Das zugehörige Makro läuft auf diesen Keys.
3. Hat `R` einen Return-Key, wird die Spanne durch das **Literal** von `returnKey` ersetzt.

### 3.2 Literal-Substitution (kein geteiltes Return-Register)

Die Spanne wird durch das *Ergebnis-Literal* ersetzt, nie durch einen geteilten Register-Key. Das beseitigt den Aliasing-Bug:

```
( 1 + 2 ) * ( 3 + 4 )
1 + 2  →  3        ( 3 ) * ( 3 + 4 )
( 3 )  →  3          3   * ( 3 + 4 )
3 + 4  →  7          3   *   7
3 * 7  →  21         21
```

Mit geteiltem `_acc` hätte Schritt 3 das erste Ergebnis überschrieben (→ 49). Mit Literal-Substitution ist jede Reduktion referenziell stabil. String-Ergebnisse werden beim Wiedereinsetzen requotet.

### 3.3 Präzedenz & Assoziativität → Reduktionsreihenfolge

Statt leftmost-longest feuert die **reduzierbare Stelle mit der höchsten Bindungsstärke** zuerst. Bei Gleichstand bricht die Assoziativität den Tie:

- links-assoziativ → linkeste Stelle zuerst
- rechts-assoziativ → rechteste Stelle zuerst

Das ist Pratts Binding-Power, ausgedrückt im Scan-Reduce-Modell. Explizite Präzedenz-Integer lösen „Punkt vor Strich" direkt; explizite Assoziativität pro Operator erlaubt `a + b` (links) neben `x = y = 5` (rechts) im selben Ausdruck — was eine globale Scan-Richtung nicht könnte.

### 3.4 nud / led — unär vs. binär

Dieselbe Token-Identität (`-`) kann prefix oder infix sein; die Rolle ergibt sich aus der **Position**, klassisch über zwei Registrierungen:

| Rolle | Bedingung | Regelform beginnt mit |
|---|---|---|
| **nud** (prefix/circumfix, kein linker Operand) | Ausdrucksanfang, nach Operator, nach `(` | Terminal |
| **led** (infix/postfix, linker Operand existiert) | nach einem Operanden | Value-Slot |

`#parse` klassifiziert die Regel beim Registrieren automatisch: beginnt das Pattern mit einem Value-Slot → led; mit einem Terminal → nud. Keine zusätzliche Annotation nötig.

---

## 4. Ausführungsmodell — Zwei Phasen

Index-basierte Sprünge sind mit Makro-Expansion unvereinbar (Expansion verschiebt den Indexraum). Daher strikte Trennung:

### 4.1 Phase 1 — Compile / Expand (top-down)

- Meta-Instruktionen (`#macro`/`#parse`/`#expr`) mutieren **sofort** die Grammatik.
- Normale Zeilen werden mit der **aktuell gültigen** Grammatik geparst und zu Core-Instruktionen expandiert, die in einen **flachen Buffer** geschrieben werden.
- `#mark` emittiert ein **benanntes Label** an der aktuellen Buffer-Position.

Damit löst sich der frühere Pre-Pass-vs-wachsende-Grammatik-Konflikt: eine Zeile wird genau dann geparst, wenn ihre Syntax bereits definiert ist.

### 4.2 Phase 2 — Run

Der flache Core-Buffer wird ausgeführt. `#brz`/`#brlz` lösen ihre Label-Namen **per Name** über den expandierten Stream auf.

### 4.3 Label-Auflösung (lazy, by name)

Labels werden namentlich gegen den fertigen Buffer aufgelöst, nicht über einen Vorab-Index-Scan der Quellzeilen. Forward-Refs funktionieren, weil der Scan über den bereits expandierten Buffer läuft. Index-Verschiebung durch Expansion ist irrelevant.

### 4.4 Makro-Scope für Labels (Sealing)

Jede **Expansion** eines Makros instanziiert die `#mark`-Namen seines Rumpfs zu frischen, versteckten Buffer-Labels (label-lokales gensym); rumpfinterne Branches werden auf genau diese Instanz umgeschrieben. Folgen:

- Zwei Expansionen → zwei disjunkte Label-Sätze, keine Duplikate.
- **Kann nicht rausgesprungen werden**: ein statischer Branch im Rumpf sucht sein Ziel nur im lokalen Scope; fehlt der Name dort, ist es ein Compile-Fehler — kein Durchfallen auf globale Labels.
- **Kann nicht reingesprungen werden**: die gensym-Namen sind außen nie sichtbar.

Ein Makro wird damit zur abgeschlossenen, als *eine* adressierbare Einheit zählenden Kontrollfluss-Box. Bewusst akzeptierte Konsequenz: ein Makro kann nicht *statisch* zu Code außerhalb springen; Cross-Boundary-Kontrollfluss gehört auf Nutzerebene.

Bei verschachtelter Expansion (§2.1, Rumpf ruft anderes Makro) gilt das gensym **rekursiv**: instanziiert die äußere Expansion ein inneres Makro mit, bekommen auch dessen `#mark`-Namen pro äußerer Instanz frische Labels. Das Sealing operiert also auf dem voll-expandierten Template am Use-Site, nicht auf der einzelnen Definition.

### 4.5 Indirekte (computed) Sprünge — separater Mechanismus

`#jmp` aus dem Prelude ist **kein** statisches Label, sondern ein register-indirekter Sprung (`#brz _zero _jmpto`, `_jmpto` hält das Ziel). Register-indirekte Sprünge sind absichtlich **unbeschränkt** und vom Sealing in §4.4 **nicht** erfasst — Sealing gilt nur für statische `#mark`/Branch-Paare. Damit `#jmp end` funktioniert, braucht es einen Operandentyp **Label-Adresse**: `end` wird zur Link-Zeit zum Buffer-Index aufgelöst und in `_jmpto` gelegt. Beide Mechanismen sind im Spec getrennt zu halten, sonst hebelt `#jmp` die Scope-Garantie unbemerkt aus.

---

## 5. Formaler Grammatik-Status

| Betrachtung | Klasse |
|---|---|
| Einzelne `#parse`-Regel | CF-Produktion `N → (Terminal \| Slot)*` |
| Eingefrorene Momentaufnahme des Regelsatzes | CFG — und mehrdeutig |
| Vollständiges, sich mutierendes System | adaptive grammar, **nicht** CF |

Die Mehrdeutigkeit der Momentaufnahme (klassische Ausdrucksgrammatik ohne eingebaute Präzedenz) wird **außerhalb** der CFG durch Präzedenz + Assoziativität deterministisch aufgelöst (§3.3) — nicht durch eine zufällige Scan-Reihenfolge.

Entscheidend: weil Value-Slots beim Parsen **rein syntaktisch** matchen (kein `mem`-Lookup, §1.2), hängt der Parse-Erfolg **nicht** am Laufzeit-Dict. Die Momentaufnahme ist damit echt kontextfrei statt kontextsensitiv. Nur die Tatsache, dass `#parse`/`#expr` die Produktionsmenge *zwischen* Zeilen ändern, macht das *Gesamtsystem* adaptiv.

---

## 6. Prelude (korrigiert)

### 6.1 Arithmetik

```
#str _acc 0
#str _op  0
#str _var 0

; Makros (Core-Instruktionen, # erforderlich)
#macro addM    #add _acc _op
#macro subM    #sub _acc _op
#macro mulM    #mul _acc _op
#macro divM    #div _acc _op
#macro negM    #mul _acc -1
#macro assignM #str _var _acc
#macro incM    #add _var 1
#macro decM    #sub _var 1
#macro nopM    #and _acc -1          ; identity (a & -1 == a)

; Parser — höhere prec bindet stärker
#parse      addP    1 _acc "+" _op
#parse      subP    1 _acc "-" _op
#parse      mulP    2 _acc "*" _op
#parse      divP    2 _acc "/" _op
#parse      negP    3 "-" _acc       ; nud (prefix), Pattern beginnt mit Terminal
#parse      capsP   9 "(" _acc ")"   ; circumfix
#parse      incP    8 _var "++"      ; led (postfix)
#parse      decP    8 _var "--"
#parseright assignP 0 _var "=" _acc  ; RECHTS-assoziativ, niedrigste prec

; Expressions
#expr addP    addM    {_acc}
#expr subP    subM    {_acc}
#expr mulP    mulM    {_acc}
#expr divP    divM    {_acc}
#expr negP    negM    {_acc}
#expr capsP   nopM    {_acc}
#expr incP    incM    {_var}
#expr decP    decM    {_var}
#expr assignP assignM {_var}
```

```
3 * ( 28 / 7 ) - 10 + 2
#print _acc                 ; 4  — jetzt mit korrekter Präzedenz, nicht scan-abhängig
```

Reduktion (höchste Bindungsstärke zuerst): `28 / 7 → 4`; `( 4 ) → 4`; `3 * 4 → 12`; `12 - 10 → 2` (links); `2 + 2 → 4`.

Zuweisung rechts-assoziativ — `a = b = 5` parst als `a = ( b = 5 )`. Links wäre `(a = b) = 5` (Zuweisung an ein Ergebnis), sinnlos.

### 6.2 Move (Instruktion, kein Return-Key)

```
#str _movto 0
#str _temp  0
#beginmacro movM
    #and _movto 0
    #or  _temp _movto
#endmacro
#parse movP 0 "#mov" _temp _movto
#expr  movP movM                     ; kein {…} → reine Instruktion
```

### 6.3 Jump (indirekt — siehe §4.5)

```
#str _jmpto 0
#str _zero  0
#macro jmpM #brz _zero _jmpto
#parse jmpP 0 "#jmp" _jmpto           ; _jmpto-Slot erwartet eine Label-Adresse
#expr  jmpP jmpM
```

---

## 7. Offene Punkte / v2

- **Makro-Hygiene**: in v1 nur `_`-Namenskonvention; echte gensym-Hygiene für Slot-/Register-Namen später.
- **Präzedenz bei nud**: Prefix-Bindungsstärke (`- a ^ b` → `-(a^b)` vs. `(-a)^b`) ist über das `<prec>`-Feld bereits ausdrückbar; Testfälle fehlen noch.
- **Fehler-Reproduzierbarkeit**: bei mutierender Grammatik festhalten, welche Grammatik-Version eine Zeile geparst hat.
- **Tooling**: statisches Highlighting kennt die Syntax prinzipbedingt nicht (geteilter Preis der Mächtigkeit, vgl. Raku).
