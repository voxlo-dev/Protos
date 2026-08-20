# T-025 — Die Operand-Präzedenz: ein Gesetz, eine Konstante

- **Summary:** Nebeneinandergestellte Operanden haben kein Trennterminal, also entscheidet allein die Präzedenz, wo einer endet — heute wird diese Frage pro Konstrukt neu beantwortet, und sie braucht eine Konstante und einen Satz
- **Category:** decision
- **Importance:** high
- **Effort:** M
- **Depends on:** none — es ist die Vorbedingung von `T-003` und `T-026`

## Why

Sobald ein Kern-Op ein Nud ist, steht `_add A B` da: zwei Slots, kein Terminal dazwischen.
Das ist exakt der `Adjacent`-Fall, den ADR 0069 gerade für `_rep` entschieden hat — dort steht
er wörtlich in [parse.ml:22](../lib/parse.ml#L22): *"nothing stops a fold, so the element can
only be an atom"*. Dasselbe Gesetz muss hier gelten, sonst frisst der erste Operand den zweiten.

Die Frage ist damit nicht *ob*, sondern **welche Zahl** — und sie ist nicht frei wählbar:

- zu locker, und `_add A + B C` bindet `A + B` als ersten Operanden, `C` als zweiten; die Arität
  stimmt, die Bedeutung nicht
- zu streng, und `_append ARR [ CUR ] 0` scheitert, weil der Listenzugriff (`[`, prec 92) nicht
  mehr in den Operanden passt — genau die Form, die das Brainfuck-Zielskript braucht

Dieselbe Zahl regiert drei Konstrukte, die heute nichts voneinander wissen: Kern-Op-Operanden,
die Elemente eines `_pattern`-Bodys, und die Argumente von `_rule`. Werden sie einzeln
beantwortet, driften sie auseinander.

Die Projekt-Memory hält fest, dass `slot_prec` die Fläche ist, auf der die Parser-Bugs dieses
Projekts landen. Das ist der Grund, warum das hier ein eigenes Ticket ist und keine Zeile in der
Implementierung: es *einmal* zu entscheiden ist billiger, als es dreimal zu debuggen.

**Entwarnung, damit sie nicht mitverhandelt wird:** Verschachtelung ist gratis. Pratt betritt ein
Nud unabhängig von `min_prec`, also parsen `_store K _add A B` und `_len s + 1` ohne Zutun
korrekt. Offen ist allein die Weite eines *einzelnen* Operanden.

## What

Festlegen, welche Präzedenz ein nebeneinandergestellter Operand hat, und den Satz aufschreiben,
aus dem sie folgt — als *ein* Gesetz für Kern-Ops, `_pattern`-Elemente und `_rule`-Argumente,
mit *einer* Konstante an einer Stelle statt drei Zahlen an drei Stellen.

Dazu gehört die Abgrenzung zu `Grammar.slot_prec`: ob die Operand-Präzedenz derselbe Begriff ist
wie die eines Regel-Slots oder ein zweiter daneben. Beide Antworten sind vertretbar, aber sie
muss fallen, bevor `T-003` gebaut wird.

## Links

ADR 0069 (der `Adjacent`-Fall, aus dem das Gesetz kommt), ADR 0065.
Vorbedingung von `T-003` und `T-026`.
