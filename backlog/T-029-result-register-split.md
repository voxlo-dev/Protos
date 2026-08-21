# T-029 — Das Result-Register ist gespalten: Makro-Frame vs. Frame 0

- **Summary:** Ein Makro-Rumpf liefert seit ADR 0073 den Wert seiner letzten Unit, aber der Top-Level-Frame nimmt weiterhin den letzten *nicht-nil*-Wert — dieselbe Frage wird an zwei Orten verschieden beantwortet
- **Category:** decision
- **Importance:** medium
- **Effort:** S
- **Depends on:** `none`

## Why

ADR 0073 hat die Nil-Sonderregel abgeschafft: „ein Makro liefert den Wert seiner letzten Unit",
ohne Ausnahme. Umgesetzt ist das in `run` ([eval.ml:308](../lib/eval.ml#L308)) — dort setzt jede
Unit das Register unbedingt.

Der Top-Level-Frame tut es nicht. `drive_located` ([eval.ml:670](../lib/eval.ml#L670)) hält
weiterhin `if not (is_nil v) then f0.result <- v` — also genau die Regel, die ADR 0073 für
Makro-Rümpfe verworfen hat. Beim Docs-Schritt von `T-028` ist das aufgefallen und wurde als
Tatsache dokumentiert statt stillschweigend geglättet.

Zwei Lesarten, und sie widersprechen sich:

- **Es ist ein Versehen.** ADR 0073 spricht von „einem Rumpf", und Frame 0 ist ein Rumpf wie
  jeder andere. Dass die Regel an einer von zwei Stellen umgesetzt wurde, ist dann schlicht
  unvollständig.
- **Es ist richtig so.** Frame 0s Register speist ausschliesslich das `=>`-Echo der REPL. Dort ist
  „der letzte Wert, der etwas war" nützlicher als „der Wert der letzten Zeile", weil eine
  Eingabe, die auf einem Effekt endet, sonst `nil` echot.

Solange das nicht entschieden ist, muss jeder, der über Ergebnis-Semantik nachdenkt, beide
Stellen lesen und sich fragen, welche gilt — und `docs/konzept.md` §4.3 muss die Asymmetrie
beschreiben, statt eine Regel nennen zu können.

## What

Zu entscheiden: gilt ADR 0073 für Frame 0 mit, oder ist Frame 0 bewusst anders?

- Gilt sie mit → `drive_located` zieht nach, und die REPL löst ihr Anzeigeproblem dort, wo sie
  schon eines löst (`show` unterdrückt seit `T-027` bereits das doppelte Echo).
- Ist Frame 0 anders → das gehört als eigene ADR festgehalten, mit der Begründung „Top-Level ist
  eine Sitzung, kein Rumpf", und `konzept.md` §4.3 beschreibt zwei Regeln als Absicht statt als
  Befund.

Nicht in Scope: die Op-Klassifikation aus ADR 0078. Welcher Op *welchen* Wert liefert, ist
geklärt; hier geht es nur darum, welcher davon im Register landet.

## Links

Folgt aus ADR 0073 (Makro liefert die letzte Unit) und ADR 0078 (jeder Op liefert einen Wert;
Echo-Unterdrückung ist Sache der REPL). Berührt `docs/konzept.md` §4.3 und
`docs/architecture.md`, Abschnitt „Evaluator" — beide beschreiben die Spaltung aktuell als
Tatsache.
