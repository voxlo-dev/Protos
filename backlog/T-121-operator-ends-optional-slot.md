# T-121 — An operator word ends an optional trailing slot

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A slot-led `_opt` gates negatively, so at a pattern's end it is taken by any next token; an operator word with no nud rule is then read as a bare word, so `+++ * 10` under `examples/brainfck-mixed.prs` binds `*` as the chain's next command; decide whether a word that only leads led rules may start a slot
- **Category:** decision
- **Importance:** low
- **Effort:** M
- **Depends on:** none

## Why

`examples/brainfck-mixed.prs` chains Brainf*ck commands as `"+" [ defer NEXT ]`, each yielding the cell
under the head, so a run of commands is an expression: `2 * +++` works. As a left operand it does not:
in `+++ * 10` the last `+`'s optional slot is taken by `*` — a slot-led `_opt` is taken whenever a next
token exists outside the FOLLOW, and at the end of a top-level pattern the FOLLOW is empty — and `*`, having
no nud rule, parses as a bare word. `10` is then a trailing token. Brackets work around it:
`(+++) * 10`.

## What

- Decide: a token that heads led rules but no nud rule cannot start a slot (so it ends an optional
  trailing slot and folds as the led), or the FOLLOW of a pattern's end includes the leds that may follow,
  or the limit stays and is documented.
- If changed: `+++ * 10` folds as a product; the parsing tests and the example cover it.

## Links

Found while mixing ProScript and Brainf*ck (sprint `lambdas-types`).
