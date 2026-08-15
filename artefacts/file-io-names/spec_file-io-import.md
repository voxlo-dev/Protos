# Spec — Datei-I/O & Import

Date: 2026-08-15 · Status: approved · Plan: [sprint-plan.md](artefacts/file-io-names/sprint-plan.md)

Spec 1 von 2 im Sprint `file-io-names`. Setzt ADR **0051–0054** um. Der Rename-Pass
(ADR 0055/0056) ist Spec 2 und fasst diese Dateien ein zweites Mal an — bewusst getrennt, damit
der `out.dict`/`out.parse`-Diff des Renames nicht mit neuen Korpusfällen vermischt wird.

## Goal / problem

Protos kann Text als Wert halten, aber nicht mit der Welt austauschen: herein kommt nur eine Zeile
stdin (die der Kern zu einer Zahl rät), heraus kommt nichts außer `_print`. Diese Spec öffnet den
Interpreter in beide Richtungen und macht Protos-Quelle nachladbar — `import` wird eine
Prelude-Regel, keine CLI-Flagge.

## Scope

- **In:** `_read <key> <pfadkey>` / `_write <key> <pfadkey>`; `_read`(stdin) → `_input` mit
  String-Ergebnis; String-Fall für `_int`/`_float`; `_exec` auf einem String (live getrieben);
  `import "…"` als Prelude-Regel; Quellenidentität in Fehlermeldungen (ADR 0054); Korpus-Fälle
  für all das plus die dafür nötige Runner-Änderung.
- **Out:** die Renames aus AD-5 außer `_input` (→ Spec 2); `_word`/Backlog 7 (→ Spec 2);
  Prelude-Aufteilung in Schichten (Sprint-Plan, „Explizit raus"); Import-Idempotenz — es gibt
  keine, ein zweimal importiertes File läuft zweimal (ADR 0053, dokumentiert statt gebaut, weil
  ohne Prelude-Aufteilung kein Diamant entsteht); Streams/Handles (ADR 0051).

## Approach

Zwei Befunde aus dem Code korrigieren die Skizze des Plans:

**Ein Pfad ist ein Key, kein Literal.** Der Plan schreibt `_read SRC "lib.prs"`. Das geht nicht:
Core-Operanden scannt [parse.ml:288](lib/parse.ml#L288) als rohe Tokens, der Pratt-Parser läuft
dort nie — und `"…"` ist seit ADR 0041 eine *Grammatikregel*, kein Lexerfeature. Die Segmentierung
([lex.ml:13](lib/lex.ml#L13)) würde bei Arität 2 die Tokens `"` und `lib.prs` als die beiden
Operanden nehmen. Also: **beide Operanden sind Keys/Werte**, und das Literal baut die
`import`-Regel im Pattern über `_quote` — genau wie `STR_M` es in
[prelude.prs:38](prelude/prelude.prs#L38) schon tut. Das ist keine Einschränkung, sondern die
konsequente Fortsetzung von ADR 0041: der Kern kennt keine Anführungszeichen.

**Die Fehlerdekoration darf nur einmal laufen.** [eval.ml:339](lib/eval.ml#L339) hängt beim
Verlassen Zeile *und* `Frame.context ()` an. Ein verschachtelter Trieb würde beides doppelt
anhängen. Lösung: der Treiber wird zerlegt in eine undekorierte Schleife und einen Dekorator, und
der Dekorator markiert sein Ergebnis mit einer eval-internen Ausnahme `Located of exn`, die äußere
Dekoratoren durchreichen und der öffentliche Einstieg auspackt. **Die innerste Dekoration gewinnt** —
das ist die richtige, weil `Frame.context ()` den ganzen Stack sieht, also den äußeren Aufruf schon
enthält.

Der Rest ist geradeaus: `_exec` auf einem String dekodiert, tokenisiert und treibt live über
denselben Schleifenkörper wie der Top-Level (ADR 0053), womit eine importierte Datei ihre eigene
Grammatik für ihre eigenen Folge-Units sieht. Pfade lösen **gegen das aktuelle Arbeitsverzeichnis**
auf (offene Frage 1 des Plans, entschieden); der Korpus-Runner `chdir`t dafür in das Fallverzeichnis.

## Behaviour delta

Das Projekt hat kein `behaviour.md` — `docs/konzept.md` füllt die Rolle. Diese Spec ändert dort
§1.4 (Instruktionssatz), §6.5 (`_exec`) und §10 (Fehlerkontext). Der Delta in Regelform:

1. **`_read K P`** liest die ganze Datei unter dem Pfad in `P` und legt sie als String in `K`.
   Ergebniswert ist der String (ACC/OP-Idiom wie die Sequenz-Ops). `P` muss einen
   `TSeq TChar`-Wert halten; alles andere ist ein `RunError`. Eine nicht lesbare Datei ist ein
   `RunError`, **der den Pfad im Text nennt**.
2. **`_write K P`** schreibt den String aus `K` in die Datei unter dem Pfad in `P`, legt eine
   bestehende Datei an bzw. überschreibt sie vollständig. Ergebnis ist Nil. `K` muss einen
   String halten; ein nicht schreibbarer Pfad ist ein `RunError` mit dem Pfad im Text.
3. **`_input K`** liest eine Zeile von stdin und legt sie **als String** in `K`, Ergebnis der
   String. Der Zeilenumbruch gehört nicht dazu. `_input` kann nicht mehr an „not a number"
   scheitern — EOF bleibt ein `RunError`.
4. **`_int X` / `_float X`** akzeptieren zusätzlich einen String-Operanden und konvertieren ihn
   (nach `String.trim`). Ein nicht konvertierbarer String ist ein `RunError`. Damit ist die
   Zahlkonversion **optional statt unausweichlich** — sie steht dort, wo der Nutzer sie hinschreibt.
5. **`_exec X`** unterscheidet nach dem Operandentyp: ein Makro wird aktiviert (unverändert),
   **ein String wird tokenisiert und wie ein verschachtelter Top-Level getrieben** — Unit für Unit
   parsen-dann-auswerten, sodass eine Regel, die die Quelle installiert, für ihre eigenen
   *folgenden* Units gilt und für alles danach. `Nil` bleibt ein No-op (ADR 0015). Dict, Grammatik
   und Body-Id-Zähler sind geteilt, nicht gestapelt.
6. **Jede Quelle hat einen Namen**, und `LexError`/`ParseError`/`BuildError`/`RunError` nennen ihn
   neben der Zeile: `"moin" (Zeile 3 in lib.prs)`. Der Name reist am Token (`tok.src`), überlebt
   also den lazy geparsten Makro-Rumpf. Die §10-Frame-Kette benennt einen verschachtelten
   Top-Level als `top-level (lib.prs)` statt als zweites nacktes `top-level`.
7. **Pfade lösen gegen das aktuelle Arbeitsverzeichnis auf** — nicht gegen die importierende
   Datei. `_read` ist auch eine Daten-Op und weiß nicht, wer sie aufgerufen hat.
8. **`import "pfad"`** ist eine Prelude-Regel über `_read` + `_exec`, kein Core-Support. Kein
   Load-Once: zweimal importiert heißt zweimal ausgeführt.

## Components

### `lib/types.ml`

- `tok` bekommt `src : string` (`""` = synthetisch/keine Quelle) neben `line`. Dasselbe Argument
  wie ADR 0043 für die Spans: ein Makro-Rumpf ist ein `Array.sub` und muss seine Herkunft
  mittragen. Alle ~97 Match-Sites matchen auf `t.k`, brechen also nicht; `tw` setzt `src = ""`.
- `describe_tok` rendert `%S (line %d in %s)`, fällt auf die heutige Form zurück wenn `src = ""`.
- `frame` bekommt `src : string` — der Name des Stroms, den dieser Frame treibt (`""` für
  Makro-Frames, die ihre Herkunft über die Tokens tragen).
- **Neu, aus zwei Modulen hierher gezogen:** `seq_of_string : string -> value` (heute
  `Parse.utf8_codepoints` + `seq_of_list TChar`, [parse.ml:157](lib/parse.ml#L157)) und
  `string_of_seq : seq -> string` (heute `Oracle.char_seq_text`,
  [oracle.ml:27](lib/oracle.ml#L27)). Ab jetzt brauchen sie drei Module: `parse` (Literal),
  `oracle` (Serialisierung), `eval` (`_read`/`_write`/`_exec`/Casts). Genau die Begründung, mit
  der `seq_of_list` schon dort steht ([types.ml:188](lib/types.ml#L188)) — die Repräsentation
  hat ihre Konstruktoren bei sich. *Bewusst kein neues Modul:* das wäre eine §12-Änderung, also
  eine Entscheidung (AGENTS.md), und `types.ml` trägt dieselbe Rolle schon.

### `lib/lex.ml`

- `tokenize : ?src:string -> string -> tok array`, schreibt `src` in jedes Token.
- `core_arity`: `_read` → `Some 2`, neu `_write` → `Some 2`, neu `_input` → `Some 1`.

### `lib/parse.ml`

- `opcode_of`: `_input` → `Input`, `_read` → `Read` (neue Bedeutung), `_write` → `Write`.
- `utf8_codepoints` entfällt (→ `types.ml`), `_quote`-Arm ruft `seq_of_string`.

### `lib/oracle.ml`

- `char_seq_text` entfällt (→ `types.ml`), Aufrufer auf `string_of_seq`.

### `lib/frame.ml`

- `context ()`: ein Frame mit `fid = 0` und `src <> ""` rendert `top-level (%s)`.

### `lib/eval.ml` — der Kern der Arbeit

- `opcode`: `Read` behält den Namen, **wechselt aber die Bedeutung** (Datei statt stdin); neu
  `Write` und `Input`. Der Compiler zeigt jede Fundstelle: die `_ -> raise` Aufzählungen in
  `seq_op` ([eval.ml:134](lib/eval.ml#L134)) und `apply_arith`
  ([eval.ml:165](lib/eval.ml#L165)) sind exhaustiv aufgelistet und brechen absichtlich.
- Ein Helfer `as_text : value -> string` = `coerce (TSeq TChar)` + `string_of_seq`. Nutzt den
  bestehenden Bind-Guard, statt einen zweiten Typcheck zu erfinden.
- `Read` / `Write`: OCaml-`open_in_bin`/`open_out_bin` mit `Fun.protect`, jede `Sys_error` in
  einen `RunError` übersetzt, **der den Pfad enthält**. Die Helfer stehen heute in
  [bin/main.ml:18](bin/main.ml#L18) — dorthin gehören sie nicht mehr allein; `eval.ml` bekommt
  eigene (main.ml behält seine für den Runner, der keine Protos-Werte kennt).
- `Input`: `input_line stdin` → `seq_of_string`. Die
  `int_of_string`/`float_of_string`-Kaskade ([eval.ml:297](lib/eval.ml#L297)) entfällt **ersatzlos**.
- `arg_value` / `ACast`: `ToInt`/`ToFloat` auf `VSeq (TChar, _)` → `as_text`, `String.trim`,
  `int_of_string`/`float_of_string`, bei `Failure` ein `RunError` der den Text nennt.
- **Treiber-Umbau.** `toplevel_unit` und die `go`-Schleife aus `drive_frame0` wandern in die
  `let rec … and`-Kette (`exec` muss sie erreichen). Zerlegung:
  - `drive_units ~src toks` — Frame push, Schleife, pop, Ergebnis. Keine Dekoration.
  - `locate ~src ~cur f` — der Dekorator: fängt `RunError`/`ParseError`/`BuildError`/`LexError`,
    hängt Zeile+Quelle (und für `RunError` `Frame.context ()`) an und wirft `Located e`.
    `Located` fliegt unverändert durch — die innerste Dekoration gewinnt.
  - `drive_frame0 ~src toks` — öffentlich, ruft beides und packt `Located e` zu `e` aus.
    Signatur-Änderung, Aufrufer in `bin/main.ml`.
  - `exec` auf `VSeq (TChar, _)`: `as_text` → `Lex.tokenize ~src` → `drive_units`. Der `src`-Name
    des verschachtelten Stroms ist **der Pfad, unter dem er zuletzt gelesen wurde**. Den kennt
    `_exec` nicht — deshalb: `_read` merkt sich beim Speichern nichts, sondern `_exec` benennt den
    Strom nach dem *Key*, aus dem er kam (`AName k` → `"<_exec " ^ k ^ ">"`). Ehrlich und
    ausreichend: der Key steht im Quelltext der `import`-Regel, und die Zeilennummern innerhalb
    des Stroms stimmen. *(Der Pfad selbst wäre schöner, kostet aber eine Herkunft am Wert —
    außerhalb dieser Spec; siehe Open questions.)*

### `bin/main.ml`

- `Lex.tokenize ~src` an allen vier Stellen: Prelude → `"<prelude>"`, Quelldatei → ihr Pfad,
  Korpusfall → `<case>/in.src`, REPL → `"<repl>"`.
- **Korpus-Runner:** `run_case` löst `dir` absolut auf, `Sys.chdir` in das Fallverzeichnis um
  `run_source` herum, `Fun.protect` zurück. Damit findet ein Fall seine Fixture-Dateien und
  schreibt in sein eigenes Verzeichnis. Danach löscht der Runner jede Datei `*.tmp` im
  Fallverzeichnis — unter `dune test` ist das ohnehin die `_build`-Kopie, aber `--bless` läuft aus
  dem Repo-Root und würde sonst Artefakte einchecken. `.gitignore` bekommt `corpus/*/*.tmp` als
  zweites Netz.

### `prelude/prelude.prs`

Neue Schicht direkt **nach** der String-Literal-Schicht ([prelude.prs:36](prelude/prelude.prs#L36)),
weil sie deren `_quote`-Idiom braucht, aber vor allem, was Import benutzen könnte:

```
/* --- Import --- */
_type IMPPATH string
IMPORT_M = _macro
  _read IMPSRC IMPPATH
  _exec IMPSRC
_end
_expr 95 _pattern _t import _quote _t " _nt IMPPATH _t " _end _end   IMPORT_M
```

`IMPPATH`/`IMPSRC` sind globale Keys — ein verschachtelter Import überschreibt sie. Ungefährlich,
weil `_read` vor `_exec` fertig ist und `exec` den Wert einmal dereferenziert, bevor es treibt;
gehört aber als Kommentar in die Prelude und in `docs/prelude.md`.

## Strategy

- **Test:** core · **e2e:** no
- **Smoke script:** —
- **Modules to test:** `lib/eval.ml` (die drei neuen Ops, der String-Cast, `_exec`-auf-String,
  der Treiber-Umbau), `lib/types.ml` (`seq_of_string`/`string_of_seq` round-trip inkl. UTF-8
  mehrbyte), `lib/lex.ml` (Arität + `src` am Token), `lib/frame.ml` (Kette mit `src`).
  **Explizit per Unit-Test, nicht per Korpus: das Fehlermeldungs-Format aus ADR 0054** — `out.error`
  speichert nur die Fehler*klasse* ([main.ml:104](bin/main.ml#L104)), der Korpus sieht den Text
  also nie.
- **Implementation — technique:** direct
- **Implementation — execution:** subagent-driven: dynamic
- **e2e test case:** —

## Implement packages

Sechs, in dieser Reihenfolge, Commit pro Paket. **Korpus-Bless pro Paket, nie einmal am Ende.**

- **P1 — Textcodec zentralisieren** — `seq_of_string`/`string_of_seq` nach `types.ml`, Aufrufer
  umstellen. Reiner Refactor: der Korpus muss **byte-identisch** bleiben, das ist der Test.
  · files: `lib/types.ml`, `lib/parse.ml`, `lib/oracle.ml`, `test/test_protos.ml`
- **P2 — Quellenidentität** — `tok.src`, `frame.src`, `describe_tok`, `Frame.context`,
  `Lex.tokenize ~src`, `drive_frame0 ~src`, alle Aufrufer in `bin/main.ml`. Noch ohne
  Treiber-Umbau. Korpus unverändert (nur Klassen in `out.error`) — Unit-Tests tragen hier.
  · files: `lib/types.ml`, `lib/lex.ml`, `lib/frame.ml`, `lib/eval.ml`, `bin/main.ml`, `test/test_protos.ml`
- **P3 — `_input` + String-Casts** — Opcode `Read`→`Input`, `_read`→`_input` in
  `core_arity`/`opcode_of`, stdin liefert String, Zahlkaskade raus, `_int`/`_float` bekommen den
  String-Fall. **Vorher `_read` in `prelude/` und `corpus/` greppen** und mitziehen.
  · files: `lib/types.ml`, `lib/lex.ml`, `lib/parse.ml`, `lib/eval.ml`, `prelude/prelude.prs`, `corpus/`, `test/test_protos.ml`
- **P4 — `_read`/`_write` Datei-Ops** — neue Opcodes, `as_text`, I/O-Helfer, `RunError` mit Pfad.
  Runner-`chdir` + `*.tmp`-Aufräumen + `.gitignore` gehören hierher, weil der erste schreibende
  Korpusfall sie braucht. Korpus: `file-roundtrip` (`_write` dann `_read`, Ergebnis im Dict),
  `file-missing` (`out.error` = `RunError`).
  · files: `lib/types.ml`, `lib/lex.ml`, `lib/parse.ml`, `lib/eval.ml`, `bin/main.ml`, `.gitignore`, `corpus/`, `test/test_protos.ml`
- **P5 — `_exec` auf String** — Treiber-Umbau (`drive_units`/`locate`/`Located`), `exec`-Arm für
  Strings. Korpus: `import-grammar` (eine Fixture-Datei installiert eine `_expr`-Regel, der Fall
  benutzt sie **danach** — der validierende Fall für ADR 0053), `import-error` (Fehler in der
  Fixture, `out.error` = die richtige Klasse; die Quellenangabe prüft ein Unit-Test).
  · files: `lib/eval.ml`, `corpus/`, `test/test_protos.ml`
- **P6 — `import`-Regel in der Prelude** — die Schicht oben, plus Korpusfall `import-prelude`
  (`import "lib.prs"`, `+prelude`, Fixture daneben). Akzeptanz aus dem Sprint-Plan: **`import`
  steht in keiner Zeile OCaml.**
  · files: `prelude/prelude.prs`, `corpus/`, `test/test_protos.ml`

## Acceptance criteria

- [ ] `_write K P` gefolgt von `_read K2 P` liefert in `K2` denselben String wie in `K` (Round-Trip,
      inklusive eines Nicht-ASCII-Zeichens).
- [ ] `_read` auf einen nicht existierenden Pfad ist ein `RunError`, dessen Text den Pfad enthält.
- [ ] `_read`/`_write` mit einem Nicht-String-Operanden in Pfadposition ist ein `RunError`.
- [ ] `_input K` legt die stdin-Zeile als String (`TSeq TChar`) in `K`; eine nicht-numerische
      Zeile ist **kein** Fehler mehr.
- [ ] `_int X` auf einem String `" 42 "` ergibt `Int 42`; auf `"abc"` einen `RunError`.
- [ ] `_exec` auf einem String, der `_expr …` enthält, installiert die Regel, und eine **spätere
      Unit desselben Strings** parst bereits damit.
- [ ] Nach einem `_exec`-auf-String gilt die installierte Regel auch für die folgenden Units des
      *aufrufenden* Stroms.
- [ ] `_exec` auf einem String bleibt ein No-op für `Nil` und aktiviert Makros unverändert.
- [ ] Ein Fehler in einem per `_exec` getriebenen String nennt Zeile **und** Quelle, und die
      §10-Frame-Kette erscheint **genau einmal**.
- [ ] Ein Fehler in einem lazy geparsten Makro-Rumpf nennt die Quelle, in der der Rumpf *steht*.
- [ ] `import "x.prs"` lädt und führt aus; `import` kommt in keiner `.ml`-Datei vor.
- [ ] Der Korpus ist nach P1 byte-identisch zum Stand davor.
- [ ] `dune test` grün; nach `--bless` aus dem Repo-Root ist `git status` sauber.

## Open questions

Keine blockierenden. Zwei bewusst offen gelassene Punkte, beide außerhalb dieser Spec:

1. **Der `src`-Name eines `_exec`-Stroms ist der Key, nicht der Pfad.** Ein String im Dict trägt
   keine Herkunft; ihm eine zu geben hieße, den Wert zu erweitern (`VSeq` mit Provenienz) oder eine
   Nebentabelle zu führen — beides ein Wertemodell-Eingriff, den ADR 0051 gerade vermieden hat.
   Kandidat für einen späteren ADR, wenn Imports verschachtelt genug werden, dass der Key nicht
   mehr reicht.
2. **Keine Import-Idempotenz** (ADR 0053, hier nur dokumentiert). Wird relevant, sobald die
   Prelude in Schichten zerfällt — das ist im Sprint-Plan explizit draußen und damit der
   natürliche Zeitpunkt, ein Load-Once zu entscheiden.
