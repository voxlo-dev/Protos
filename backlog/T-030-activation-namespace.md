# T-030 — Eine Regelaktivierung hat keinen eigenen Namensraum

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

- **Summary:** Die Slots einer Regel binden unter ihren NT-Namen in den einen globalen Dict, also klobbert jede innere Aktivierung die äussere — verschachteltes `while` ist deshalb heute schon kaputt, rekursive Makros ebenso
- **Category:** decision
- **Importance:** high
- **Effort:** M
- **Depends on:** `none`

## Why

Nicht zwei lexikalische Blöcke kollidieren, sondern **zwei Aktivierungen derselben Regel**. Eine
Regel bindet ihre Slots unter festen Keys (`ACC`, `OP`, `EVAL_M`, …); wird sie in sich selbst
aktiviert, schreiben beide Aktivierungen dieselben Keys. Der Befund steht bereits in der Prelude
und im Corpus, er ist nicht neu entdeckt, nur nie als Ticket geführt worden:

- [proscript.prs:82](../examples/proscript.prs#L82) sagt es wörtlich: „while laeuft ueber WHILE_M
  und teilt ACC/EVAL_M/WBODY_M global, **verschachtelt bricht das**". Es geht also nicht erst um
  Rekursion — verschachteltes `while` ist heute kaputt.
- `IF_ELSE_M` zahlt sichtbar dafür: `RUNIF = ACC` existiert nur, um die Bedingung zu retten,
  bevor der Rumpf `ACC` überschreibt; `RUNELSE`/`IFRES` sind global genauso kollisionsanfällig.
- Die `TEMP`-Rettung bei `<=`/`>` ([proscript.prs:117-119](../examples/proscript.prs#L117-L119))
  ist dasselbe Muster in klein, dort schon als Aliasing-Regel dokumentiert.
- `corpus/recursion` läuft **wegen** der Globalität: die Notes sagen „`N` is shared global state",
  und die erwartete Ausgabe hängt daran, dass alle Frames dasselbe `N` sehen.

Die halbe Maschine steht: `Frame` hat Push/Pop, Tiefenzähler und Identität
([frame.ml](../lib/frame.ml)) — was fehlt, ist eine Bindungstabelle darin. Der Preis ist keine
Implementierung, sondern eine Festlegung gegen konzept §1.1: „der Frame-Stack ist nicht
adressierbar, nicht im Dict". Ein Frame mit Bindungen ist genau das.

## What

Zu entscheiden: bekommt eine Aktivierung einen eigenen Namensraum — und wenn ja, welchen.

Zwei Achsen, unabhängig voneinander zu beantworten:

- **Was ist lokal?** Alle Keys · nur die Slotnamen einer Regelaktivierung · nur explizit
  deklarierte. Die mittlere Variante repariert exakt die beobachteten Fälle, lässt `_store N 4`
  global und braucht **keine neue Oberfläche** — was sie zum Ausgangspunkt macht, nicht zur
  Vorentscheidung.
- **Dynamisch oder lexikalisch aufgelöst?** Der Härtetest ist `_binddefer`: `AND_M`, `OR_M` und
  `WHILE_M`s `run EVAL_M` führen aufgeschobenen, fremden Code in einem *anderen* Frame aus.
  Dynamisch ist billig und passt zur Sprache (Makros sind Werte, `cap` friert die Grammatik ein,
  nicht Bindungen); lexikalisch heisst Closures und ist ein eigenes Projekt.

**Vorher messen, nicht schätzen:** jeder Corpus-Fall dumpt den Dict (`out.dict`), eine
Scope-Änderung ist also an ~50 Erwartungen sichtbar. `corpus/recursion` müsste dabei
*umgeschrieben* werden, nicht neu geblesst — er prüft heute die Globalität selbst.

**Nicht in Scope:** die Oberflächenfrage (ist ein Block ein Scope, gibt es überhaupt sichtbare
Scope-Syntax) — das ist `T-031`. Dieses Ticket entscheidet den Motor.

## Links

`examples/proscript.prs` (WHILE_M, IF_ELSE_M, die TEMP-Rettungen), `corpus/recursion`,
konzept §1.1 und §6.1, ADR 0073 (ein Makro liefert den Wert seiner letzten Unit).
Verwandt: `T-031` (Oberfläche), `T-032` (Funktionen), `T-001` (nur falls Scopes deklarierbar
werden sollen).
