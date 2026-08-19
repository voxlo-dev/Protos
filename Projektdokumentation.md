# Protos - Projektdokumentation

Protos ist eine minimale Programmiersprache, die ihre Syntax zur Laufzeit erweitert und neu parst. 
Es ist im Rahmen des Moduls "Programmiersprachen: Konzepte und Realisation" im Masterstudiengang Informatik an der Technischen Hochschule Mittelhessen entstanden.

> Wie gewünscht ist dieses Dokument ohne KI geschrieben. Eine ausführliche konzeptuelle Dokumentation findet sich in [docs/konzept.md](docs/konzept.md).

--- 

## Theoretische Grundlagen

### FExpr 

Ein FExpr (form expression) ist eine Prozedur, die ihre Operanden nicht ausgewertet übergeben bekommt, sondern als reine syntaktische Daten. Das erlaubt operative Funktionsauswertung. Beipielsweise Kontrollstrukturen lassen sich dann als Expression darstellen. Ganze Programme können eine grammatikalische Expression sein. [Shutt (2010)](https://digital.wpi.edu/concern/etds/ht24wj541?locale=en) Formalisiert das mit dem Vau-Kalkül. $vau ist ein Konstruktor, der explizit zwei Dinge bekommt: die unausgewerteten Operanden und eine Referenz auf das aufrufende Environment.

[Wand (1998)](https://link.springer.com/article/10.1023/A:1007720632734) beschreibt die Grenzen von FExprs. Da FExprs ihre Operanden inspizieren können, ohne eine zwingende Auswertung, kann ein Programm zwei Ausdrücke unterscheiden, die dasselbe berechnen, aber unterschiedlich geschrieben sind. Das macht statische Optimierungen und Compilation unmöglich, FExprs müssen interpretiert werden.

## Verwandte Sprachen

- **[Lisp](https://lisp-lang.org/)** Lisp ist eine funktionale Programmiersprache, die erstmals FExprs angewandt hat. Über Makros lässt sich neue Syntax definieren.
- **[Forth](https://www.forth.com/forth/)** Forth ist eine Stack basierte Programmiersprache, welche die eigene Grammatik aus dem nichts definiert, durch Aneinanderreihung von Wörtern (immidiate words), welche als Fexpr ausgewertet werden.
- **[Raku](https://raku.org/)** Raku ist eine high-level Sprache, die ihre eigene Grammatik Pratt-artig zur Compilezeit erweitern kann. Zur Laufzeit bleibt die Grammatik statisch.
- **[Flat Assembler](https://flatassembler.net/)** Flat Assembler ist eine Assembly Sprache, welche von einem minimalem Kern aus über Makros neue Instruktionen generiert.

## Installation und Ausführung

Siehe [README.md](README.md)

## Protos Kernmaschine

Es folgt eine kompakte interaktive Dokumentation. Beispiele lassen sich anhand der REPL reproduzieren.

Protos kennt keine Sonderzeichen und keine Schlüsselwörter, jedes Wort ist frei von der Grammatik belegbar. Der Kern arbeitet mit 21 Instruktionen / Opcodes, welche alle mit "_" beginnen. Sämtlicher Datenzustand lebt in einem globalen Dictionary: `_store <key> <value>`, `_del <key>`

```prs
protos REPL — Strg-D (bzw. Strg-Z) beendet.
protos> _store a 10
protos> a
=> 10
```

### Arithmetik

Arithmetische Operationen erhalten zwei Operanden und speichern das Ergebnis in den ersten. `_add|_sub|_mul|_div|_mod|_and|_or|_xor <key> <key|value>`

```prs
protos> _mul a 2   
=> 20
```

### Lexer

Die Lexikalische Analyse ist minimal. Der Quelltext wird nach Whitespaces tokenisiert, es werden nur Wörter <word> und Werten <value> unterschieden. (Intern gibt es noch eine Unterteilung nach units, welche Ausdrücke und Instruktionen trennt.) Werte können int, float oder char sein. Konvertierung erfolgt mit `_int <word>`, `_float <word>`

### Sequenzen und Strings

Sequenzen sind Listen eines Typs. `_append <seq> <value>` erzeugt und Verlängert Listen. 
`_len <seq>`, `_nth <seq> <index>`, `_setnth <seq> <index>` sind selbsterklärend.
Strings sind char Sequenzen, sie können mit `_word <word>` aus einem Wort erzeugt werden

```prs
protos> _store hi _word HelloWorld 
protos> _append hi 33   <- charcode 33 = !           
=> HelloWorld!
protos> _len hi                   
=> 11
```

### Makros

Makros werden mit `_macro ... _end` definiert und mit `_exec <macro>` ausgeführt. Sie sind ein eigener Typ und agieren als FExpr auf Token Ebene, sie erstellen beim Parsen einen Snapshot der Grammatik um deterministisch zu bleiben. Sie kennen keine Parameter und arbeiten auf dem Dict, das Ergebnis des letzten Ausdrucks git als Return Wert.

```prs
protos> _store sayHi _macro _print _word HelloWorld! _end
protos> _exec sayHi
HelloWorld!
```

### Kontrollstrukturen

Allein die While-Schleife ist Turing complete. Zwei Instruktionen decken Gleicheit (not 0) und Ungleichheit (negative) ab. `_whilenot0 <key> <macro>`, `_whileneg <key> <macro>` Conditionals lassen sich durch ein sofortiges Herausspringen realisieren, indem die Bedingung sofort erfüllend gesetzt wird.

```prs
protos> _store i 10
protos> _whilenot0 i _macro _sub i 2 _print i _end
8
6
4
2
0
```

### IO

IO Instructions sind selbsterklärend. Konsole: `_print <any>`, `_input <key>`, Files: `_read <key> <pathword>`, `_write <key> <pathword>`

## Grammatik erweitern

Protos kann mit Grammatikregeln eine beliebige Syntax aufbauen. Das passiert zur Laufzeit jede neue Regel kann sofort angewendet werden. Da nichts vorbelegt ist, kann diese sehr flexibel sein.

### Pratt Parsing

[Pratt (1973)](https://dl.acm.org/doi/10.1145/512927.512931) stellt einen Parsing Algorithmus für kontextfreie Grammatiken vor, bei dem die Präzedenz vom Token definiert wird. Das erlaubt das Hinzufügen von Regeln in beliebiger Reihenfolge. Jedes Token kann zwei Regeln halten:

- *nud — null denotation*: Was das Token tut, wenn es am Anfang eines Ausdrucks steht, also nichts links von sich hat.

- *led — left denotation*: Was das Token tut, wenn es nach einem bereits geparsten Teilausdruck steht, also etwas links von sich hat. Der schon geparste Ausdruck wird dem led als Argument übergeben

Weiterhin muss das Token Links- oder Rechtsassoziativität entscheiden.

### Grammatik Regeln

in Protos wird eine neue Regel mit _rule (Linksassoziativ) oder _ruleright (Rechtsassoziativ) mir `_rule <precedence> <pattern> <macro>` definiert. 

Patterns definieren die Syntax aus terminalen Wörtern (`_word <word>`) und nicht-terminalen Key-Bindings (`_bind* <key>`). Beim Auswerten der Regel wird die innere Syntax ausgewertet und das Ergebnis in den Bind-Key geschrieben, dann wird das Makro ausgeführt, dass mit den gebindeten Werten arbeitet und ein Ergebnis zurückliefert. Neben dem einfachen Pattern `_pattern <(word|binding)*> _end` gibt es Optionale `_opt ... _end` und wiederholende Patterns `_rep ... _end`.

Die Bind Keys müssen vorher mint `_type <key> <type>` deklariert werden.

```prs
protos> 1 + 2
! ParseError: trailing token "+" (line 1 in <repl>) after expression unit
protos> _type A value
protos> _type B value 
protos> _rule 10 _pattern _bind A _word + _bind B _end _macro _add A B _end
protos> 1 + 2
=> 3
```

### ProScript

[ProScript](examples/proscript.prs) ist ein Protos Programm, dass eine simple imperative Skriptsprache bootstrappt. Es ist nicht die verpflichtende Prelude, sondern eine von unbegrenzten Möglichkeiten eine neue Syntax zu definieren. ProScript wird nicht standardmäßig geladen sondern muss importiert werden:

```prs
protos> _read PRS _word examples/proscript.prs
...
protos> _exec PRS
=> macro#41 cap=v39
protos> print 3 * ( 28 / 7 ) - 10 + 2
4
```

Eine volle ProScript Dokumentation liegt in [docs/proscript.md](docs/proscript.md), hier gehe ich nur auf ein paar Interessante Punkte ein.

#### Quotes

Mit `_quote <delimword> <stringbind> <delimword> _end` in einem Pattern lassen sich Tokens ungeparst in einem String sammeln. So werden in ProScript Strings und Kommentare gebootstrappt.

```prs
protos> /* Das ist ein Kommentar */
protos> print " Hello World, again! "
Hello World, again!
```

#### Collections

Mit `_rep <*> _bindcollect <seqbind> <*> _end` lassen sich mehrere Tokens in eine Sequenz sammeln. So lassen sich Collection Definitionen bootstrappen.

```prs
protos> list = [ 1 , 2 , 3 , 4 ]
=> seq(value) = [ 1 2 3 4 ]
protos> list [ 3 ]              
=> 4
```

#### Kontrollstrukturen und Defers

Mit `_binddefer <macrobind>` lässt sich ein Ausdruck in ein (FExpr) Makro binden. Dieses Makrobinding kann optional ausgeführt werden. Das erlaubt Blockstatements (bedingt, Zeilenumbrüche in einem Ausdruck gehen noch nicht) und boolsche Algebra mit Short-Circuit.

```prs
if 1 < 2 or undefined then { print " Short-Circuited undefinded " }
Short-Circuited undefinded
protos> if 1 < 2 and undefined then { print " Short-Circuited undefinded " }
! RunError: undefined: undefined key ...
```

#### Weitere Beispiele

In ProScript lassen sich weitere Programme einfach über import laden. ps_fakultaet.prs erweitert die Grammatik um eine Fakultätsexpression.

```
protos> 5 !                                                                        
! ParseError: trailing token "!" (line 1 in <repl>) after expression unit
protos> import " examples/ps_fakultaet.prs "
=> macro#42 cap=v40
protos> 5 !
=> 120
protos> 5 ! / 2
=> 60
protos> 
```

[bubblesort.prs](examples/bubblesort.prs) ist ein vollständiges ProScript Beispielprogramm.

```sh
PS C:\Users\leofe\Desktop\THM\PKR\protos> dune exec bin/main.exe examples/bubblesort.prs
seq(value) = [ 1 2 3 4 5 6 7 8 9 ] 
```

## Umsetzung

### OCaml

[OCaml](https://ocaml.org/) ist eine funktionale Programmiersprache, die aus der ML-Familie (Meta Language) stammt. Sie hat sich als starkes Werkzeug für formale Sprachen, Compiler- und Interpreterbau etabliert. Folgende Punkte sind für Protos besonders hilfreich:

- Bytecode und Maschinencode Compilation -> Gute Performanz, Standalone "protos.exe"
- Kompakte, lesbare funktionale Syntax mit wenig Annotationen
- Umfangreiches statisches Typsystem (Algebraische Datentypen) bei hoher Typsicherheit
- FExprs als `Quote of token list`
- immutable by default -> nur das Protos Dict ist mutable

### Umsetzungs Workflow

Die Umsetzung ist über mehrere Phasen erfolgt, mit kontrolliertem KI (Claude) Einsatz.

#### Konzeption

In der ersten Phase wurde Protos in mehreren Iterationen konzipiert (Form, Instruktionen, Grammatikregeln, Typen). Ein selbstgeschriebenes Konzeptpapier wurde an Claude Fable 5 übergeben zur technischen Analyse der Umsetzbarkeit und zum Erstellen einer Implementierungsspezifikation. 

#### Agile Implementierung

Die Implementierung ist mit Claude Code (Opus 5) in einem kontrollierten, agilem Workflow umgesetzt. Ein ausführlicher selbsterstellter Plan wird von Claude Code formalisiert und in Implementierungsspecs konkretisiert. Die Specs werden ausführlich reviewed bevor das Go zu Implementierung gegeben wird. Getestet wird über Unittests und einen Corpus an ProScript Testprogrammen, deren volles Dictionary abgeglichen wird, um jede Änderung abzufangen. Das ganze wurde in mehreren Sprints wiederholt. Siehe `artefacts/`. Die Implementierung mit KI hatte einige Vorteile:

- Volle Entscheidungskontrolle über den Dokumentationsbasierten Workflow
- Umsetzung eines komplexeren Projekts in nur etwa einem Monat
- Höhere Codequalität, ich selbst habe kaum Erfahrung mit funktionalen Sprachen und würde deutlich schlechteren Code schreiben
- Repetitive Arbeit und Testabdeckung, 146 Unit Tests und 48 Corpus Fälle sorgen mühelos für fehlerfreien Code

ProScript und alle Beispielprogramme sind selbst geschrieben.

## Ergebnisse

Protos funktioniert, es kann eine Grammatik definieren, die einer modernen Skriptsprache ähnelt, auf Basis von nur 21 Instruktionen und ~250 Zeilen Code. 

Ein kleiner Performance Test für bubblesort.prs zeigt angemessene Performance für ein Rewriting System mit Laufzeit Parsing. Der initiale Overhead ist enorm, aber die Laufzeitkomplexität bleibt konstant.

| n | Protos, total | Protos, minus load | Python | factor |
| --- | --- | --- | --- | --- |
| 10 | 0.07 s | ~0.00 s | 0.0000 s | — |
| 100 | 0.16 s | 0.08 s | 0.0012 s | ~65x |
| 1000 | 8.67 s | 8.59 s | 0.155 s | ~55x |

Der Interpreter kommt im aktellen Stand, bereinigt auf 1371 Zeilen Code und 1368 Zeilen Unit Tests. Knapp über dem Ziel, das hat mehrere Gründe:

- Umfang des Projekts: Protos benötigt einen vollständigen Parser mit Tokeniser, Lexer und Instruction Syntaxanalyse und Pratt Syntaxanalyse, sowie einen Kern mit Callstack, Kontrollstrukturen, Listen und mehr.
- Debugging und Error Handling: Das erleichtert die Entwicklung. Für das finden von Fehlern ist ein ausführlicher Trace (oracle.md) und detaillierte Fehlermeldungen wichtig.
- Ausstehende Vereinfachungen und Refactoring, siehe Ausblick

### Herausforderungen 

Protos ist bei weitem nicht abgeschlossen und ein Prototyp. Einige Konzeptionelle Überlegungen haben sich in der Umsetzung schwieriger als erwartet herausgestellt und es gibt einige bestehende Probleme. Die Syntax vieler Programmiersprachen besteht aus zahlreichen Sonderregeln, für die der Parser einen Sonderfall einbauen muss, das ist nicht schön, wenn der Kern minimal bleiben soll. Dazu kommt die Abwägung, welche Kerninstruktionen es wirklich geben soll, ein absolutes Minimum auf Kosten von Usability und Performance oder ein nutzerfreundliches, breites Intructionset. Ich denke, ich habe da einen guten Mittelweg gefunden. 

### Bestehende Probleme

Für die meisten Probleme gibt es schon eine Lösungsidee [backlog.md](backlog/backlog.md) für die keine Zeit mehr war. Kernproblem ist aktuell das der Interpreter Instruktionen und Ausdrücke getrennt parsed und diese nicht als eine Einheit behandelt. Weiterhin müssen Ausdrücke durch Zeilenumbrüche getrennt werden, echte Blockstatements gehen aktuell nicht, das Makro inlining ist hier eine temporäre Lösung.

## Ausblick

Neben der Auflösung bestehender Probleme gibt es einige Möglichkeiten, wie es weiter gehen könnte:

- Neue Grammatik und Sprachfeatures: Funktionen: Scope und Callstack Zugriff, Typsystem Erweiterungen: Structs und Objekte 

- Mehr Interpreter Features in Protos bootstrappen: REPL, Test Corpus, evtl. Error Handling 

- Weiter auf minimalen Kern Komprimieren: Ziel < 1000 lines of code, verliert Optimierungen, evtl. Determinismus, Error Handling

- Alternativ weiter stabilisieren und Optimieren: Caching, JIT 