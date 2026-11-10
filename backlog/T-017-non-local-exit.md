# T-017 — Non-local exit and catchable errors: one mechanism or three

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Decide the semantics of `return`, `break` and a catchable error across frame boundaries — whether they are one mechanism, what an error value carries, and how unwinding meets the frame stack; where the mechanism lives is `T-036`'s call
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

ADR 0027 dropped non-local exit without replacement, and konzept §6.3 makes a virtue of it: no
jumps means the unit sequence is never re-addressed. The one-shot-loop idiom covers the need, but
it is what makes `IF_ELSE_M` hard to read, and every control-flow rule written on top pays again.

Two things have moved since:

- **Functions exist.** `define` (ADR 0106) gives ProScript real functions, and an early `return`
  is the first thing a function body asks for; today it needs a flag and a nested `if`.
- **Errors are a non-local exit without a catch.** ProScript signals a misuse by `_exec`ing an
  undefined key (`until … step 0`, `toint` on a non-number, `define` without a terminal): the
  RunError unwinds every frame and ends the program, with a key name as the message. A program
  cannot recover from it, and the message is an accident of naming.

`T-036` lists `_fail`, `_try` and errors as values as needs of its error, REPL and corpus-runner
rows, so the kernel cut needs this answer first. An *unwinding* exit (escape to an enclosing
activation) is not a jump: it never re-enters a unit, so §6.3's argument does not obviously
forbid it — that is part of what to settle.

## What

Settle, at the level of semantics:

- Are `return`, `break` and a catchable error one mechanism (an escape to a marked activation,
  carrying a value) or separate ones — and if one, how do the three surface forms map onto it?
- What an error value carries: kind, message, source location, the frame chain (ADR 0032 —
  the chain must be copied before the stack unwinds), and whether the kernel's own errors
  (`RunError`, `ParseError`, …) become catchable values too.
- How unwinding meets activation scopes (ADR 0101), the depth limit, a `_exec`-driven string
  and a sub-grammar slot that is still parsing.
- Whether §6.3 is amended, and what it keeps.
- Whether `_whilenot0`/`_whileneg` split. Today one op is the loop, the conditional (the one-shot
  loop under `if`) and `break` (writing the key). Under ADR 0153 each op has one purpose, which
  argues for separate ops for looping, branching and exiting. That reopens §6.2's "no `_ifz`,
  the surface can build it". An exit mechanism changes what a loop op still has to carry.

Out of scope: whether this is a keyword, a dict primitive or a `core.prs` rule — `T-036`. A
throwaway spike to test the semantics against running code is allowed; nothing ships.

## Links

ADR 0026, ADR 0027, ADR 0032, ADR 0101, ADR 0106, konzept §6.2–6.3, `examples/proscript.prs`
(`IF_ELSE_M`, `UNTIL_STEP_M`, `CALL_PATTERN_M`), `examples/numbers.prs` (`toint`/`tofloat`).
Feeds `T-036`.
