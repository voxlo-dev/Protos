# Spec — Kern-Ops als Ausdrucksknoten

Date: 2026-08-20 · Status: implemented · Tickets: `T-025`, `T-003`

Feature spec für `dynamic-workflow` — das *Pflichtenheft*, geschrieben von `spec-design`.
**Ein Wegwerf-Artefakt:** was daran dauerhaft ist, wandert am Docs-Schritt weiter — Verhalten →
`docs/konzept.md`, Struktur → `docs/architecture.md`, Entscheidungen → `docs/decisions.md`.

## Goal / problem

`Lex.core_arity` entscheidet schon in der Segmentierung, dass ein Kern-Op-Kopf eine eigene Unit
ist. Der Pratt-Parser sieht ihn nie. Daraus folgt der Rest von Quirk 3 (`T-003`):
`i = i - 1 : _print i` ist ein ParseError, obwohl `x = 1 : print 5` funktioniert.

Vorbedingung dafür ist eine Zahl, die noch niemand aufgeschrieben hat (`T-025`): sobald
`_add A B` ein Ausdruck ist, stehen zwei Operanden ohne Trennterminal nebeneinander, und allein
die Präzedenz entscheidet, wo der erste endet. Dieselbe Zahl regiert `_pattern`-Elemente und
`_rule`-Argumente. Die Projekt-Memory hält fest, dass genau auf dieser Fläche die Parser-Bugs
dieses Projekts landen — deshalb wird sie hier einmal entschieden statt dreimal debuggt.

Der Gewinn ist Substanz, nicht Zeilen: `arg` ist ein Duplikat von `node` + `coerce` (ADR 0071),
und mit der Kategoriegrenze fällt die zweite Operanden-Auflösung mit.

## Scope

- **In:** die Operand-Präzedenz als Gesetz (ADR 0075) · `node` bekommt `NCore` · Kern-Ops,
  `_get`, `_int`, `_float` werden Nuds · `UCore`, `coreop`, `arg`, `parse_core`,
  `Lex.core_arity`, `consume_arg`, `is_operand_kw` fallen · `arg_value`/`arg_target` werden
  `coerce` · Unit-Tests und Corpus nachgezogen.
- **Out:** die Meta-Ebene (`T-026`) — `UMeta`, `has_meta_block`, `is_assign_bootstrap`,
  `is_block_opener`, `skip_block` und `Build`s Meta-Cursor bleiben unverändert stehen.
  Der Write-Back (`T-027`) **bleibt in Kraft**; `_input` bleibt unär. Zeichen, Prelude-Umschrift
  (`T-028`), `PTerm` (`T-007`).

## Approach

Ein Kern-Op wird ein eingebauter Nud. Er liest seine feste Stelligkeit als Operanden bei
`Grammar.tightest` und baut `NCore (op, operands)`. Alle sechs `arg`-Konstruktoren fallen auf
Node-Formen zurück, die es schon gibt:

| `arg` | `node` |
| --- | --- |
| `AName k` | `NKey k` |
| `ADeref k` | `NCore (Get, [n])` |
| `ALit n` | `NLit` |
| `AMacro …` | `NBuild` |
| `AWord w` | der vorhandene `_word`-Nud (`parse.ml:52`) |
| `ACast (c, a)` | `NCore (Cast c, [n])` |

Die Operanden-Auflösung wird damit die Slot-Bind-Auflösung: Wertposition ist `coerce TNil`,
Targetposition `coerce TKey` (ADR 0065). `_get X` liefert künftig `Key mem[X]` statt eines
doppelt dereferenzierten Werts — dann fallen beide Positionen ohne zweite Funktion richtig
heraus. Nachgerechnet gegen die zwei realen Aufrufstellen der Prelude: `_store _get VAR ITCUR`
(FOR_M, Targetposition) und `_store TEMP _get VAR` (POST_INC_M, Wertposition).

Die Aritätstabelle **verschwindet nicht, sie zieht um**: von `lib/lex.ml` (Segmentierung) in die
Nud-Tabelle von `lib/parse.ml`. Was die Segmentierung verliert, ist das Wissen *über Aritäten* —
eine Unit-Grenze ist danach wieder rein lexikalisch (`consume_to_eol`).

## Behaviour delta

Das Projekt hat kein `behaviour.md`; die Rolle füllt `docs/konzept.md`. Vier Regeln ändern sich:

**B1 — Die Operand-Präzedenz (ADR 0075).** Ein Operand ohne Trennterminal parst beim
`tightest` ceiling: genau ein Nud-Atom, keine led-Regel greift. Das ist **kein neues Gesetz**,
sondern der bereits in konzept §3 stehende Satz, angewandt auf einen zweiten Fall — dort steht
er für das slot-geführte `_rep`-Element (ADR 0069), zusammen mit seiner Begründung:
*„Die Regel-Präzedenz beschreibt, wie die Regel in ihrem Kontext bindet, und sagt über die Weite
ihres Inneren nichts aus."* Ein Kern-Op-Operand ist derselbe Fall — das nächste Element steht
direkt dahinter, nichts verankert einen Fold. Es bleibt bei **einer** Konstante,
`Grammar.tightest`; ein zweiter Name für dieselbe Zahl wäre eine Verschlechterung.

Verworfen wurde eine eigene Kern-Konstante im Band 72–91, die `[ ]` (92) und `++`/`--` (91)
mitfolden liesse: die Bandgrenzen sind Zahlen, die `proscript.prs` zur Laufzeit per `_rule`
wählt, und sie im Interpreter zu verdrahten schriebe die Präzedenz-Konvention *eines Programms*
in den Kern — gegen ADR 0058. Das Abnahmesignal des Sprints braucht sie nicht: bei
`_rule 3 _pattern " + " _end { … }` sind alle drei Argumente nud-geführt (Zahlliteral,
`_pattern`-Nud, `{ }`-Nud), es greift kein `led_loop`.

**B2 — Verschachtelung ist gratis, Nachbarschaft nicht.** `parse` betritt einen Nud unabhängig
von `min_prec`, also parsen `_store K _add A B` und `_len s + 1` korrekt. Reiner Kern-Code
komponiert damit klammerfrei: `_append ARR _nth ARR CUR 0`. Was *nicht* geht, ist ein
Oberflächen-led-Operator in Operandenposition — `_append ARR [ CUR ] 0` braucht `( )`.

**B3 — Ein Kern-Op ist ein Ausdruck.** `i = i - 1 : _print i` parst und läuft. Ein Kern-Op
liefert weiterhin denselben Wert wie bisher (der Write-Back bleibt bis `T-027`), steht aber an
jeder Stelle, an der ein Ausdruck stehen darf.

**B4 — Eine Unit-Grenze weiss nichts mehr über Aritäten.** Sie ist wieder das, was konzept §3.1
sagt: bis Zeilenende bei `_end`-Balance 0.

*Korrigiert während der Umsetzung.* Der Satz hiess ursprünglich „zwei Kern-Ops in einer Zeile
brauchen den Statement-Trenner — geprüft, keine bestehende Quelle tut das". Geprüft war die
falsche Frage. Da ein Kern-Op nicht mehr an seiner Arität endet, ist **alles**, was hinter einem
vollständigen Kern-Ausdruck in derselben Zeile steht, ein Trailing-Token. Zwei reale Muster
fallen darunter:

- der **nachgestellte Kommentar** — `/* … */` ist eine Grammatikregel, kein Lexem, und war bisher
  nur deshalb eine eigene Unit, weil die Arität die Zeile davor abgeschnitten hat;
- der **bare-VAL-Trick** — `_store _get VAR VAL VAL` (ASSIGN_M) ist genau die Form „Kern-Op, dann
  noch ein Ausdruck".

Konsequenz für den Zuschnitt: die Zusage „diese Spec fasst keine `.prs`-Datei an" hält nicht.
Umgebrochen wurden sechs Zeilen in `examples/proscript.prs` und eine in
`corpus/sequence-nests-in-itself/in.src` — reines Layout, identische Units, identische Semantik,
kein Vorgriff auf `T-028`.

## Components

### `lib/grammar.ml` — nur Doku

`tightest` bekommt seine allgemeine Begründung statt der `_rep`-spezifischen. `slot_prec` bleibt
unangetastet: Kern-Op-Nuds haben keinen `rule`-Record und rufen `parse st Grammar.tightest`
direkt. **Kein neuer Konstantenname.**

### `lib/types.ml`

- `opcode` += `Get` · `Cast of numcast`.
- `node` += `NCore of opcode * node list`.
- `arg`, `coreop` und die `UCore`-Variante werden gelöscht; `unit_parse` behält `UMeta`/`UExpr`
  (`UMeta` fällt erst mit `T-026`).

### `lib/lex.ml`

`core_arity`, `consume_arg`, `is_operand_kw` gelöscht. `next_unit` reduziert sich auf: Kopf ist
`is_block_opener` → `skip_block`, sonst `consume_to_eol`. **`is_block_opener`/`skip_block`
bleiben** — sie bedienen den Meta-*Kopf* (`PLUS = _macro … _end`) und gehören `T-026`.
`consume_to_eol` behält TNL bei Balance > 0 (`lex.ml:143`), also bleibt der mehrzeilige
Makro-Operand von `_whilenot0 K _macro … _end` eine Unit, ohne dass die Arität dafür nötig wäre.

### `lib/parse.ml`

- Die Aritätstabelle zieht hierher (nud-seitig). Ein Kern-Kopf liest `a` Operanden mit
  `parse st Grammar.tightest`.
- `_get` (1), `_int`/`_float` (1) werden Nuds mit derselben Operandenregel. Der `_word`-Nud
  bleibt unverändert: **ein Token, roh, kein Operanden-Parse** — er muss mit leerer Grammatik
  laufen (ADR 0056), sonst trägt `_read PRS _word examples/proscript.prs` nicht.
- `parse_core` gelöscht; `opcode_of` bleibt.
- `parse_unit` verliert nur die `UCore`-Zeile. Die drei `UMeta`-Prädikate bleiben **unverändert**,
  auch `TWord ("_store" | "_del") when has_meta_block` — dessen Kommentar (ein `UCore`-Argument
  könne keinen Makro halten) wird durch diese Spec falsch, aber die Zeile fällt geschlossen mit
  den übrigen in `T-026`. Kommentar korrigieren, Zeile stehen lassen.

### `lib/eval.ml`

- `arg_value`/`arg_target` gelöscht. Wertposition wird `coerce TNil`, Targetposition
  `coerce TKey`.
- **`target_of : node -> string`** neu, rein strukturell:

  | Knoten | Target |
  | --- | --- |
  | `NKey k` | `k` |
  | `NCore (Get, [n])` | der in `n` gehaltene Key |
  | `NCore (Cast _, [n])` | `target_of n` — transparent |
  | sonst | `RunError` |

  Der Cast-Fall ist der Grund, warum diese Funktion existiert: `ACast` fällt **nicht** von selbst
  aus dem Slot-Sort-Guard heraus. `coerce TKey` auf einem ausgewerteten Cast bekommt einen
  `Val (Flt _)` und scheitert, während `arg_target` heute transparent durchreicht — und
  `corpus/numeric-coercion/in.src:4` (`_div _float A 2`) sowie `test_protos.ml:1037`/`:1047`
  fahren genau darauf. `target_of` ist damit die einzige Stelle, an der `T-003` gegenüber
  ADR 0071 eine Funktion behält statt sie zu streichen; **sie stirbt vollständig mit `T-027`**,
  weil es ohne Write-Back kein Target mehr zu bestimmen gibt. Dass sie `NKey`/`Get` ein zweites
  Mal auswertet, ist unschädlich: beide Formen sind seiteneffektfrei.
- `eval_core` arbeitet auf `node list`; `NCore` kommt als Fall in `eval_node`. Der
  §6.3-Aliasing-Invariant bleibt: erst alle Operanden auswerten, dann schreiben.
- Aufrufstellen mitziehen: `arith` (`:206`), `seq_op` (`:148–166`), `Store`/`Delete` (`:363`),
  `Typeof` (`:369`), `Print` (`:374`), `Input` (`:380`), `Read`/`Write` (`:385–397`), `do_while`,
  `exec` (`:435`). `UExpr (NKey k) -> deref1 k` (der bare-VAL-Trick, §6.1) bleibt.

### `lib/oracle.ml`

Der `UCore`-Fall (`:122`) fällt; `node_str` bekommt `NCore`. Die Dump-Form ist Teil des
Corpus-Vertrags — die Änderung ist der Hauptgrund, warum Paket 3 einen eigenen Blessing-Commit
bekommt.

### `test/test_protos.ml`

`unit_str` (`:373`), der AMacro-Memoisierungstest (`:1227`, prüft die stabile Body-Identität
über Iterationen — muss auf `NBuild` umgestellt werden, nicht gelöscht), die `slot_prec`-Tests
(`:219–232`).

## Strategy

- **Test:** core · **e2e:** no
- **Smoke script:** —
- **Modules to test:** `Grammar` (die Präzedenz-Konstante und ihr Verhältnis zu `loosest`),
  `Lex` (Unit-Grenzen ohne Aritätswissen, mehrzeiliger Makro-Operand), `Parse` (Nud-Eintritt,
  Operandenweite, Verschachtelung, Fehlerfall bei zu wenigen Operanden), `Eval` (Wert- vs.
  Targetposition, `_get`-Semantik, Cast-Transparenz), `Oracle` (Dump-Form), plus die
  55 Corpus-Fälle als Verhaltens-Oracle.
- **Implementation — technique:** direct
- **Implementation — execution:** inline
- **e2e test case:** —

Begründung gegen full-TDD: das ist ein verhaltenserhaltender Umbau, dessen Tests bereits
existieren. Der Corpus ist der Oracle; Tests vorher rot zu schreiben, hiesse sie aus derselben
Annahme zu schöpfen, aus der auch der Code entsteht.

**Review:** dieses Ticket läuft mit Review — Diff und Testergebnis pro Paket, Commit erst nach
Freigabe. Ab `T-027` läuft der Sprint autonom.

## Implement packages

- **P1 — Das Gesetz** — ADR 0075 als Abschnitt in `sprint-decisions.md` und Indexzeile in
  `docs/decisions.md` (freie Nummer vorher gegenprüfen, `Next free number` auf 0076 setzen);
  `konzept.md` §3 vom `_rep`-Satz zum allgemeinen Satz erweitern; `tightest`s Kommentar in
  `grammar.ml` verallgemeinern; Unit-Tests, die die Konstante und ihre Schranken festnageln.
  Kein Produktcode. · ticket: `T-025` · files: `artefacts/core-expressions/sprint-decisions.md`,
  `docs/decisions.md`, `docs/konzept.md`, `lib/grammar.ml`, `test/test_protos.ml`
- **P2 — Die Migration** — der Typ-Umbau samt Parser, Eval und Oracle. Ein Commit, weil OCaml
  ihn nicht halb zulässt: `types.ml` schneidet `arg`/`coreop`/`UCore` weg, und alles, was darauf
  gemustert hat, muss im selben Zug mit. Ziel: `dune build` grün, Unit-Tests grün. · ticket:
  `T-003` · files: `lib/types.ml`, `lib/lex.ml`, `lib/parse.ml`, `lib/eval.ml`, `lib/oracle.ml`,
  `test/test_protos.ml`
- **P3 — Abnahme und Corpus** — Corpus blessen (ein Commit, eine Ursache), neuer Corpus-Fall für
  `i = i - 1 : _print i`, ein Fall, der die strenge Operandenweite festhält, Prelude und alle
  vier Beispielprogramme auf Lauffähigkeit prüfen. · ticket: `T-003` · files: `corpus/`,
  `examples/`

## Acceptance criteria

- [x] `i = i - 1 ; _print i` parst und läuft — der Rest von Quirk 3 ist weg. (Das Ticket schreibt
      `:`; ProScripts Statement-Trenner ist `;`.) Festgehalten in `corpus/core-op-in-expression`.
- [x] `_store K _add A B` und `_print _len s` parsen korrekt (Nud-Eintritt ignoriert `min_prec`).
- [x] `_append ARR _nth ARR CUR` parst klammerfrei; die Oberflächen-Form braucht `( )`.
      **Korrigiert:** `_append ARR ARR [ CUR ]` scheitert *nicht* — der Operand stoppt richtig bei
      `ARR`, aber `[ ]` (92) foldet danach im äusseren `led_loop` (bei `loosest`) um den ganzen
      Kern-Ausdruck. Das ist ADR 0075 wie entworfen, nur still statt laut; `corpus/operand-is-one-atom`
      hält alle drei Schreibweisen nebeneinander fest.
- [x] `_div _float A 2` landet weiterhin in `A` (`corpus/numeric-coercion` byte-identisch).
- [x] `_whilenot0 K _macro … _end` über mehrere Zeilen bleibt eine Unit.
- [x] `_input X` ist weiterhin unär; der Write-Back ist überall unverändert in Kraft.
- [x] `_read PRS _word examples/proscript.prs` läuft mit leerer Grammatik (`_word` ist nicht zu
      einem Operanden-Nud geworden).
- [x] `grep` findet `core_arity`, `consume_arg`, `is_operand_kw`, `parse_core`, `coreop`, `arg`
      und `UCore` nicht mehr in `lib/` (`core_arity` lebt als Nud-Tabelle in `parse.ml` weiter).
- [x] Alle vier Beispielprogramme laufen. **Korrigiert:** nicht unverändert — siehe B4.
- [x] `dune test` grün: 166 Unit-Tests, 57 Corpus-Fälle. Das Blessing hat **ausser
      `word-selfload/out.dict`** (enthält den Prelude-Quelltext) keine einzige Datei geändert —
      kein Ergebnis, keine Fehlerklasse, keine Dump-Zeile.

## Open questions

- **Ein unbekanntes Wort wird still zum Key-Atom** (`parse.ml`s `nud`-Fallback, §4.2). *Erledigt
  ohne Massnahme:* die befürchtete Form `_append ARR [ CUR ] 0` produziert gar keinen Fehler,
  sondern eine andere, wohldefinierte Bedeutung (siehe Abnahmekriterium 3) — die Fehlermeldung,
  um deren Qualität es ging, kommt nie. Der Fallback bleibt, was er war; kein Ticket.

## Was die Umsetzung an der Planung korrigiert hat

1. **B4 ist breiter als gedacht** — sechs Zeilen Prelude, eine Corpus-Quelle (oben).
2. **`_append ARR ARR [ CUR ]` scheitert nicht**, es bedeutet etwas anderes (oben).
3. **`corpus/core-op-not-an-operand` war eine Entscheidung, die dieser Sprint umgedreht hat.**
   Der Fall hielt fest, dass Kern-Ops *nicht* schachteln. Er ist zu `corpus/core-op-nests`
   geworden und hält jetzt das Gegenteil fest — plus die Grenze, die der Write-Back noch zieht:
   ein geschachtelter Op darf in Wert-, nicht in Targetposition stehen (`_add _mul N 3 2` ist ein
   RunError). Diese Grenze fällt mit `T-027`.
4. **`docs/dev.md`s Absatz „Writing a core-only case"** behauptet, ein Kern-Op werde „core-parsed,
   so its operands are flat operands and not Pratt expressions". Das ist ab jetzt falsch und
   gehört in den Docs-Schritt.
