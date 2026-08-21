# Implementierungs-Spec — Interpreter #1 (Rewrite)

> **Historical snapshot (frozen).** This is the pre-implementation sketch of Interpreter #1.
> It is *not* the module contract — that is the **Module map** in `docs/architecture.md`.
> §12 in particular describes a `cache.ml` that was never built and names (`unit_parse`,
> `eval_build`) that no longer exist. Read it for the original reasoning, never as truth
> about the shipped system.


Ergänzt `konzept.md` v3, wiederholt es nicht; `§n` referenziert das Konzeptpapier. Kein Port des Prototyps (v3 §7.2/§10) — Wertemodell, Frames und Caches sind strukturell anders. Sprache: **OCaml**; erschöpfendes ADT-Matching macht fehlende Element×Rolle×Typ-Kombinationen zu Compile-Fehlern, und die Kombinatorik ist durch `key`/`lbl`/Frames gewachsen.

---

## 1. Wertemodell

```ocaml
type num   = Int of int | Flt of float          (* uint32-Packing: out, §11 *)
type gv    = int                                 (* Grammatik-Versionsnummer *)
type body_id = int                               (* eindeutig pro _macro-Konstruktion; 0 = Top-Level *)

type value =
  | Nil
  | Val   of num
  | Key   of string                              (* aktiv: _get, key-Atome (§4.4) *)
  | Term  of string
  | NT    of slot
  | Pat   of pelem list
  | Macro of macro
  | Lbl   of body_id * int                       (* Rumpf-Identität × Unit-Index (§6.2) *)

and macro  = { id: body_id; toks: tok list; cap: gv;
               mutable parse: body option }      (* lazy, §5; Cache lebt IM Wert *)
and slot   = { typ: ttag; dst: string; collect: bool }   (* collect: totes Feld, v4 *)
and pelem  = PTerm of string | PSlot of slot | POpt of pelem list | PRep of pelem list
and ttag   = TNil | TValue | TKey | TMacro | TPattern | TTerm | TNT | TLbl
```

`macro.id` ist zugleich Cache-Key (§5.2 Konzept: Wert-Identität, nicht Name) und `Lbl`-Rumpf-Identität. Zuweisung/Aliasing eines Makro-Werts kopiert den Record-Verweis — Identität bleibt, Cache wird geteilt. Genau richtig: `NOT_M = ISZERO_M` teilt den Rumpf-Parse.

---

## 2. Grammatik

```ocaml
type role = Nud | Led
type rule = { prec: int; right: bool; role: role; head: string;
              pattern: pelem list; macro: value }        (* Macro-WERT, Snapshot §3.2 *)
type grammar = { v: gv; nud: rule list StrMap.t; led: rule list StrMap.t }
```

- `StrMap` ist OCamls persistente Map — Snapshot O(1), `_expr` erzeugt `{ v = v+1; … }` (§3.1). Der Interpreter hält `current: grammar ref`; Makro-Werte halten ihre Capture-`grammar` (nicht nur die Nummer — die Nummer dient Cache-Keys und Dumps).
- Regelwert ist eine **Liste** pro Head (Vorbereitung PEG-geordnete-Wahl); im Rewrite hat jede Liste Länge 1, spätere Installation gleicher Head+Rolle **prepended** (jüngste gewinnt — dokumentierte Redefinitionssemantik).
- `result_key` aus der v2-Spec entfällt ersatzlos (dynamisches Result-Register, §4.3).
- `slotPrec` pro `PSlot` wie v2-Spec §2: folgt direkt ein `PTerm` → 0, sonst `prec` (`right` → `prec−1`).
  *(Korrigiert in decisions.md 0020: der `PTerm`-Fall ist `loosest` = −1, nicht 0 — sonst fallen
  prec-0-Operatoren wie `=` aus jedem terminal-gefolgten Slot.)*

---

## 3. Lexer und Pre-Scan

`lex.ml` tokenisiert die gesamte Quelle einmalig (§1.3). Token: `TNum of num | TWord of string`; Kommentar `;` bis Zeilenende; Newline als Pseudo-Token für die Segmentierung, danach verworfen.

**Pre-Scan** (rein lexikalisch, keine Grammatik):

1. **Unit-Grenzen Top-Level**: Newline trennt bei `_end`-Bilanz 0. Innerhalb einer Zeile segmentieren Core-Ops per **fester Arität** selbst (`_get X` zählt als ein Argument); ein Nicht-Core-Kopf öffnet eine Ausdrucks-Unit bis Zeilenende. Ergebnis: `units: tok array array`, wächst nicht (Quelle ist komplett).
2. **Top-Level-Labeltabelle**: Units mit Kopf `_label` → `name → unit_index` (§1.3). Duplikat = Ladefehler.

Dieselbe Segmentierung läuft später über Makro-Rümpfe (§5) — eine Funktion, zwei Aufrufer.

---

## 4. Parse — pro Unit, seiteneffektfrei

### 4.1 Unit-Dispatch

```ocaml
type unit_parse =
  | UCore  of coreop                  (* feste Arität, Operanden aufgelöst als arg *)
  | UMeta  of tok list                (* Kopf ∈ Meta: roh, eval_build zur Laufzeit *)
  | UExpr  of node                    (* Pratt-Parse *)
  | ULabel of string                  (* nur Tabelleneintrag, eval = Nil *)

and coreop = { op: opcode; args: arg list }
and arg    = AName of string | ADeref of string | ALit of num     (* ADeref = _get X *)

and node =
  | NLit  of value                    (* Zahl-Literal *)
  | NKey  of string                   (* bare Identifier: key-Atom, Koerzierung beim Bind *)
  | NRule of rule * node list         (* gebundene Slots in Pattern-Reihenfolge *)
```

`UMeta` bleibt Tokenliste: Meta-Instruktionen sind Laufzeit-Effekte (Grammatik-/Wert-Konstruktion), ihr „Parse" ist trivial. `_macro`-Konstruktion vergibt `body_id` und friert `cap` ein — das passiert bei **Eval**, nicht beim Parse (ein re-geparster, aber nie re-evaluierter `_macro` erzeugt keinen neuen Wert; ein re-**evaluierter** sehr wohl — neue Identität, kalter Cache; festgehalten als Semantik, nicht Bug).

### 4.2 Pratt + Pattern-Match

Wie v2-Spec §6, unverändert übernommen: `parse(minPrec)`, nud/led-Lookup per Head, `match` bindet auf Parser-Stack ohne Dict-Schreibzugriff und ohne Eval (§4.1-Invariante; `POpt`/`PRep` mit Checkpoint — tote, aber typisierte Zweige). Atome: Zahl → `NLit`, bare Identifier → `NKey` (kein Lookup, §7.1).

**Typ-Guard beim Match** prüft nur, was ohne Eval prüfbar ist: `NKey` gegen `TValue`/`TKey`/`TNil` ist immer match-fähig (Deref-Erfolg ist Laufzeitfrage); `NLit`/`NRule` prüfen ihren statischen Ergebnistag. Der Rest der Typprüfung wandert in die Bind-Koerzierung (§6.2) — Konsequenz des key-Atoms: der Parse kann Werttypen hinter Keys nicht kennen.

---

## 5. Frames und Rumpf-Parse

```ocaml
type frame = { fid: body_id; body: body; mutable ip: int; mutable result: value }
and  body  = { units: unit_parse array; labels: int StrMap.t }
```

- **Top-Level = Frame 0**, `body.units` werden lazy befüllt: Unit i wird beim ersten Erreichen mit `!current` geparst; Cache-Eintrag `(i ↦ gv × unit_parse)`; bei Wiedererreichen (Rückwärtssprung) Re-Parse **nur** wenn `gv` abweicht (§6.3). Labels aus dem Pre-Scan.
- **Makro-Frame**: erste Aktivierung parst den ganzen Rumpf mit `macro.cap` — Segmentierung wie §3, pro Unit Dispatch wie §4.1, Labeltabelle aus den `ULabel`-Units — und schreibt `macro.parse ← Some body`. Invalidiert nie (§5.2). Duplikat-Label im Rumpf = Fehler bei diesem Erstparse.
- Aktivierung = push Frame, `ip=0`, Units sequentiell evaluieren, pop, Rückgabe `result`. Stacktiefe begrenzen (CLI-Flag, Default 10⁴) — Rekursion ohne Abbruch soll als Fehler sterben, nicht als Stack-Overflow.

---

## 6. Eval

### 6.1 Unit-Eval → value

| Unit | Wert |
|---|---|
| `ULabel` | Nil |
| `UMeta` | Nil (`_macro`/`_pattern`/`_t`/`_nt` **als Argument** liefern Werte via `eval_build`; als Top-Unit-Kopf nur in `_store`/`=`-Form sinnvoll) |
| `UCore` Arithmetik | in-place-Write **und** Ergebniswert |
| `UCore` `_read` | gelesener Wert (zusätzlich Store in den Operanden-Key) |
| `UCore` `_store _delete _print _label _brz _brlz` | Nil |
| `UCore` `_exec` | Result der Aktivierung |
| `UExpr` | `eval_node` (§6.3) |
| bare-Atom-Unit (`UExpr`→`NKey`) | **ein Deref** (rvalue-Default) — trägt den `bare VAL`-Trick in ASSIGN_M |

Frame-Result-Register: jeder Nicht-nil-Unit-Wert überschreibt `frame.result` (§4.3). Arithmetik-als-Wert ist der Mechanismus, über den `ADD_M = _macro _add ACC OP _end` sein Ergebnis liefert.

### 6.2 Bind-Koerzierung (§4.4 inkl. Amendment)

Zentral in einer Funktion `coerce : ttag -> value -> value`, beim Slot-Bind und bei Core-Operanden identisch verwendet:

| Slot-Typ | `Key k` | sonst |
|---|---|---|
| `TKey` | roh | Fehler außer `Key` |
| `TValue` | `mem[k]`, muss `Val` sein; undef = Fehler | `Val` roh, sonst Fehler |
| `TNil` | **ein Deref** (rvalue-Default) | roh (Macro/Pat/Lbl/… ungeprüft) |
| `TMacro`/`TPattern`/`TTerm`/`TNT`/`TLbl` | ein Deref, Tag-Prüfung | Tag-Prüfung, roh |

Core-Operanden: `AName k` liest `mem[k]` (Arithmetik verlangt `Val`), Store-Ziel `AName k` schreibt `k`; `ADeref k` = eine zusätzliche Indirektion (Ziel: `mem[k]` muss `Key` sein; Wertposition: zwei Derefs). `_get` auf Nicht-Key = Laufzeitfehler mit beiden Tags im Text.

### 6.3 `eval_node` — Post-Order (§4.2)

```
eval_node (NLit v)      = v
eval_node (NKey k)      = Key k                        (* Koerzierung macht der BINDER *)
eval_node (NRule (r,ch))=
  vals = map eval_node ch                              (* Kinder vollständig ZUERST *)
  für (slot, v): mem[slot.dst] ← coerce slot.typ v
  activate r.macro                                     (* §5; kein Slot-Bind dort *)
```

Keine Temps, kein Buffer; die v2-Aliasing-Invariante gilt per Konstruktion (Kinder verwüsten ACC/OP *vor* dem Eltern-Bind).

### 6.4 Branches (§6.1/6.2)

`_brz K Z` (analog `_brlz`): `K` koerziert zu `Val`. Ziel `Z`:

1. `Z ∈ frame.labels` → statisch, lokal: `ip ← labels[Z]`.
2. sonst `mem[Z]` muss `Lbl (bid, idx)` sein → **Entrollen**: jüngsten Frame mit `fid = bid` suchen, Frames darüber poppen (deren Results verfallen), `ip ← idx`. Kein Treffer = Laufzeitfehler.
3. sonst Laufzeitfehler „weder lokales Label noch lbl-Key".

Lokale Labels **shadowen** also gleichnamige Keys — per Konvention (`X_L` vs. GROSS-Keys) kein Konflikt; die Auflösungsreihenfolge wird in der Fehlermeldung von Fall 3 genannt. `Lbl`-Erzeugung (`_lblof`) ist **nicht implementiert** (Prelude-TODO); der Werte-Zweig und die Entroll-Logik werden trotzdem gebaut und über einen Test-Hook (§9) geprüft, damit #jmp später nur noch die Instruktion braucht.

### 6.5 `_exec`

Operand koerziert mit einem Deref zu `Macro` (`_exec _get X` gibt die zweite Indirektion). Push/Pop wie §5, **kein** Slot-Binding, Unit-Wert = Frame-Result.

### 6.6 Top-Level-Sprünge

Vorwärts: Ziel-Index aus der Pre-Scan-Tabelle, übersprungene Units bleiben ungeparst/unausgeführt (§6.3 Konzept — Effekte inkl. `_expr` finden nicht statt). Rückwärts: Cache-Pfad §5.

---

## 7. eval_build — Meta-Schicht

Wie v2-Spec §4.2, mit drei Änderungen: (a) Lookups gehen gegen **das** Dict (`B` entfällt), (b) `_nt k` nimmt den Typ-Tag des aktuellen `mem[k]` (§3.3; fehlt der Key → Build-Fehler mit Hinweis auf Prelude-Vorbelegung), (c) `_macro` vergibt `body_id`, friert `cap = !current` ein, `parse = None`. `_expr`/`_exprright` lösen das Makro-Argument sofort auf (Wert-Snapshot in die Regel, §3.2) und setzen `current ← install …`.

---

## 8. Oracle-Serialisierung (§7.3)

Buffer-Diffing entfällt. Drei Artefakte, alle deterministisch:

```
out.dict     End-Dict, Keys sortiert:      ACC : value = 4
                                           ADD_M : macro#3 cap=v7
out.trace    _print-Ausgaben, eine pro Zeile, in Reihenfolge
out.parse    optional (Flag): pro geparster Unit/Rumpf
             (unit 12 gv=9 (rule ADD (rule MUL (lit 3) (key a)) (lit 2)))
```

Makro-Werte serialisieren als `macro#<body_id> cap=v<gv>` — Identitäten sind laufabhängig deterministisch (Vergabereihenfolge), also diffbar. Konformität: gleicher Input → identisches `out.dict` und `out.trace`; `out.parse` ist Parser-Regressionsnetz, kein Konformitätskriterium (Interpreter #2/#3 müssen intern nicht gleich parsen, nur gleich rechnen).

---

## 9. Korpus-Migration und neue Fälle

Bestehende 12 Fälle: `in.src` unverändert, `out.buffer` gelöscht, `out.dict`/`out.trace` vom Rewrite neu erzeugt und **von Hand abgenommen** (der Prototyp ist wegen Semantikänderungen — Result-Register, Bind-Koerzierung — kein automatisches Oracle mehr; Abweichungen je Fall dokumentieren).

Neue Pflichtfälle für die v3-spezifischen Mechanismen:

- `a = b = 5` mit Durchschreiben; danach `a + b` (Bind-Deref beider Pfade)
- Kanonisierung: `2 and 3`, `0 or 7`, `not 5` → 1/1/0
- Vergleichs-Matrix inkl. Float (`1.5 < 2`), Gleichheitsränder (`3 > 3`, `3 >= 3`)
- Frame-Label-Isolation: zwei Makros mit identischem `END_L`, verschachtelt aktiviert
- Rekursion: Makro mit `_brz`-Abbruch + `_exec` auf den eigenen Key (Countdown/Fakultät)
- Grammatik-Capture: Makro definieren, danach Regel umdefinieren, Makro aktivieren → altes Verhalten
- Top-Level-Rückwärtssprung über eine `_expr`-Unit (Cache-Re-Parse-Pfad)
- Vorwärtssprung über `_expr` → dahinter Nutzung der Syntax schlägt fehl (Negativ-Fall)
- Stacktiefen-Limit (Negativ-Fall, Rekursion ohne Abbruch)
- Entroll-Test via Hook: `--test-lbl name` injiziert einen `Lbl` auf ein Top-Level-Label in einen Key, `#jmp` darauf aus einem Makro heraus (§6.4, solange `_lblof` fehlt)

---

## 10. Fehler-Taxonomie

Vier Kanäle, jeder mit Quellposition (Token-Index → Zeile/Spalte aus dem Lexer) plus Kontext:

| Kanal | Beispiele | Kontext |
|---|---|---|
| LexError | ungültige Zahl | Position |
| ParseError | kein nud/led für Head, Pattern-Mismatch, Typ-Guard | Unit-Index, `gv` |
| BuildError | `_nt` auf undefiniertem Key, `_expr`-Argument kein Macro | Unit-Index |
| RunError | undef Deref, Arith auf Nicht-Val, Label-Miss, Lbl-Frame-Miss, `_get` auf Nicht-Key, Stacktiefe | Frame-Kette (`body_id`-Stack), ip |

`gv` in ParseError-Meldungen ist die Fehler-Reproduzierbarkeit aus Konzept-§11 — fällt mit den Cache-Keys gratis ab.

---

## 11. Scope — bewusst draußen

Listen/`_ntcollect`/Listen-Literal, `_struct`/PEG-Backtracking (Regel-Listen sind vorbereitet, §2), `_ntdefer`/short-circuit, Continuations (Entrollen ist einweg), `_lblof` (Hook statt Instruktion, §6.4/§9), `_token`/`_untoken`, uint32-Packing, statisches Slot-Typsystem (`_type`), Slot-Hygiene, Tokenizer ohne Spaces.

---

## 12. Modul-Layout

```
types.ml    value/macro/slot/pelem/ttag/rule/grammar/node/unit_parse/frame
lex.ml      Tokenizer, Segmentierung, Pre-Scan (Unit-Grenzen, Top-Labels)   (§3)
grammar.ml  persistente Maps, install, slotPrec                             (§2)
build.ml    eval_build, _macro-Identitäten, _expr                           (§7)
parse.ml    Pratt, match (seiteneffektfrei), Unit-Dispatch                  (§4)
frame.ml    Frame-Stack, Labeltabellen, Entrollen, Tiefenlimit              (§5,§6.4)
eval.ml     Unit-Eval, eval_node, coerce, Core-Ops, _exec, _get             (§6)
cache.ml    Top-Level-Unit-Cache (gv-Abgleich); Rumpf-Cache liegt im Wert   (§5)
oracle.ml   Dict-/Trace-/Parse-Dump                                         (§8)
main.ml     CLI (--parse-dump, --max-depth, --test-lbl), Korpus-Runner      (§9)
```

Richtwert ≤ ~1200 LOC — größer als das v2-Ziel (#1 „~500 Zeilen"), getragen von Frames, Koerzierung und zwei Cache-Ebenen; dafür entfällt `emit.ml` komplett.
