# T-026 — Die Meta-Ebene wird Expression-Ebene

- **Summary:** `_macro`/`_pattern`/`_rule`/`_bind*` werden Nuds im Pratt-Parser, wodurch `Build`s eigener grammatikblinder Cursor und mit ihm `UMeta`, `has_meta_block` und `is_assign_bootstrap` verschwinden
- **Category:** feature
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-025`, `T-003`

## Why

Der Interpreter hat heute **zwei Leser für denselben Tokenstrom**. Der Pratt-Parser in
[parse.ml](../lib/parse.ml) liest Ausdrücke; [build.ml](../lib/build.ml) hält daneben einen
eigenen Cursor (`bpeek`/`badv`/`read_name`/`expect`), der Meta-Units liest und dabei die Grammatik
nicht kennt. Die Doppelung ist nicht kosmetisch, sie kostet Sprachsubstanz:

- Ein `_pattern`-Body kann kein `" foo "` enthalten, weil das String-Literal eine *Grammatik-Regel*
  ist (ADR 0041) und der Meta-Cursor keine Regeln ausführt. Deshalb existiert `PTerm` überhaupt
  noch — ADR 0056 sagt das ausdrücklich, und `T-007` ist die offene Hälfte davon.
- Ein `_rule` kann seinen Makro-Operanden nicht als `{ … }` schreiben, weil `{ }` ebenfalls eine
  Regel ist. Deshalb steht in [brainfck.prs:16](../examples/brainfck.prs#L16) `PLUS = { … }` als
  benannte Zwischenstufe vor jedem einzelnen `_rule` — vier Zeilen Zeremonie für null Bedeutung.
- Der Dispatch in [parse.ml:466](../lib/parse.ml#L466) muss vor dem Parsen raten, ob eine Unit
  Meta ist: `has_meta_block` scannt die Unit nach `_macro`/`_pattern`, und `is_assign_bootstrap`
  fragt die Grammatik, ob `=` schon installiert ist. Beides sind Warzen, die es nur gibt, weil
  zwei Leser sich einen Strom teilen.

Die Vereinheitlichung entfernt den zweiten Leser, statt ihn zu reparieren.

## What

`_macro`, `_pattern`, `_opt`, `_rep`, `_quote`, `_collect`, die `_bind*`-Familie, `_rule` und
`_ruleright` werden Nuds im Pratt-Parser und liefern Werte: Makro, Pattern, Binding, bzw. `nil`
mit Grammatik-Effekt. `Build.eval_build` und der Meta-Cursor entfallen, `UMeta` fällt aus
`unit_parse`, `has_meta_block` und `is_assign_bootstrap` werden gelöscht.

Unmissverständlich zu erhalten:

- **`_word` bleibt literal** (ADR 0056): ein Token, unverändert, ohne Deref. Es ist die einzige
  Art, ohne geladene Grammatik einen Pfad zu benennen, und `_read PRS _word examples/proscript.prs`
  ist die erste Zeile jedes Programms.
- **`_bind*` nimmt immer einen Key**; welche Sorte der Slot hat, sagt das Keyword (ADR 0065).
- **`_ruleright`** überlebt als eigene Form — Rechtsassoziativität ist keine Präzedenz.
- Die statischen Pattern-Prüfungen (`check_follow`, `check_dst_sorts`) bleiben und laufen bei der
  Auswertung von `_pattern`.
- Der Bootstrap muss weiter tragen: Zeile 1 von `proscript.prs` läuft mit leerer Grammatik.

`PTerm` wird zum String-Element — das ist `T-007`, und es fällt hier mit ab statt daneben.

## Links

Löst `T-007`. ADR 0056, 0059, 0060 (die `_t` → `_word`-Vereinigung), ADR 0041, ADR 0065.
Berührt ADR 0010/0031 (inline vs. benannt) und `T-004`. Baut auf `T-003` und `T-025`.
