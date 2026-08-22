# Spec — Unit boundaries: EOL wird ein Grammatik-Token

Date: 2026-08-22 · Status: done (P1–P4) · Tickets: `T-002`, `T-001`, `T-008`, `T-012`

Feature spec für `dynamic-workflow` — das *Pflichtenheft*, geschrieben von `spec-design`.
**Ein Wegwerf-Artefakt:** die dauerhafte Wahrheit graduiert im Docs-Schritt — Semantik →
`docs/konzept.md`, Struktur → `docs/architecture.md`, Entscheidungen → `docs/decisions.md`.

## Goal / problem

Die Unit-Grenze liegt heute im Lexer: `Lex.consume_to_eol` schneidet eine Unit am Zeilenende ab,
bevor irgendein Parser sie gesehen hat. Das ist die letzte grammatikblinde Grenze im System, und
sie kostet drei Dinge auf einmal — mehrzeilige `{ … }`-Blöcke, mehrzeilige Quotes, und die
Löschbarkeit des lexikalischen `//`.

Der Befund aus dem Brainstorming: der Parser findet die Grenze längst selbst. Ein Pratt-Parse
endet, wo er endet. Was fehlt, ist nur, dass EOL **ein Token wie jedes andere** ist — mit einem
Default, den die Grammatik überschreiben darf, statt eines Gesetzes, das sie nie zu sehen bekommt.

## Scope

- **In:** Unit-Segmentierung wandert aus `lib/lex.ml` in `lib/parse.ml`; das Newline-Terminal
  wird als Dict-Default `EOL` schreibbar; `_unit` markiert Statement-Regeln; `//` fällt aus dem
  Tokenizer; Prelude, Corpus und `examples/*.prs` ziehen nach.
- **Out:** INDENT/DEDENT bzw. eine Off-Side-Regel — die braucht einen Einrückungs-Stack im Lexer
  und ist eine eigene Entscheidung, kein Nebenprodukt hiervon. Lazy-Parsing eines `{ … }`-Bodys,
  also Grammatikwachstum *innerhalb* eines Blocks: P4 öffnet die Tür, geht aber nicht hindurch.
  `T-023` (kopflose Nud-Regel) bleibt unberührt.

## Approach

Vier Pakete, in dieser Reihenfolge, mit einem echten Ausstiegspunkt nach P3.

**P1 verschiebt die Grenze**, ohne die Sprache zu ändern: statt dass `Lex.next_unit` einen
Token-Slice schneidet und `Parse.parse_expr` ihn parst, parst der Parser direkt aus dem
gemeinsamen Strom und sagt hinterher, wo er stehengeblieben ist. Der Default, der dabei
entsteht, ist Pythons implizite Zeilenfortsetzung: **auf Body-Ebene schliesst EOL die Unit,
innerhalb eines Patterns oder Slots wird EOL übersprungen.**

**P2 gibt EOL einen Namen.** `EOL` wird als Dict-Default vorbelegt und ist damit in einem
Pattern schreibbar; `_unit` markiert eine Regel als Statement. Beides zusammen erlaubt mehrzeilige
Mehr-Statement-Blöcke und Kommentare direkt hinter einem Statement.

**P3 löscht `//`** — danach kennt der Tokenizer nur noch Whitespace.

**P4 macht `{ … }` zu einem echten Body** (`_bindbody`), womit die Body-Ebene strukturell statt
gezählt ist und dieselbe Unit-Logik überall gilt.

### Der Grund für diese Reihenfolge

`_binddefer` in `{ … }` parst auf `Grammar.loosest` — demselben `min_prec`, mit dem der Treiber
eine Top-Level-Unit anfängt. `led_loop` kann Body-Ebene und Block-Inneres also **nicht**
unterscheiden, solange die Body-Ebene nur ein Präzedenzwert ist. Bis P4 gilt darum: EOL schliesst
auf Body-Ebene *hart* (Treiber-Default, nicht überschreibbar), und eine EOL-Led-Regel wirkt nur
innerhalb eines Konstrukts. Erst `_bindbody` macht „ich stehe in einem Body" strukturell — und
damit eine layout-freie Zielsprache (`;` als einziger Trenner, EOL bedeutungslos) überhaupt
ausdrückbar.

## Behaviour delta

Die Regeln, die diese Spec einführt — jede hat unten ein Akzeptanzkriterium.

1. **Eine Unit ist ein maximaler Pratt-Parse**, nicht eine Zeile. Ihre Grenze entsteht im Parser,
   nicht im Lexer.
2. **EOL-Default:** auf Body-Ebene (Treiber, `_macro … _end`-Body) beendet ein Zeilenumbruch die
   Unit. Innerhalb eines Patterns, eines Slots oder eines Quotes wird er übersprungen bzw.
   verbatim übernommen. Ein Ausdruck darf damit über Zeilen laufen, solange etwas offen ist.
3. **Das Newline-Terminal ist `"\n"`, geschrieben als der Dict-Default `EOL`.**
   `preload_defaults` legt `EOL` als String `"\n"` neben `NIL`/`NIL_KEY` ab (konzept §9.1); der
   Parser bildet ein `TNL`-Token auf den Head `"\n"` ab. Ein Pattern schreibt es bar:
   `_pattern _bind STMT EOL _end`.
   **Es braucht dafür keinen Code im Pattern-Pfad.** `eval_pattern_elems` wertet jedes Element
   über `value_of` aus, ein bares Key derefiert also bereits auf seinen Dict-Wert, und
   `pelem_of_value` macht aus `VSeq (TChar, …)` schon heute ein `PTerm`.
   Kein eingebauter Nud, kein reservierter Name — und der Head ist **konstruktiv**
   kollisionsfrei statt per Konvention: `tokenize` trennt Chunks an `' '`/`'\t'`/`'\r'`/`'\n'`,
   also kann kein Chunk je ein Newline enthalten, und `PTerm "\n"` ist nur vom Zeilenumbruch
   matchbar. `EOL` ist bloss die *Schreibweise*; das Terminal ist das Zeichen.
   Bleibt konsistent mit ADR 0056 (ein Terminal *ist* ein String) und überschreibbar wie `NIL`:
   installierte Regeln halten ihr `PTerm "\n"` eingefroren, ein späteres `EOL = …` ändert nur
   die Bedeutung danach geschriebener Patterns.
   Nebeneffekt ohne Zusatzarbeit: `EOL` ist überall ein gewöhnlicher String — `_print EOL`,
   `_append S EOL`, und nach `T-019` auch `" a " + EOL + " b "`. Für die Ausdrucksposition gibt
   es damit nichts zu entwerfen. (`T-019` bleibt sein eigenes Ticket — `+` auf Strings raist bis
   dahin.)
4. **`_unit <pattern>` markiert eine Regel als Statement.** Ein Nud-Wrapper um einen
   Pattern-*Wert*; die Markierung reist auf dem `Pat`-Wert zu `install_rule`. Bedeutung: die
   Regel beendet eine Unit **und** darf eine beginnen.
   Wrapper statt Kopf-Variante (`_unitrule`/`_unitruleright`), weil `right` und `unit`
   orthogonal sind — die Statement-Regel ist beides — und ein Kopf pro Kombination das
   Kreuzprodukt aufmacht. Der Wrapper komponiert ausserdem mit `_quote`, was die
   quote-geführte Kommentarregel braucht. Die Markierung sitzt nicht willkürlich am Pattern:
   `install_rule` liest Rolle und Head schon heute aus `pattern[0]` ab, „unit-level" ist eine
   Eigenschaft mehr in derselben Reihe.
   **Guard:** ein markiertes `Pat`, das in ein anderes Pattern gespliced wird, ist sinnlos —
   `pelem_of_value` lehnt es mit einem BuildError ab, statt die Markierung still zu schlucken.
5. **Unit-Level-Policy:** endet ein Parse und stehen noch Tokens da, ist das genau dann kein
   Fehler, wenn das nächste Token eine `_unit`-markierte Nud-Regel eröffnet. Dadurch darf ein
   Kommentar direkt hinter einem Statement stehen — ohne `;` — während `print X Y` weiterhin ein
   lokaler Fehler bleibt, statt still in zwei Units zu zerfallen.
6. **Ein Quote darf Zeilen überspannen**, und `EOL` darf sein schliessendes Terminal sein. Damit
   ist ein Zeilenkommentar als Grammatikregel ausdrückbar.
7. **Der Tokenizer kennt nur noch Whitespace.** Kein `//`, keine Delimiter-Liste. Die
   `_end`-Balance für `_macro`/`_pattern`/`_opt`/`_rep`/`_quote` bleibt — das sind reservierte
   Kernwörter, keine Delimiter-Tabelle. Damit ist `T-001`s Prämisse („hartcodierte Listen")
   erledigt statt bloss umgangen; `_delim` wird nicht gebaut.

## Components

- **`lib/lex.ml`** — schrumpft auf den Tokenizer. `is_block_opener`, `skip_block`,
  `consume_to_eol`, `next_unit`, `cursor` und `segment` entfallen. `is_end_opener` bleibt,
  einziger Konsument ist `Parse.capture_build`. Der `//`-Zweig in `tokenize` fällt in P3. `TNL`
  behält `raw = "\n"`, damit ein Quote es verbatim rekonstruieren kann.
- **`lib/parse.ml`** — bekommt `parse_unit`, den neuen Einstieg: parst *eine* Unit aus einem Strom
  ab einer Position und liefert Knoten plus neue Position (oder `None` am Ende). Die drei
  Dispatch-Stellen (`nud`, `led_loop`, `walk`s `PTerm`-Arm) bekommen den EOL-Zweig; `walk_opt`s
  `Some TNL -> false`-Gate wird nachgezogen; `quote_literal` verliert seinen `TNL`-Raise und nimmt
  EOL über `sep ^ raw` verbatim mit. `_unit` kommt als eingebauter Nud dazu, vor der
  Grammatik-Suche — dieselbe Stelle, an der `_word`, `_rule` und die Kern-Ops schon stehen, damit
  keine installierte Regel ihn verdecken kann. Ein `TNL`-Token bildet auf den Head `"
"` ab.
- **`lib/types.ml`** — `Pat of pelem list` trägt die `_unit`-Markierung (P2). Ein Feld allein auf
  `rule` reicht nicht: die Markierung muss den Weg über den Pattern-*Wert* zu `install_rule`
  nehmen, weil `_rule` seine Operanden seit T-026 als ausgewertete Ausdrücke bekommt.
- **`lib/build.ml`** — `install_rule` reicht die Markierung an `Grammar.install` durch; die
  Head-Ableitung aus `pattern[0]` bleibt unverändert.
- **`lib/eval.ml`** — `drive_located` und `ensure_body` benutzen beide `parse_unit` statt
  `Lex.next_unit` + `parse_expr` bzw. `Lex.segment` + `parse_expr`. Damit teilen Top-Level und
  Makro-Body denselben Leser. Der §10-Fehlerkontext (`cur`, `at`) bezieht die Unit-Zeile künftig
  aus Start- und Endposition des Parses statt aus einem Slice.
- **`examples/proscript.prs`** — die Kommentarregel wird `_unit`, die Zeilenkommentar-Regel kommt
  hinzu, die `;`-vor-Kommentar-Krücken fallen. `;` bleibt als gewöhnlicher Sequenz-Operator.
- **`corpus/`** — pro Paket blessen, nie gesammelt am Ende: ein reviewbarer Diff hat genau eine
  Ursache.

## UI / mockups

—

## Strategy

Entschieden von `spec-design`; die Pipeline folgt dem, ohne neu zu entscheiden.

- **Test:** core · **e2e:** no (die 59 `corpus/`-Fälle *sind* der End-to-End-Gate)
- **Smoke script:** —
- **Modules to test:** `lib/parse.ml` (EOL-Fallback an allen drei Dispatch-Stellen; Unit-Grenze
  bei offenem vs. abgeschlossenem Parse; Unit-Level-Policy positiv und negativ),
  `lib/lex.ml` (Tokenizer ohne `//`; `TNL.raw`), `lib/eval.ml` (Treiber und `ensure_body` liefern
  dieselbe Segmentierung), `lib/grammar.ml` und `lib/build.ml` (`_unit`-Markierung überlebt
  Install und Redefinition). Dazu je Paket ein Corpus-Bless.
- **Implementation — technique:** direct
- **Implementation — execution:** inline
- **e2e test case:** —

## Implement packages

- **P1 — Unit-Grenze in den Parser** — `parse_unit`; Treiber und `ensure_body` ziehen um;
  `next_unit`/`consume_to_eol`/`segment`/`cursor`/`is_block_opener`/`skip_block` gelöscht;
  EOL-Default (Body schliesst, Pattern/Slot überspringt); `quote_literal` nimmt EOL mit ·
  ticket: `T-002` (und `T-001`s *What*: die Listen sind raus) · files: `lib/lex.ml`,
  `lib/parse.ml`, `lib/eval.ml`, `test/`
- **P2 — `EOL` und `_unit`** — `EOL` als Dict-Default in `preload_defaults`, `TNL` auf Head `"
"`; `_unit`-Wrapper und die Markierung
  auf `Pat`/`rule`; Unit-Level-Policy; EOL-Led-Regel im Prelude für Mehr-Statement-Blöcke ·
  ticket: `T-002` (schliesst auch `T-001`s Abnahmefall) · files: `lib/types.ml`, `lib/parse.ml`,
  `lib/build.ml`, `lib/grammar.ml`, `examples/proscript.prs`
- **P3 — `//` raus** — `//`-Zweig aus `tokenize` gelöscht; Zeilenkommentar als Regel
  (`_quote _word // _bind C EOL`, `_unit`-markiert); Prelude, `examples/*.prs` und Corpus
  nachgezogen · ticket: `T-008` · files: `lib/lex.ml`, `examples/*.prs`, `corpus/`
- **P4 — `_bindbody`** (Ausstiegspunkt davor; vom User gezogen, gelandet) — Slot-Sort, der Units bis zum FOLLOW liest;
  Frame 0 wird derselbe Leser mit FOLLOW = Stromende; `{ … }` wechselt von `_binddefer` auf
  `_bindbody`. Macht die Body-Ebene strukturell und damit eine layout-freie Zielsprache
  ausdrückbar · ticket: `T-001` · files: `lib/parse.ml`, `lib/build.ml`, `lib/eval.ml`,
  `examples/proscript.prs`

## Acceptance criteria

- [x] Ein Ausdruck, dessen Pattern am Zeilenende noch offen ist, läuft über die Zeile weiter;
      einer, der vollständig ist, endet dort. `foo` und `- 1` auf zwei Zeilen bleiben zwei Units.
- [x] `if C then { … } else { … }` über mehrere Zeilen parst — ab P2 mit einem Statement pro
      Zeile und ohne `;`.
- [x] Ein `_quote`-Literal darf Zeilen überspannen; der Zeilenumbruch steht verbatim im String.
      Der `TNL`-Raise in `quote_literal` existiert nicht mehr.
- [x] `EOL` ist bar in einem Pattern schreibbar, **bevor** die String-Regel installiert ist, und
      liefert `PTerm "
"`; ein Quelltext-Chunk kann dieses Terminal nicht matchen.
- [x] `_unit` komponiert mit `_pattern` und mit `_quote`; ein markiertes Pattern, das in ein
      anderes gespliced wird, gibt einen BuildError.
- [x] Eine `_unit`-markierte Regel darf direkt hinter einem abgeschlossenen Statement stehen
      (`X = 1 /* c */`), eine unmarkierte nicht (`print X Y` → Fehler an `Y`, nicht zwei Units).
- [x] `lib/lex.ml` enthält keinen `//`-Zweig und keine Delimiter-Liste mehr; ein Zeilenkommentar
      ist eine Regel in `examples/proscript.prs`.
- [x] `dune test` grün: 186 Unit-Tests und 60 Corpus-Fälle, pro Paket geblesst.
- [x] **P4:** `{ … }` ist ein Rumpf — ein Statement pro Zeile ohne `;`, ein Kommentar darf darin hinter
      einem Statement stehen, und `- 1` auf eigener Zeile ist dort eine eigene Unit statt einer
      Subtraktion. Die EOL-Behelfsregel ist aus dem Prelude verschwunden.
- [x] `examples/brainfck.prs` und `examples/bubblesort.prs` laufen unverändert durch.

## Was die Umsetzung hinzugefügt hat

- **`T-012` war kein Nachzügler, sondern ein Blocker für P3.** Sobald `//` aus dem Tokenizer fällt, wird
  Kommentartext zu gewöhnlichen Tokens — und `0044)` darin tötete den Ladevorgang. Die Zahlenform ist
  deshalb mit P3 zusammen gelandet, nicht danach.
- **Zwei Entscheidungen fielen erst beim Bauen** und stehen als ADR 0083/0084 in
  `sprint-decisions.md`: die Reihenfolge der Anwärter am Zeilenumbruch, und dass ein Quote einen
  schliessenden Umbruch nicht konsumiert. Beide sind Verfeinerungen von 0079, keine Kurskorrekturen.
- **Eine EOL-Led-Regel im Prelude war der Test der Spec-These** „eine EOL-Led-Regel wirkt nur innerhalb
  eines Konstrukts". Sie stimmt — aber nur mit ADR 0083 davor. Ohne die Anwärter-Reihenfolge zerlegte die
  Regel jeden mehrzeiligen Klammerausdruck und lieferte trotzdem keinen mehrzeiligen Block.

## Open questions

- **ADR-Nummern:** nächste freie ist laut `docs/decisions.md` **0079**. Vor `open-sprint` gegen
  das dann aktuelle Maximum prüfen, bevor Nummern festgeschrieben werden. Zu erwarten sind vier:
  Unit-Grenze wandert in den Parser · `EOL` als Dict-Default und `_unit` als Pattern-Marker · `//` gelöscht ·
  (bei P4) `_bindbody` neben `_binddefer`.
- ~~**`parse_expr`:** bleibt es als schmaler Test-Einstieg bestehen?~~ **Ja, entschieden in P1.**
  „Diese Slice ist genau eine Unit" ist ein anderer Vertrag als „lies die nächste Unit", und nur der
  erste kann eine *zweite* Unit als Fehler melden. `parse_expr` ist jetzt ein Aufruf von `parse_unit`
  plus diese Prüfung.
- ~~**Prelude-Aufräumung:** wird `;` als Sequenz-Operator danach noch gebraucht?~~ **Ja.** 11 Krücken
  vor Kommentaren sind gefallen, aber `;` bleibt der einzige Weg, zwei Statements in *eine Zeile* zu
  schreiben — und innerhalb eines `{ … }` der einzige Weg, hinter ein Statement noch etwas zu setzen,
  weil die Unit-Level-Policy nur in `parse_unit` greift und ein Block bis P4 kein Body ist.
- **ADR-Nummern:** vergeben als 0079–0082 (Sprint-Öffnung) und 0083–0084 (Umsetzung). Nächste freie: 0085.
