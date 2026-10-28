# T-048 — A slot cannot end at a terminal that is also a led

- **Summary:** A slot followed by a pattern terminal parses at `loosest`, so when that terminal is also a led operator (`=`) the slot swallows it — `" local " key VAR " = " VAL` cannot be written, and `local x = v` declares before it evaluates
- **Category:** bug
- **Importance:** medium
- **Effort:** M
- **Depends on:** none
- **Direction:** settled by ADR 0126; the spec settles the details

## Why

ProScript's `local` was meant as one rule `" local " key VAR " = " VAL` (ADR 0102), with the core's
`_local` evaluating `v` before it declares (ADR 0101/0090). The parse fails with `expected
terminal "="`: the `key` slot reads `x = 2` as an assignment, because `=` is a led (prec 10) and
the slot is parsed at `loosest`. With `:=` the same pattern works. ProScript therefore ships
`local x` as a nud that declares `x` as `NIL`, and the ordinary `=` writes through into it. The
cost: `local X = X + 1` reads the new `NIL` `X` instead of the outer one.

## What

A slot followed by a pattern terminal ends at that terminal even when the terminal is also a
led, so `local x = v` can be one rule again and evaluates `v` before declaring. Or a decision on
why not, with the limit stated in `docs/proscript.md`.

## Links

ADR 0101, 0102 (accepted limit), `examples/proscript.prs` (`local` rule), `lib/parse.ml` (slot
precedence). Related: memory "slot_prec is the bug surface".
