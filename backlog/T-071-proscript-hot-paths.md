# T-071 — ProScript's hot paths on `_if` and `_sign`

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A numeric `a + b` costs 88 macro activations, `a == b` 379, an `if` 19 and a range element ~200, because type dispatch and branching ride one-shot loops; rewrite those paths once the kernel has `_if` and `_sign`
- **Category:** refactor
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-037` or `T-038` (the build that ships ADR 0155)

## Why

The same bubblesort needs 3.6x the activations it needed in August (231 per inner iteration
against 64). The cost is in `proscript.prs`:

- `+` joins sequences too, so `PLUS_M` tests `typeof A >= T_SEQ` and branches. `>=` is
  `not _isneg`, `not` is an `if … else`, an `if` is a one-shot `while`, and `while` is `WHILE_M`
  over `_whilenot0`. `EQUAL_M` pays the same several times.
- `if` goes through the `while` *rule* with a deferred condition, two `local`s and two block
  literals.
- `START until LIMIT` builds its list with `RANGE += START++`, one `PLUS_M` per element.
- `define` splits its pattern text character by character in ProScript: 7,543 activations for a
  three-word pattern.

ADR 0155 gives the kernel a conditional and a sign test, which removes the reason for the
one-shot idiom. The ADR already says `ISNEG_M` and that idiom disappear from ProScript.

## What

- `if`, `not`, the comparisons, `and`/`or`, `PLUS_M`, `EQUAL_M`, `until` and `define` rewritten on
  `_if`/`_sign`, with the type switch of `+` and `==` costing a few activations, not dozens.
- The price list of `perf-diagnosis.md` re-measured, and bubblesort's activations per inner
  iteration at or below the August figure of 64.
- Surface behaviour unchanged; the corpus stays green.

## Links

`artefacts/minimal-kernel/perf-diagnosis.md` (Factor 1), `T-068`, ADR 0155.
