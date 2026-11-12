# T-077 — Compiled bodies: inline trivial rule bodies, resolve slots ahead of time

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** If the interpreter is still too slow after `T-069`, `T-071` and the kernel build, stop paying one activation per rule reduction: inline bodies that are a single op over their slots, and compile cached units to closures with slots resolved by index
- **Category:** feature
- **Importance:** low
- **Effort:** XL
- **Depends on:** the kernel build (`T-037` or `T-038`), `T-071`

## Why

After the planned work the floor is one activation per rule reduction, about 0.5 µs, which leaves
a hand-optimised ProScript roughly 30x behind CPython. Going below needs the tree walk itself to
change. A machine-code JIT is out of proportion for this project. Two steps short of it are not:
inlining a body that is one op over its slots (the automatic form of a native body behind a rule),
and compiling a cached unit to closures (commonly 2–5x over walking a tree).

The language resists both in one place: keys resolve by name at run time (`_get` on a string, a
body seeing its caller's namespaces), so every static resolution needs a fallback, and a grammar
change must invalidate what was compiled.

## What

Draft. To be shaped only if the performance budget `T-036` sets is missed after the kernel build:
which of the two steps, what invalidates compiled code, and what the fallback costs.

## Links

`artefacts/minimal-kernel/perf-diagnosis.md`, `T-036`.
