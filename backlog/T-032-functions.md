# T-032 — Funktionen: Parameter und Lokalität

<!-- CONTRACT (binding):
  - One unit of work: the *what* and the *why*, ~1 page. Solution design belongs to a spec in
    `artefacts/{sprint}/`. Written once, then frozen — only Links may grow.
  - Lives at `backlog/T-NNN-{slug}.md` its whole life, IDs never reused. Boards *index* it, so
    it stays put across sprints.
  - The board position is the status, and it is carried in exactly one board: `backlog.md`
    until pulled, the sprint board once in flight.
  - DISSOLVES at `close-sprint` — a done ticket is deleted once its durable truth has
    graduated: decisions → `artefacts/{sprint}/sprint-decisions.md`, behaviour →
    `docs/behaviour.md`, user-visible change → `CHANGELOG.md`. Git history keeps the rest.
  - Writer: `plan`, or any run that spots something worth capturing.
-->

- **Summary:** Das letzte fehlende ProScript-Feature — die Rückgabe-Hälfte steht seit ADR 0073, es fehlen Parameter und Lokalität, und beide fallen aus der Scope-Entscheidung heraus
- **Category:** feature
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-030` — praktisch ausserdem `T-002`

## Why

Ein Makro ist heute fast schon eine Funktion: es ist ein Wert, es wird aktiviert, es bekommt
einen Frame, und **es liefert einen Wert** — ADR 0073 hat die Rückgabe-Hälfte ohne
Nil-Sonderregel geklärt. Was fehlt, sind genau zwei Dinge:

- **Parameter.** Ein Aufruf übergibt heute über feste globale Keys; das ist dieselbe Kollision,
  die `T-030` beschreibt, nur an der Aufrufstelle.
- **Lokalität.** Ohne sie ist keine Funktion rekursiv aufrufbar, und zwei Aufrufe derselben
  Funktion in einem Ausdruck stören sich.

Deshalb ist dies kein eigenständiges Sprach-Feature, sondern die Ernte von `T-030`: sobald eine
Aktivierung einen Namensraum hat, ist eine Funktion ein Makro plus Parameternamen plus dem
bereits existierenden Ergebniswert.

**`T-002` praktisch, nicht formal:** eine mehrzeilige Funktionsdefinition braucht eine Unit, die
über mehrere Zeilen läuft. Heute geht das nur `_end`-balanciert (`_macro … _end`) — also genau
die Schreibweise, die die Prelude an anderer Stelle schon als unschön markiert. Ohne `T-002`
liesse sich das Feature bauen, aber nicht schön schreiben.

## What

Funktionen als ProScript-Oberfläche: Definition mit benannten Parametern, Aufruf mit Argumenten,
lokale Namen im Rumpf, Ergebnis = Wert der letzten Unit (ADR 0073, unverändert).

Offen und Teil der Arbeit:

- Ob Parameterbindung ein Sonderfall der Slot-Bindung ist oder ein eigener Mechanismus — eine
  Regel bindet ihre Slots bereits „wie Parameter", nur global.
- Ob eine Funktion ein Wert ist wie ein Makro (dann ist Übergabe und Rückgabe von Funktionen
  gratis) und was das für `_typeof` bedeutet.
- Rekursion als Abnahmekriterium: eine rekursive Funktion, die **ohne** geteilten globalen
  Zustand terminiert — das ist der Test, den `corpus/recursion` heute gerade nicht stellt.

**Nicht in Scope:** Closures und lexikalische Auflösung, ausser `T-030` entscheidet sich dafür.

## User story

Als ProScript-Nutzer will ich eine Funktion mit Parametern schreiben und rekursiv aufrufen
können, ohne mir globale Hilfskeys und Rettungs-`TEMP`s auszudenken.

## Links

ADR 0073 (Rückgabewert), ADR 0074/0076 (die Meta-Ebene ist die Ausdrucks-Ebene).
Verwandt: `T-030` (Voraussetzung), `T-031` (Oberfläche), `T-002` (mehrzeilige Units).
