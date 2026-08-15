# Spec — Typsystem & Sequenz-Kern

Date: 2026-08-08 · Status: done · Plan: `artefacts/sequences-types/sprint-plan.md`

*Pflichtenheft* für `dynamic-workflow`. Wegwerf-Artefakt: die dauerhafte Wahrheit wandert am
Docs-Schritt nach `konzept.md` / `architecture.md` / `decisions.md`.

Teil **1 von 2** des Sprints. Teil 2 (`_quote` + `tok`-Spans + Prelude-Schicht + ADR 0016) bekommt
eine eigene Spec, weil er auf `string` aus dieser hier aufsetzt.

## Goal / problem

Listen sind seit `patterns-inline` **inert** — baubar über `_rep`/`_ntcollect`, bindbar, druckbar,
aber nicht lesbar, nicht schreibbar, nicht iterierbar ([types.ml:60](lib/types.ml:60)). Strings
fehlen ganz. Beides hängt an einem Typsystem, das den Element-Typ nicht ausdrücken kann: `_nt k`
schnappt sich den Typ aus dem *aktuellen Dict-Wert* ([build.ml:25-28](lib/build.ml:25)), weshalb die
Prelude Slot-Keys mit Dummies vorbelegen muss (`RUNMACRO = nop`, `OPD = nop`, `LIST = 0`) — und
weshalb `NIL_LIST` die Frage „Liste *wovon*?" nicht beantworten kann.

Diese Spec liefert das Fundament: deklarierte, parametrische Typen und eine element-typisierte
Sequenz, von der `string` der char-Fall ist.

## Scope

- **In:** `_type` declare-once · parametrisches `ttag` · `_nt` aus der Deklaration · Prelude ohne
  Vorbelegungs-Warze · Numerik ohne Typdimension (`f`-Varianten raus, `_float`/`_int` rein) ·
  Sequenz-Kern `_len`/`_nth`/`_setnth`/`_append` · `string` als char-Fall · Korpus dafür
- **Out:** `_quote`, `tok`-Spans, String-Literalsyntax, `/* */` (Spec 2) · Iteration, `struct`,
  Rang-Polymorphie, ADR 0016 (Prelude-Schicht, Spec 2) · `_t` → `_word` (BACKLOG 7) ·
  `_unpack`/`_unpackmacro` (BACKLOG 6) · Block-Delimiter, EOL (BACKLOG 1–2)

Bis Spec 2 landet, entstehen Strings **nur** über `_append` von Codepoints. Das ist unbequem und
Absicht — die Literalsyntax ist eine Grammatikfrage, keine Typfrage.

## Approach

Drei ineinandergreifende Änderungen, in dieser Reihenfolge (AD-7):

**1. Der Typ wandert vom Wert in die Deklaration.** `_type <key> <typ>` ist ein neuer Meta-Head
(kein Opcode) mit einer eigenen Registry `key → ttag`, getrennt vom Dict. `_nt k` liest ab jetzt
dort statt über `type_of` auf `mem[k]`. Zweite Deklaration desselben Keys = `BuildError`.

**2. `ttag` wird rekursiv.** `TList` (nicht-parametrisch) wird zu `TSeq of ttag`, plus `TChar`.
`string` ≡ `TSeq TChar`. Damit ist `listof listof value` frei ausdrückbar — die offene Frage aus dem
Plan löst sich, weil Rekursion billiger ist als eine Tiefenbeschränkung.

**3. Der Element-Typ sitzt am Wert, nicht am Slot.** `VList of value list` wird
`VSeq of ttag * seq`. Das ist dasselbe Argument, das in konzept §2.1 die Vektor-Alternative
erledigt hat: eine Angabe, die nur am `_store` hängt, überlebt weder Result-Register noch Slot-Bind
(§4.2). Konkret gebraucht wird es bei `_print`: ohne Element-Tag am Wert ist `VSeq [72; 105]`
ununterscheidbar „Hi" oder `[72, 105]`.

**Repräsentation der Sequenz** (offene Frage aus dem Plan, hiermit entschieden):
`Map.Make(Int)` aus der Stdlib, plus die Länge daneben —

```ocaml
module IntMap = Map.Make (Int)
type seq = { len : int; elems : value IntMap.t }   (* Schlüssel 0 … len-1 *)
```

O(log n) für `_nth`/`_setnth`/`_append`, persistent mit Structure-Sharing (dieselbe Eigenschaft, die
die Grammatik-Map schon nutzt, §3.1), und **null** handgeschriebene Baumlogik. Ein RRB-Trie wäre
schneller und ~300 Zeilen teurer; er bleibt jederzeit nachrüstbar, weil die Struktur vollständig
hinter den vier Opcodes liegt. Kein kompakter String-Repr in v1: ein `TSeq TChar` ist eine echte
Sequenz von Codepoints. Zwei Repräsentationen desselben Werts wären Normalisierungs-Bugs, und §2
nennt das ausdrücklich eine Repr-Frage für später.

## Behaviour delta

Gegen `docs/konzept.md` (das hier die `behaviour.md`-Rolle hat):

1. **Slot-Typen werden deklariert, nicht erraten.** `_nt k` ohne vorangegangenes `_type k …` ist ein
   `BuildError`. §3.3 (Typ-Snapshot aus dem Live-Dict) wird ersetzt; §9.1 (Slot-Keys vorbelegen)
   entfällt ersatzlos.
2. **Ein Key hat genau einen Typ, für immer.** Zweites `_type` auf denselben Key = `BuildError`,
   auch mit identischem Typ. Last-write-wins auf Typen gibt es nicht mehr.
3. **Typen sind parametrisch.** `listof value`, `listof listof value`, `string` sind schreibbar.
4. **Arithmetik hat keine Typdimension.** `_addf`/`_subf`/`_mulf`/`_divf` existieren nicht mehr;
   Programme, die sie nutzen, sind `ParseError`. `_float x` / `_int x` koerzieren explizit;
   `_divf a b` ≡ `_div _float a b`. Das Promotionsverhalten der Nicht-`f`-Ops ist unverändert.
5. **Sequenzen sind lesbar, schreibbar, wachsbar.** `_len s` · `_nth s i` · `_setnth s i v` ·
   `_append s v`, alle wertliefernd wie `_add` (Operanden komponieren nicht, ADR 0018).
6. **Wertsemantik.** `_setnth`/`_append` liefern eine **neue** Sequenz; die Eingabe bleibt
   unverändert. `a = b` teilt keinen mutierbaren Zustand (AD-4).
7. **`_len` auf einem Skalar ist `1`,** kein Fehler — hält „Skalar = Rang 0" offen (AD-5).
8. **`string` ist kein Sonderfall.** `_len`/`_nth`/`_setnth`/`_append` gelten unverändert; `_nth`
   auf `TSeq TChar` liefert einen int-Codepoint. `_print` auf `TSeq TChar` gibt Text aus, auf jeder
   anderen Sequenz die Elementliste.

## Components

| Modul | Änderung |
| --- | --- |
| [types.ml](lib/types.ml) | `ttag`: `TList` → `TSeq of ttag`, `+ TChar`. `value`: `VList` → `VSeq of ttag * seq`. `opcode`: `Addf`/`Subf`/`Mulf`/`Divf` raus, `Float`/`Int`/`Len`/`Nth`/`Setnth`/`Append` rein. Neu: `seq` + `IntMap`. |
| [build.ml](lib/build.ml) | `type_of` (Z. 20) verliert seine Rolle für `_nt`; `nt` (Z. 25-28) liest die Typ-Registry. Neuer Meta-Head `_type` mit Typ-Ausdrucks-Parser (`value`, `key`, `macro`, `pattern`, `term`, `nt`, `char`, `listof <typ>`, `string`). Declare-once-Guard. |
| [eval.ml](lib/eval.ml) | `tag_ok`/`coerce` (Z. 27-46) rekursiv über `TSeq`. Die sechs neuen Opcodes. `_print` für `TSeq TChar`. |
| [lex.ml](lib/lex.ml) | `core_arity` (Z. 13-20): vier `f`-Einträge raus; `_float`/`_int`/`_len` → 1, `_nth`/`_append` → 2, `_setnth` → 3. `_type` gehört **nicht** hierhin (Meta-Head, läuft bis EOL). |
| [parse.ml](lib/parse.ml) | `guard` (Z. 155-175): die drei `ttag`-Aufzählungen werden auf `TSeq`/`TChar` erweitert — hier zahlt sich das erschöpfende Matching aus, der Compiler zeigt jede Stelle. |
| [oracle.ml](lib/oracle.ml) | `ttag_str` (Z. 21) wird rekursiv (`seq(char)`, `seq(seq(value))`). **Ändert das `out.parse`-Format → Korpus muss neu geblesst werden.** |
| [prelude.txt](prelude/prelude.txt) | Vorbelegungen (`RUNMACRO = nop`, `OPD = nop`, `LIST = 0`) durch `_type`-Deklarationen ersetzen. |

Keine Modulgrenze verschiebt sich — §12 des Interpreter-Specs bleibt wie er ist.

## Strategy

- **Test:** core · **e2e:** no
- **Modules to test:** `build.ml` (Typ-Ausdrucks-Parse, declare-once, `_nt`-Auflösung) ·
  `eval.ml` (die sechs Opcodes, `coerce`/`tag_ok` über verschachtelte `TSeq`, Wertsemantik von
  `_setnth`/`_append`) · `parse.ml` (Bind-Guard mit parametrischen Tags) · plus Korpus als
  unabhängiges Orakel
- **Implementation — technique:** direct
- **Implementation — execution:** inline

## Implement packages

Reihenfolge ist bindend (AD-7). Commit nach jedem Paket.

1. **`ttag` parametrisch** — `TList` → `TSeq of ttag`, `TChar` dazu; `tag_ok`/`coerce`/`guard`/
   `ttag_str` nachziehen. Rein mechanisch, compilergeführt, noch ohne neue Sprachfläche.
   Files: `lib/types.ml`, `lib/eval.ml`, `lib/parse.ml`, `lib/oracle.ml`, `lib/build.ml`
2. **`_type` declare-once** — Meta-Head, Typ-Ausdrucks-Parser, Registry, Doppel-Deklaration als
   `BuildError`. Files: `lib/build.ml`, `lib/types.ml`
3. **`_nt` aus der Deklaration + Prelude entwarzen** — `nt` liest die Registry statt `type_of`;
   fehlende Deklaration = `BuildError`; Prelude-Dummies raus. Files: `lib/build.ml`,
   `prelude/prelude.txt`
4. **Numerik** — vier `f`-Opcodes raus, `_float`/`_int` rein, Korpusfälle auf die Koerzierungsform.
   Files: `lib/types.ml`, `lib/lex.ml`, `lib/eval.ml`, `corpus/`
5. **Sequenz-Kern** — `seq` über `IntMap`, `VList` → `VSeq`, die vier Opcodes, Wertsemantik.
   Files: `lib/types.ml`, `lib/eval.ml`, `lib/lex.ml`, `lib/parse.ml`
6. **`string` als char-Fall** — `TSeq TChar` durchgängig, `_nth` → Codepoint, `_print` als Text.
   Files: `lib/eval.ml`, `lib/oracle.ml`, `corpus/`

## Acceptance criteria

- [x] `_type X value` gefolgt von `_type X value` ist ein `BuildError`
- [x] `_nt K` ohne vorherige `_type`-Deklaration ist ein `BuildError`
- [x] `_type L listof listof value` baut und `_nt L` bindet eine verschachtelte Sequenz
      — *aber nur mit Keys als Elemente*: der statische Bind-Guard (§4.2) hält jeden
      Regel-Ausdruck für einen Wert, also ist ein direkt geschachteltes Literal ein
      `ParseError`. Festgehalten als BACKLOG 9, nicht hier gefixt.
- [x] `prelude/prelude.txt` enthält keine Dummy-Vorbelegung mehr; `dune test` bleibt grün
- [x] `_addf` ist ein `ParseError`; `_div _float a b` liefert, was `_divf a b` lieferte
- [x] `compare-matrix` im Korpus bleibt grün (Promotion unverändert)
- [x] `[ 1 2 3 ]` ist mit `_nth` lesbar, mit `_setnth` aktualisierbar, mit `_append` erweiterbar
- [x] `_setnth`/`_append` lassen die Eingabe-Sequenz nachweisbar unverändert (Wertsemantik)
- [x] `_len` auf einem Skalar liefert `1`
- [x] eine über `_append` von Codepoints gebaute `TSeq TChar` druckt als Text; `_len` = Zeichenzahl;
      `_nth … 0` = Codepoint
- [x] Korpus nach `--bless` handgeprüft — in drei Schritten, jeder für sich gelesen: Paket 1 gar
      kein Diff (kein Fall bindet je an einen Listen-Slot, der erwartete `out.parse`-Wechsel trat
      nie ein), Paket 3 reine Löschung von 168 Dummy-Dict-Zeilen ohne einen einzigen geänderten
      Wert, Paket 5 nur der Formatwechsel `list =` → `seq(value) =` in `out.dict`/`out.trace`.

## Verification

```bash
dune build && dune test
```

`dune test` fährt beide Netze: 80 Alcotest-Fälle und das Korpus-Gate (23 Fälle, wachsend). Nach dem
`ttag_str`-Formatwechsel einmal gezielt:

```bash
dune exec bin/main.exe -- --corpus corpus --prelude prelude/prelude.txt --bless
```

`--bless` überschreibt das handfreigegebene Orakel — der Diff **muss** vor dem Commit gelesen
werden (§9), sonst frieren Regressionen als „erwartet" ein.

## Open questions

- **Registry-Ort für `_type`** — eigener `StrMap` neben dem Dict, oder ein zweites Feld am
  Dict-Eintrag? Ersteres hält §1.1 („der Dict hält *Programm*zustand") sauber, letzteres spart eine
  Struktur. Implementierungsfrage, keine Sprachfrage — Paket 2 entscheidet.
- **`_int` auf einem negativen Float** — Trunkierung Richtung Null oder Richtung −∞? Nicht in §2
  geregelt; Paket 4 setzt Trunkierung-Richtung-Null (C/OCaml-Konvention) und hält einen Korpusfall
  darauf fest.
- **Doku-Nacharbeit (nicht in dieser Spec, aber fällig):** konzept §3.3 und §9.1 beschreiben den
  Typ-Snapshot und die Vorbelegung, die hier verschwinden; §1.4 listet die `f`-Opcodes. Das ist
  `maintain-docs` am Sprintende. Ebenso §1.3, das nach AD-8 zu grob ist.
