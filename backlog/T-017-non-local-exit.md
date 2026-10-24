# T-017 — Non-local exit has no replacement

- **Summary:** `return`/`break` across frame boundaries went away with the labels; the one-shot-loop idiom covers it at the cost of readability, and errors are raised by `_exec`ing an undefined key
- **Category:** decision
- **Importance:** low
- **Effort:** unknown — the question is whether to reopen at all
- **Depends on:** none

## Why

ADR 0027 dropped non-local exit without replacement, and ADR 0026 kept `if` derivable. The
one-shot-loop idiom covers the need, but it is what makes `IF_ELSE_M` hard to read, and the same
cost is paid again by every control-flow rule written on top of it.

Two things have moved since:

- **Functions exist.** `define` (ADR 0106) gives ProScript real functions, and an early `return`
  is the first thing a function body asks for; today it needs a flag and a nested `if`.
- **Errors are a non-local exit without a catch.** ProScript signals a misuse by `_exec`ing an
  undefined key (`until … step 0`, `toint` on a non-number, `define` without a terminal): the
  RunError unwinds every frame and ends the program, with a key name as the message. A program
  cannot recover from it, and the message is an accident of naming.

This is a *revisit-if* ticket, not planned work: revisit if ProScript's control-flow section
becomes unmaintainable, or once a program needs to recover from an error.

## What

Decide whether Protos wants a non-local exit mechanism at all, and if so what it costs the core —
and whether `return`, `break` and a catchable error are one mechanism or three.

## Links

ADR 0026, ADR 0027, ADR 0106, `examples/proscript.prs` (`IF_ELSE_M`, `UNTIL_STEP_M`, `CALL_PATTERN_M`),
`examples/numbers.prs` (`toint`/`tofloat`).
