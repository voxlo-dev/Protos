# T-015 — The sequence core is unusable by hand

- **Summary:** Destructive `_len`/`_nth`, no way to make a sequence in the core, and `_append` taking only an element — everything works as specified and the specification is hostile at the REPL
- **Category:** decision
- **Importance:** medium
- **Effort:** S per piece
- **Depends on:** none technically — it is a decision about how much the core owes a human writing it directly

## Why

Three separate things compound:

- **`_len` and `_nth` are destructive.** [eval.ml:131](../lib/eval.ml#L131) — all four sequence ops
  write their result into the first operand's target (the ACC/OP idiom, konzept §6.1). That is
  right for `_setnth`/`_append`, and for the two *readers* it means `_len s` replaces `s` with its
  length. The rest of a session then fails with `expected a sequence` and the cause is three lines
  back. ProScript never notices: `lengthof`/`[ ]` copy into a TEMP first, so the destruction is
  invisible from the surface and only a hand-written core program hits it.
- **There is no way to make a sequence in the core.** `_word` and `_quote` produce one, and both
  are literal forms — an *empty* or *computed* sequence has no core spelling at all. `_append`
  needs a sequence to start from, so a program cannot build one up.
- **`_append` takes an element, not a sequence.** Correct per ADR 0036/0038 (`coerce et`), but it
  means concatenation is a `_whilenot0` loop over `_nth`, and the two failures
  (`_append s <seq>` → `type mismatch on bind`, `_append <non-seq> x` → `expected a sequence`)
  read as if the same thing were wrong twice.

Deferred because each piece is small and each one is a *language* decision that leaks into
`T-011` (where a slot's sort comes from) or into §6.1 (what a core op does with its result).
Deciding them one at a time in a REPL session is how the core grows warts.

## What

The pieces, smallest first, none of them requiring the others:

- **a sequence initialiser** — `_append Nil x` starting a fresh sequence is the cheapest form (no
  new opcode, and the element decides the tag), but it collides with the empty case: `chars[ ]`
  exists precisely because an empty string must be distinguishable from an empty list, and
  `_append Nil` never sees an element. So the initialiser probably has to name the element sort,
  which is **`T-011`'s `_collect <sort>` question again**.
- **`_append <seq> <seq>` as concatenation** — an overload on the second operand's tag: element if
  it coerces, splice if it is a same-tagged sequence. Cheap, and it removes the loop. The cost is
  that `_append` stops having one meaning, and a sequence *of* sequences (rank ≥ 2, kept open by
  AD-5) could then never be built by appending.
- **`_char` as a cast** — next to `_int`/`_float` (ADR 0042), turning a 1-element string into its
  codepoint and back, so an exclamation mark can be appended by name rather than by codepoint.
  Purely ergonomic.
- **non-destructive readers** — the honest fix for `_len`/`_nth`, and the one that breaks the §6.1
  rule that every core op writes into its first operand. Doing it for two ops only makes the rule
  a special case; doing it for all four contradicts ADR 0037's value semantics being written back
  at all.

## Links

Old `docs/backlog.md` item 15 ("BACKLOG 15"). ADR 0036–0038, ADR 0042, konzept §6.1.
Related: `T-011`.

## Update — 2026-08-21: nur noch drei Teile, und einer hat eine neue Grenze

**Der vierte Teil ist erledigt.** „Non-destructive readers" lief in `core-expressions` als
`T-027` unter ADR 0072: kein Kern-Op schreibt mehr implizit zurück, `_len` und `_nth` liefern
nur noch ([eval.ml:255-263](../lib/eval.ml#L255-L263)). Der §6.1-Konflikt, den dieses Ticket als
Kosten nannte, wurde damit auf Sprachebene aufgelöst statt hier abgewogen. `_setnth` behält sein
Write-Back mit Absicht (ADR 0078).

**Der Initialisierer ist aufgeschlossen.** Er hing an „`T-011`s `_collect <sort>`-Frage"; ADR 0065
beantwortet sie — das Bind-Keyword *ist* die Sorte. Das fehlende Vokabular existiert.

**`_append <seq> <seq>` hat eine neue Grenze zu respektieren.** ADR 0078 unterscheidet
Oberflächen-Semantik: `_setnth` *mutiert* die genannte Liste, `_append` *konstruiert* eine neue.
Eine Splice-Überladung muss in diese Unterscheidung passen, nicht bloss in `coerce`. Dazu kommt,
dass rank ≥ 2 seit ADR 0065 real ist (ADR 0070, `corpus/sequence-nests-in-itself`) — der Einwand
„eine Sequenz von Sequenzen wäre nie durch Anhängen baubar" betrifft jetzt eine vorhandene
Fähigkeit, keine offene Option.

**`_char`** ist unverändert offen und hätte inzwischen einen Ort: der Kern kennt `Cast`, bislang
nur als `numcast` (`_int`/`_float`).

Beim nächsten Ziehen entsprechend auf diese drei Teile re-scopen.
