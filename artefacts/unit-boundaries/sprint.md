# Sprint — unit-boundaries

Date: 2026-08-22

<!-- The SPRINT FILE: the frame above, the board below. Written by `plan` (sprint mode),
     opened by `open-sprint`, frozen by `close-sprint` with the sprint.
     - The frame is written once and approved by the user; only a deliberate re-plan touches it.
     - The board is the one living section — the workflows move lines, and that is all.
     - INDEX ONLY: every item is a ticket in `backlog/` and shows here as one line, its Summary
       verbatim. Work detail lives in the ticket, decision rationale in `sprint-decisions.md`
       next to this file. Keep the whole frame under ~a page. -->

## Goal

**Die Unit-Grenze gehört der Grammatik.** `Lex.consume_to_eol` schneidet eine Unit heute am
Zeilenende ab, bevor irgendein Parser sie gesehen hat — die letzte grammatikblinde Grenze im
System, und die einzige Regel, die eine selbst-erweiternde Sprache ihrem Nutzer nicht
vorschreiben sollte. Sie kostet drei Dinge auf einmal: mehrzeilige `{ … }`-Blöcke, mehrzeilige
Quotes, und die Löschbarkeit des lexikalischen `//`.

Der tragende Befund: **der Parser findet die Grenze längst selbst.** Ein Pratt-Parse endet, wo er
endet; `Lex.next_unit` schneidet nur vorher ab. Was fehlt, ist, dass EOL **ein Token wie jedes
andere** ist — mit einem Default, den die Grammatik sehen und überschreiben kann, statt eines
Gesetzes, das sie nie zu Gesicht bekommt. Der Default ist Pythons implizite Zeilenfortsetzung:
auf Body-Ebene schliesst ein Zeilenumbruch die Unit, innerhalb eines Patterns oder Slots wird er
übersprungen.

Zwei Sachen, die dabei **kleiner** werden statt grösser, und die den Ausschlag für diesen Weg
gegeben haben: `_delim` wird nicht gebaut — `T-001`s Prämisse („hartcodierte Listen in
`lib/lex.ml`") wird *falsch* statt ungelöst. Und das Newline-Terminal braucht keinen eigenen
Kern-Nud: als Dict-Default `EOL = "\n"` neben `NIL` derefiert es über den Pattern-Pfad, der schon
existiert.

**Abnahmesignal:** `lib/lex.ml` enthält nur noch den Tokenizer — kein `//`, keine
Delimiter-Liste, keine Segmentierung. Ein `if … then { … } else { … }` läuft über mehrere Zeilen,
ein Kommentar steht ohne `;` direkt hinter einem Statement, und ein Zeilenkommentar ist eine
Regel in `examples/proscript.prs` statt ein Zweig im Lexer.

## Non-goals

- **INDENT/DEDENT und die Off-Side-Regel.** Ein Einrückungs-Stack im Lexer mit synthetischen
  Tokens ist eine eigene Entscheidung, kein Nebenprodukt hiervon: der Vergleich „schliesst diese
  Zeile einen Block?" braucht Zustand vor dem Parse, den ein Regel-Makro (das zur Eval-Zeit
  läuft) nicht liefern kann. Zeilensignifikante Syntax fällt hier ab, Python nicht.
- **Live geparste Makro-Rümpfe** (`T-004`/`T-005`). P1 stellt `ensure_body` auf denselben
  unit-weisen Leser um wie den Top-Level, und P4 hält die Tür ausdrücklich offen — aber der
  `cap`-Freeze und der unbedingte Body-Cache bleiben stehen. `T-004` wird **billiger, nicht
  gelöst**; sein eigenes Ticket nennt die gv-versionierte Cache-Invalidierung zu Recht „a sprint,
  not a cleanup". `T-005` ist erst am Sprintende zu beurteilen: gibt P4 dem `body`-Record echte
  Felder, ist es gegenstandslos statt offen.
- **Grammatikwachstum *innerhalb* eines `{ … }`.** P4 macht die Body-Ebene strukturell und damit
  möglich; hindurchgegangen wird nicht.
- **Der Rest des Backlogs:** `T-006` (`_unpack`), `T-014` (Listen-Setter), `T-019`
  (Operator-Overloading), `T-023` (kopflose Nud-Regel), `T-030`–`T-032` (Namensraum, Scope,
  Funktionen) bleiben unangetastet. `T-032` lehnt sich später an die Blocksyntax an, die hier
  entsteht — das ist ein Grund, diesen Sprint *zuerst* zu fahren, kein Grund, ihn aufzublähen.

## Decisions

- **0079** — Die Unit-Grenze entsteht im Parser; EOL ist ein Default, kein Gesetz · [sprint-decisions.md](sprint-decisions.md#0079--die-unit-grenze-entsteht-im-parser-eol-ist-ein-default-kein-gesetz)
- **0080** — Blockdelimiter bleiben grammatikgetrieben; `_delim` wird nicht gebaut · [sprint-decisions.md](sprint-decisions.md#0080--blockdelimiter-bleiben-grammatikgetrieben-_delim-wird-nicht-gebaut)
- **0081** — Das Newline-Terminal ist `"\n"`, geschrieben als Dict-Default `EOL` · [sprint-decisions.md](sprint-decisions.md#0081--das-newline-terminal-ist-n-geschrieben-als-dict-default-eol)
- **0082** — `_unit` markiert eine Regel als Statement: Wrapper um den Pattern-Wert, nicht Kopf-Variante · [sprint-decisions.md](sprint-decisions.md#0082--_unit-markiert-eine-regel-als-statement-wrapper-um-den-pattern-wert-nicht-kopf-variante)

Alle vier fielen im Brainstorming vor dem Sprint und stehen in
[spec_unit-boundaries.md](spec_unit-boundaries.md) in ihrer technischen Form. Offen bleibt genau
eine Frage, und sie ist bewusst **nicht** vorentschieden: ob P4 (`_bindbody`) in diesem Sprint
gefahren wird. Sie ist der Ausstiegspunkt — was man beim Aussteigen liegen lässt, ist die
layout-freie Zielsprache, und das lässt sich erst beurteilen, wenn P1–P3 grün sind. `T-012` trägt
seine eigene offene Frage („was ist Diagnose wert") in seinem Ticket.

---

## Board

<!-- The sprint scope: every ticket pulled into this sprint, one line each, its Summary
     verbatim. The status token is the only thing that moves — flip the word, and leave the
     order and shape of the list as they are.
     open     ← `open-sprint` pulls it from `backlog.md` (this is the sprint scope)
     active   ← a build workflow picked it up
     to test  ← that workflow committed it
     done     ← `e2e` or the user verified it
     At close, `close-sprint` distils the done ones and dissolves their ticket files, carries
     anything unfinished back to `backlog.md`, and freezes this file.
     A mid-sprint bug may be added here directly. -->

### Tickets

Geordnet nach Abhängigkeit. `T-002` ist der Umbau selbst und trägt die Pakete P1 und P2; `T-001`
schliesst mit P4 ab und ist der Ausstiegspunkt — sein *What* („die Listen raus aus `lib/lex.ml`")
fällt aber schon in P1, und sein Abnahmefall (mehrzeiliges `{ … }`) in P2. `T-008` kommt danach,
weil ein Zeilenkommentar als Regel erst schreibbar ist, wenn ein Quote auf `EOL` schliessen kann.
`T-012` steht zuletzt und ist unabhängig: es sitzt in `Lex.classify_chunk`, also in derselben
Datei, die die anderen drei ausräumen — und sein Failure-Modus (`0044)` in einem Kommentar)
bleibt nach `T-008` bestehen, weil auch ein Regel-Kommentar gelext wird.

**Corpus-Regel für diesen Sprint:** pro Paket blessen, nie am Ende gesammelt — die Änderung
fasst die Segmentierung jedes einzelnen Falls an, und ein reviewbarer Diff hat genau eine
Ursache.

**Stand nach P1–P3** (Commits `805a5cb`, `1de57fa`, `94665a1`, Docs `746fffc`): alle
Abnahmekriterien der Spec sind erfüllt, 182 Unit-Tests und 60 Corpus-Fälle grün. `T-012` ist
mitgelaufen statt hinterher — sobald `//` aus dem Tokenizer fällt, wird Kommentartext zu Tokens,
und ein ziffernbeginnender Chunk darin war ein Ladefehler. **P4 ist gefahren** (Commit `4cacadb`, ADR 0085) — der Ausstiegspunkt wurde vom User gezogen.
`_bindbody` macht die Body-Ebene strukturell; die zwei sichtbaren Reste aus P2 (kein Kommentar hinter
einem Statement im Block, `- 1` als Subtraktion im Block) sind damit weg, und die EOL-Behelfsregel ist
aus dem Prelude verschwunden. Damit sind alle vier Tickets fertig: 186 Unit-Tests, 60 Corpus-Fälle.

Offen bleibt bewusst `T-004`/`T-005`: der Extent-Scan parst, evaluiert aber nicht, die Grammatik kann
innerhalb eines Rumpfes also weiterhin nicht wachsen (ADR 0080 steht). P4 gibt dem `body`-Record auch
keine neuen Felder — `T-005` ist damit **offen, nicht gegenstandslos**, entgegen der Vermutung im
Sprint-Frame.

- [`T-002`](../../backlog/T-002-eol-loses-privilege.md) EOL loses its privileged status — a grammar-aware segmenter makes "runs to end of line" a default rather than a law, allowing multi-line expressions and rule definitions · decision · medium · M–L · [spec](spec_unit-boundaries.md) · to test
- [`T-001`](../../backlog/T-001-runtime-block-delimiters.md) Runtime block delimiters — block delimiters become a runtime table instead of hardcoded lists in `lib/lex.ml`, so `{ … }` may span lines · decision · high · M · [spec](spec_unit-boundaries.md) · to test
- [`T-008`](../../backlog/T-008-drop-line-comment-from-lexer.md) Drop `//` from the tokenizer — `/* … */` already exists as an ordinary ProScript rule, so the lexical comment is a removable privilege; afterwards the tokenizer knows only whitespace · refactor · medium · S · [spec](spec_unit-boundaries.md) · to test
- [`T-012`](../../backlog/T-012-number-grammar-for-chunks.md) A digit-initial chunk should match a number *grammar* — `Lex.classify_chunk` classifies on the first character alone, so `0044)` inside a comment is a fatal LexError · feature · medium · S · to test

## Nachlauf: die Beispiele auf die neue Syntax

Der User hat `proscript.prs`, `brainfck.prs`, `bubblesort.prs`, `helloworld.prs` und
`fakultaet.prs` auf `{ … }` und `//` umgeschrieben. Zwei davon liefen nicht — und beide Ursachen
waren Hälften, die P1–P4 schuldig geblieben sind, nicht die Umschreibung:

- **ADR 0086** — `_unit` hielt nur die öffnende Hälfte seiner Bedeutung; `led_loop` faltete ein
  fertiges Statement weiter in den nächsten Operator (`brainfck.prs`).
- **ADR 0087** — seit P4 ist ein nachgestellter Kommentar im Rumpf eine eigene, wertlose Unit und
  überschrieb dessen Ergebnis (`bubblesort.prs` — und still schon `AND_M`/`OR_M` in der Prelude).

Kein Ticket: beides wurde auf der Stelle behoben. 188 Unit-Tests, 61 Corpus-Fälle
(`corpus/statement-not-operand` neu), alle vier Beispiele laufen.
