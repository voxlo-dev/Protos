# T-001 — Runtime block delimiters (`_delim { }`), multi-line `{ … }`

- **Summary:** Block delimiters become a runtime table instead of hardcoded lists in `lib/lex.ml`, so `{ … }` may span lines
- **Category:** decision
- **Importance:** high
- **Effort:** M
- **Depends on:** none — but see *Why*; this is the entry point of the T-001/T-002/T-003/T-008 knot

## Why

The mechanism is ready. `Lex.cursor`/`next_unit` (ADR 0033) pull one unit at a time, so a
delimiter registered by ProScript now arrives *before* later units are segmented — the exact
circularity ADR 0020 named as its limit (iii). What is missing is only the table itself:
`is_block_opener`/`is_end_opener`/`core_arity` are still hardcoded lists in `lib/lex.ml`.

It is deferred because three viable mechanisms exist, none obviously right, and the choice
writes new *language surface* into a core whose whole thesis is minimality (ADR 0026):

- `_delim OPEN CLOSE` as a meta head — explicit, but grows the core and adds a third piece of
  global runtime state next to the dict and the grammar.
- derive it from the grammar (any `_word { … _word }` rule is a block) — no new syntax, but
  ADR 0020 already called this "too magic", and rules with an accidentally matching shape
  become blocks.
- parser-driven continuation (pull the next line when a parse ends incomplete) — no new syntax
  at all, but segmentation becomes deeply grammar-dependent and every real syntax error
  swallows the rest of the file before it is reported.

**This ticket is one knot with T-002, T-003 and T-008, not four independent items.** ADR 0028
and 0023 both say so explicitly ("should be decided together, not piecemeal"). Deciding this
one alone and building it would prejudge T-002 and T-003; T-008 is the last step of the same
programme (dissolve every pre-assigned character down to whitespace, AD-8) and is only safe
once this and T-002 have landed.

## What

Settle which of the three mechanisms Protos takes, then move the delimiter table out of
`lib/lex.ml` into it. Multi-line `{ … }` is the acceptance case.

The decision is entangled with the **future function syntax**: whatever shape a function body
takes will lean on block delimiters, so committing to a delimiter mechanism now would silently
commit to a function shape later. Decide the two together.

## Links

Carried over from the old `docs/backlog.md` item 1 ("BACKLOG 1" in the ADRs and in
`artefacts/`). ADR 0020 (limit iii), ADR 0028 (`proposed`), ADR 0026.

## Update — 2026-08-21: ein Drittel ist abgetragen

`T-003` lief in `core-expressions` und wurde als ADR 0071 entschieden: die Kategorie-Trennung
fällt, Kern-Ops sind Nuds. Damit sind `core_arity` und `is_operand_kw` aus `lib/lex.ml`
verschwunden — der *Why*-Absatz oben nennt `core_arity` noch als eine der hartcodierten Listen,
und das stimmt nicht mehr. `Lex.next_unit` sagt es selbst: „No arity knowledge left here
(ADR 0071)".

Übrig sind genau drei Dinge: `is_block_opener`, `is_end_opener` und `consume_to_eol`. Die
Mechanismus-Frage ist unverändert offen (alle drei Optionen stehen), und multi-line `{ … }`
existiert weiter nicht — 0071 hat die Unit-Grenze nicht angefasst, nur die Arität aus ihr
entfernt. Der Knoten ist seither `T-001` · `T-002`, mit `T-008` als letztem Schritt.
