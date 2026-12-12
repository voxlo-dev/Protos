# T-077 — Compiled bodies: which step, what invalidates, what the fallback costs

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Stop paying one activation per rule reduction — decide which of two steps short of a JIT to build (inline bodies that are a single op over their slots, `T-125`; compile cached units to closures with slots resolved by index, `T-126`), what invalidates compiled code on a grammar change, and what the dynamic-resolution fallback costs
- **Category:** decision
- **Importance:** high
- **Effort:** M
- **Depends on:** none

## Why

The floor of the tree walk is one activation per rule reduction, about 0.5 µs, which leaves a
hand-optimised ProScript roughly 30x behind CPython. The budget of ADR 0160 is met (bubblesort
n=200 ≈ 0.19 s against 0.47 s), so this is no rescue: it is the next step down in cost, taken
without a numeric target (ADR 0202). A machine-code JIT is out of proportion for this project. Two
steps short of it are not:

- **Inlining** a body that is one op over its slots — the automatic form of a native body behind
  a rule, which reduces without a frame.
- **Compiling** a cached unit to closures (commonly 2–5x over walking a tree), slots resolved by
  index instead of by name.

The language resists both in one place: keys resolve by name at run time (`_get` on a string, a
stored helper seeing its caller's namespaces, a computed key hitting a slot), so every static
resolution needs a fallback, and a grammar change must invalidate what was compiled
(`docs/behaviour/machine.md`, State, Macros).

## What

Settle, measured on `bench/bench.py` and a profile rather than guessed:

- Which of the two steps pays, in which order — both, one, or neither; the build tickets `T-125`
  and `T-126` are kept or dropped accordingly.
- What invalidates compiled code or an inlined body: grammar versions, a rule body's private
  capture, a unit parsed after a grammar change of its own activation.
- How dynamic resolution keeps working beside compiled slots, and what that fallback costs on the
  hot path.
- The observable rules that must not move (`docs/behaviour/machine.md`: evaluation order, bind
  coercion, the frame chain in errors, the depth limit).

## Links

`artefacts/minimal-kernel/perf-diagnosis.md`, `T-036`, `T-125`, `T-126`, `T-123` (where `define`
loses time may point to the same hot path).
