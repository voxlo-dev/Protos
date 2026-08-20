# T-027 — Der Write-Back fällt: ein Kern-Op liefert einen Wert

- **Summary:** Arithmetik, Sequenz-Ops, `_typeof`, `_input` und `_read` schreiben ihr Ergebnis heute ins Target ihres ersten Operanden; künftig liefern sie es nur noch, und wer es behalten will, weist es zu
- **Category:** decision
- **Importance:** high
- **Effort:** M
- **Depends on:** `T-003`

## Why

Die ACC/OP-Regel aus konzept §6.1 — *jeder Kern-Op schreibt sein Ergebnis in seinen ersten
Operanden* — war sinnvoll, solange ein Kern-Op eine **Unit** war: eine Unit liefert nichts
weiter, also musste das Ergebnis irgendwo landen. Sobald ein Kern-Op ein Ausdruck ist, hat es
einen Ort, und der Write-Back wird von einer Notwendigkeit zu einer versteckten Nebenwirkung.

Was sie kostet, steht in `T-015` ausbuchstabiert: `_len s` **ersetzt `s` durch seine Länge**
([eval.ml:131](../lib/eval.ml#L131)). Der Rest der Sitzung scheitert an `expected a sequence`,
und die Ursache liegt drei Zeilen zurück. ProScript merkt es nie, weil `lengthof` und `[ ]` vorher
in ein TEMP kopieren — die Zerstörung ist von der Oberfläche aus unsichtbar und trifft nur den,
der den Kern von Hand schreibt.

Der Preis ist die halbe Prelude. `EQ_M`/`NE_M`/`LT_M`/`GE_M` bestehen aus dem nackten `ACC - OP`
mit dem Kommentar *"keine Zuweisung nötig da ACC sowieso belegt wird"*; fällt der Write-Back,
liest das anschliessende `_exec ISZERO_M` ein veraltetes `ACC`. Das ist bekannt und akzeptiert,
und es ist der Grund, warum `T-028` daneben steht.

**Das Result-Register hängt mit dran.** [eval.ml:317](../lib/eval.ml#L317) hält heute fest:
*letzter nicht-nil-Wert gewinnt*. Diese Regel existiert nur, damit Effekt-Ops das Register nicht
klobbern. Liefern `_store`, `_del` und `_setnth` einen Wert, ist sie nicht mehr haltbar —
und sie wird auch nicht mehr gebraucht.

## What

Zwei Dinge, die nur zusammen Sinn ergeben:

- **Kein Kern-Op schreibt mehr implizit.** `_add`, `_sub`, `_mul`, `_div`, `_mod`, `_and`, `_or`,
  `_xor`, `_len`, `_nth`, `_typeof`, `_input`, `_read` liefern ihr Ergebnis und sonst nichts.
  Wer es behalten will, schreibt `X = …`. Die Ops, deren *Zweck* der Effekt ist — `_store`,
  `_del`, `_setnth`, `_append`, `_write`, `_print` — behalten ihn und liefern zusätzlich einen
  Wert (`_del` und `_setnth` den alten).
- **Ein Makro liefert den Wert seiner letzten Unit**, ohne Nil-Sonderregel. Die
  „bare `VAL` = Ergebnis"-Konvention aus `ASSIGN_M` wird damit überflüssig.

Was das *nicht* ist: die übrigen Teile von `T-015`. Ein Sequenz-Initialisierer, `_append` als
Konkatenation und `_char` bleiben im Backlog — sie sind eigene Sprachentscheidungen und nicht
Kollateral dieser hier.

## Links

Kippt konzept §6.1 (ACC/OP-Regel). Löst die „non-destructive readers"-Hälfte von `T-015`;
der Rest von `T-015` bleibt offen. Revidiert nicht ADR 0037 (Wertsemantik) — nur die Frage, ob
das Ergebnis *zurückgeschrieben* wird. Zwingt `T-028`.
