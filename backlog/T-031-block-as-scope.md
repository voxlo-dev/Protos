# T-031 — Ist ein Block ein Scope?

- **Summary:** Hat Protos sichtbare Scope-Syntax — ist `{ … }` eine Namensraum-Grenze, gibt es eine Deklaration, oder bleibt Lokalität unsichtbar und rein an die Aktivierung gebunden?
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-030`

## Why

Die meisten Sprachen hängen Scopes an Block-Statements, und die Oberfläche dafür existiert hier
längst: `{ … }` ist eine gewöhnliche ProScript-Regel
([proscript.prs:12](../examples/proscript.prs#L12)), kein Kern-Konstrukt. Sie zum Scope zu
erklären wäre also keine Delimiter-Arbeit, sondern eine **semantische** Zuschreibung an eine
bestehende Regel.

Genau deshalb ist es eine eigene Entscheidung und nicht Teil von `T-030`: ein Block-Scope
repariert die dort beschriebenen Fälle **nicht** — verschachteltes `while` führt zweimal
denselben Blocktext aus, beide Aktivierungen sähen denselben Block-Scope. Wer die Oberfläche
zuerst entscheidet, repariert das falsche Problem.

Umgekehrt hängt an dieser Frage, ob `T-001` überhaupt berührt ist: nur wenn Scope-Grenzen
**benutzerdeklarierbare Delimiter** sein sollen, sind Scope und Block-Delimiter dieselbe Frage.
Wenn Lokalität unsichtbar an der Aktivierung hängt, sind sie unabhängig.

## What

Zu entscheiden: welche Scope-Oberfläche hat die Sprache — falls überhaupt eine.

Bekannte Optionen:

- **Keine.** Lokalität ist eine reine Aktivierungs-Eigenschaft (`T-030`), unsichtbar im Quelltext.
  Billig, keine neue Syntax, und für die beobachteten Fehler ausreichend — aber nichts, womit ein
  Programm absichtlich einen Namen abschirmen kann.
- **Der Block ist die Grenze.** `{ … }` schirmt ab. Verlangt eine Antwort darauf, was das für ein
  `{ }` bedeutet, das als `_binddefer`-Slot woanders ausgeführt wird, und was mit einer Zuweisung
  an einen äusseren Namen passiert (schreibt sie durch oder erzeugt sie einen neuen?).
- **Explizite Deklaration.** Ein `_local`-artiges Konstrukt bzw. eine Regel darüber. Explizit und
  unabhängig von Blöcken, aber neue Sprachoberfläche in einem Kern, dessen These Minimalität ist
  (ADR 0026, ADR 0022 zur Grammatik-Wucherung).

Mitzuentscheiden, sobald eine Oberfläche gewählt wird: ob sie im Kern oder in ProScript lebt.

## Links

`examples/proscript.prs` (die `{ }`-Regel), `IF_ELSE_M` trägt bereits ein `Todo T-001` für
saubere Syntax. Verwandt: `T-030` (der Motor, zuerst), `T-032` (Funktionen), `T-001`/`T-002`.
