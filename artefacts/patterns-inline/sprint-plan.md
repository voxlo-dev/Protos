# Plan — Pattern-Engine (opt/rep/collect/lists) + Makro-Inlining

Date: 2026-07-20
Sprint: patterns-inline

**Loose scaffold**, Product/UX level (*Lastenheft* — what & why). Produced by `plan`;
recommended input for `spec-design`, usable by any workflow.

## Vision / goal

Interpreter #1 bootstrappt heute `if`/`while` sauber aus dem Kern — aber drei Design-Grenzen
bremsen die Oberflächensyntax (diese Session diagnostiziert und per Reproduktion bestätigt).
Dieser Sprint macht die im Wertemodell/Pattern-Typ bereits **vorgesehenen, aber toten** v4-Züge
real: optionale und wiederholte Pattern-Teile (`_opt`/`_rep`), sammelnde Slots (`_ntcollect`)
mit einem echten Listen-Wert (`listofvalue`), und inline-`_macro`/`_pattern` als vollwertige
Ausdrucks-Operanden. Ergebnis: `if…then…else` in *einer* Regel, wiederholte Konstrukte
(z. B. Listen-Literale), und Makros direkt in Ausdrücken/Zuweisungen — ohne Vorab-Bindung.

Das ist bewusst v4-Territorium: Spec §11 und konzept §11 stellen `_opt`/`_rep`/`_ntcollect`/
`listofvalue` und Slot-Hygiene explizit zurück. Die Typen (`POpt`/`PRep`, `slot.collect`) sind
seit dem Rewrite präsent, damit dieser Schritt eine Erweiterung ist, kein Umbau.

## Scope

**In:**
- `_opt`-Pattern (optionale Sub-Pattern) — real im Parse-Match, Build und Eval.
- `_rep`-Pattern (null-oder-mehr Wiederholung) + `_ntcollect` (sammelnder Slot).
- `listofvalue`-Wertetyp — **Bau + Collection** (Teil 1): `_rep`/`_ntcollect` erzeugen ihn; er ist
  als Ganzes bindbar, vergleichbar, druckbar (Oracle serialisiert ihn). **Konsum-Ops folgen als
  Teil 2 (eigener Plan) im selben Sprint**, sobald Teil 1 real getestet ist.
- Inline-`_macro`/`_pattern` in Ausdrücken (Quirk 2) via memoisiertem NBuild-Knoten.
- Prelude-Demonstration (if-else, Listen-Literal, inline-Makro) + Korpus-Abnahme + Docs/ADRs.

**Später in DIESEM Sprint (eigener Folge-Plan):**
- **Listen-Konsum-Instruktionen** (`_len`/`_nth`/`_head`/`_tail`/Iteration) — **nicht** v4,
  sondern ein zweiter `plan`-Durchlauf *innerhalb* dieses Sprints, sobald der Parsing-/Collection-
  Teil steht und real getestet ist. Bis dahin sind Listen inert (nur als Ganzes bind-/vergleich-/
  druckbar) — das ist der Zwischenstand, kein Endzustand.

**Out (bewusst):**
- **Quirk 3** (mehrere Ausdrucks-Units pro Zeile / Statement-Separator) → Backlog (ADR-Eintrag).
- PEG-Backtracking, `_struct`, `_ntdefer`/short-circuit, echte Slot-gensym-Hygiene → bleiben v4.

## User stories

- Als Sprach-Autor will ich `if COND then X else Y` **und** `if COND then X` mit *einer*
  `if`-Regel definieren, damit beide Formen koexistieren (heute: youngest-wins, nur eine greift).
- Als Sprach-Autor will ich ein wiederholtes Konstrukt (z. B. `[ a b c ]`) mit `_rep` in eine
  Liste sammeln, damit variabel-lange Syntax überhaupt ausdrückbar ist.
- Als REPL/Programm-Autor will ich ein `_macro` direkt als Operand/Zuweisungswert schreiben
  (`a = _macro … _end`, `if c then _macro … _end`), ohne es vorher an einen Key zu binden.

## Features

- **`_opt`-Pattern** — ein optionaler Sub-Pattern-Block. Beim Match wird er versucht; fehlt sein
  führendes Terminal, wird er übersprungen und **seine Slots werden auf `Nil` gesetzt**. Das
  Makro erkennt Abwesenheit per `_brz`/Vergleich auf `Nil`. Akzeptanz: eine `if`-Regel mit
  `_opt _t else _nt Y _end` verarbeitet sowohl `if c then x` als auch `if c then x else y`.
- **`_rep`-Pattern + `_ntcollect`** — ein null-oder-mehr wiederholter Sub-Pattern; ein darin per
  `_ntcollect` markierter Slot sammelt jede Iteration in eine `listofvalue`, die an den Slot-Key
  gebunden wird. Akzeptanz: eine Regel mit `_rep`+`_ntcollect` bindet bei N Vorkommen eine Liste
  der Länge N; bei 0 Vorkommen die leere Liste.
- **`listofvalue`-Wertetyp** — neuer `value`-Zweig (`VList`) + Tag (`TList`), durchgezogen durch
  `type_of`, `coerce` (§6.2), `tag_ok` und die Oracle-Serialisierung. Akzeptanz: eine Liste lässt
  sich binden, per `==` gegen eine Liste vergleichen (Gleichheit), und `_print` zeigt sie
  deterministisch in `out.trace`.
- **Inline-Makro (memoisierter NBuild)** — der Pratt-Parser bekommt einen nud für `_macro`/
  `_pattern`, der einen `NBuild(tokens, memo)`-Knoten emittiert; `eval_node` baut den Wert beim
  ersten Erreichen und cached ihn im Knoten (build-once, stabile Identität). Gilt allgemein für
  Operanden **und** Zuweisungen (ASSIGN-RHS ist dann ein NBuild). Akzeptanz: `a = _macro 100 _end`
  und `if 1 < 2 then _macro … _end` bauen ohne Vorab-Bindung; wiederholte Eval desselben Knotens
  liefert dieselbe Makro-Identität (warmer Cache).

## Architecture & domain decisions

Diese graduieren beim Sprint-Cycle-Step-4 zu `docs/decisions.md`-Einträgen (Status accepted),
offene Details werden als `proposed` gesät und in `spec-design` geschärft.

- **AD-1 · `listofvalue` als `value`-Zweig `VList of value list` + `ttag TList`.** Landet in
  `types.ml`; erschöpfendes Matching (AGENTS.md-Codestyle) erzwingt das Durchziehen an jeder
  zentralen `value`/`ttag`-Match-Stelle (`type_of`, `coerce`, `tag_ok`, `oracle.value_str`,
  `eval_node`). Coerce-Zeile: `TList` ← `Key` deref-und-Tag-prüfen, roh `VList` bleibt, sonst
  Fehler. Elementtyp bleibt der Slot-Typ des gesammelten `_nt` (Element-Koerzierung pro Iteration),
  der Slot-DST hält am Ende die Liste — Detail für `spec-design`.
- **AD-2 · `_opt`-Präsenz = Slot-Reset auf `Nil`.** Ein nicht gematchter `_opt` setzt seine Slots
  explizit auf `Nil` (nicht „unbelegt lassen" — sonst greift das ACC/OP-Scratch-Aliasing aus der
  [[acc-op-aliasing-rule]] und ein Alt-Wert bliebe stehen). Kein neuer Wert-/Flag-Typ nötig.
- **AD-3 · Inline-Makro = memoisierter NBuild-Knoten.** Neuer `node`-Zweig
  `NBuild of tok list * value option ref` (oder mutable Feld). Parse bleibt seiteneffektfrei
  (§4.1): der nud erfasst nur die rohen Rumpf-Tokens + eine leere Memo-Zelle; **Eval** baut
  (vergibt `body_id`, friert `cap = !current` ein) und memoisiert.
  - **Bewusste Abweichung von §4.1** („re-evaluierter `_macro` = neue Identität, kalter Cache"):
    ein *inline-Literal* hat genau **eine** Identität über alle Aktivierungen (build-once). Das ist
    die vom User gewünschte Semantik und der ganze Sinn des Memos (warmer Body-Parse-Cache in
    Schleifen). ADR hält die Abweichung + Begründung fest.
  - Grammatik-Capture friert beim **ersten** Eval ein; bei Grammatik-Änderung zwischen
    Aktivierungen wäre das Memo veraltet — akzeptierte Einschränkung (Doku), praktisch irrelevant
    innerhalb einer Schleife.
- **AD-4 · Dispatch-Revision (revidiert ADR 0006).** `has_meta_block` darf einen Ausdruck mit
  Makro-Operand nicht mehr pauschal nach `UMeta` routen. Neue Regel: `UMeta` nur für (a) echten
  Meta-Kopf, (b) `_store`/`_delete` mit Meta-Block-Wert (UCore-`arg` kann keinen Makro halten),
  (c) `KEY = <meta-block>`-Bindung **solange `=` keine Grammatik-Regel ist** (Bootstrap, bevor
  ASSIGN_M installiert ist). Sonst `UExpr`, und der Pratt-Parser erzeugt `NBuild` für inline-Makros.
  Der grammatikabhängige Teil (c) macht die frühen Prelude-Bindungen weiter über `eval_build`
  laufen, spätere `K = _macro` über den ASSIGN-Pfad — Präzise Prädikat-Formulierung in `spec-design`.
- **AD-5 · Modulgrenzen (§12) bleiben.** Alles fügt sich in die bestehenden Module: `types.ml`
  (VList/TList/NBuild), `parse.ml` (opt/rep-Walk, `_macro`-nud, Dispatch-Revision), `build.ml`
  (build_pattern opt/rep/collect, `build` für NBuild-Tokens), `eval.ml` (coerce TList, collect-Bind,
  NBuild-Eval + Memo), `oracle.ml` (Listen-Serialisierung). Keine neuen Module (§12-Layout ist fix;
  eine falsche Grenze wäre eine Decision, kein Refactor).

**Grobe Abhängigkeitsordnung** (Feinschnitt in Pakete macht `spec-design`): Wertemodell (VList/
TList) → dann parallel {`_opt`, Inline-NBuild} (beide unabhängig vom Listenteil) → `_rep`/`_ntcollect`
(braucht VList) → Prelude/Korpus/Docs-Integration. Inline-NBuild hat den unmittelbarsten Nutzen
(entblockt die if/while-Experimente), `_opt` löst Quirk 1.

## Open questions

- **Element-Typ eines `_ntcollect`-Slots vs. Listen-Tag:** hält der Slot-DST am Ende eine `VList`
  (Tag `TList`), während die Element-Koerzierung dem inneren `_nt`-Typ folgt? Erwartete Antwort ja;
  `spec-design` fixiert die Koerzierungs-Interaktion.
- **`==` auf Listen:** Struktur-Gleichheit über `value list` — reicht OCaml-`=` auf dem ADT, oder
  braucht es eine eigene deep-equal-Funktion (Floats/NaN)? `spec-design` entscheidet.
- **Leere-Liste-Default für einen nicht erreichten `_rep`:** leere `VList` (analog AD-2 `_opt`→Nil).
  Bestätigen in `spec-design`.
- **Sprint-Slug** `patterns-inline` — ok? (sonst beim Branch-Anlegen in Step 4 ändern.)

## Abschluss (2026-07-26)

Sprint geschlossen. Der Plan beschreibt **nicht mehr**, was rauskam — hier der Abgleich, damit
spätere Leser nicht dem Scope oben vertrauen:

**Wie geplant geliefert:** `_opt`, `_rep` + `_ntcollect`, `listofvalue` (Bau/Collection),
Binding-ADT, inline `_macro`/`_pattern` via `NBuild`, Prelude-Demo, Korpus, Docs.

**Zusätzlich geliefert** (stand teils unter „Out (bewusst)"): `exec` als Makro-als-Ausdruck
(0018), Pre/Post-Inkrement (0017), `_ntdefer` + short-circuit `and`/`or` (0019), Ausdrucks-Block
`{ … }` + `loosest`-Präzedenzboden (0020), Statement-Trenner `:` (0021).

**Nicht geliefert:** Listen-Konsum-Instruktionen (`_len`/`_nth`/`_head`/`_tail`/Iteration). Waren
als Folge-Plan *in* diesem Sprint zugesagt, wurden nie geplant. Verschoben in einen eigenen Sprint
zusammen mit Strings, Instruktionssatz bewusst offen — siehe decisions.md 0022.

**Offene ADRs beim Abschluss:** 0016 (strikte Listen-Syntax), 0022 (Listen + Strings),
0023 (Rest von Quirk 3: Core-Ops sind Units, keine Ausdrücke). 0012 ist durch 0023 abgelöst.
