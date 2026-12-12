# T-126 — Compile cached units to closures with slots resolved by index

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A macro's units are parsed once and cached, yet every activation walks the parse tree and resolves every key by name; compile a cached unit to closures with slots resolved by index, falling back to name resolution where the language demands it
- **Category:** feature
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-077`

## Why

Parses are cached per macro value and position (`docs/behaviour/machine.md`, Macros), so the
parse cost is already paid once. What remains per activation is the tree walk and name-based
resolution of every slot, innermost-out through the environment. Closure compilation is the
usual next step for a tree-walking interpreter and typically gains 2–5x on hot loops.

## What

- A cached unit runs as compiled closures; a slot of the running activation is reached by index.
- Dynamic resolution keeps its meaning: a stored helper sees its caller's namespaces, a computed
  key still hits a slot, `_get` on a string still works — through the fallback `T-077` decides.
- A grammar change invalidates exactly what `T-077` says; a unit parsed after a grammar change of
  its own activation stays uncompiled, as it stays uncached today.
- The gain is measured with `bench/bench.py` in one session against the build before; no case
  gets slower.
- Dropped if `T-077` decides against this step.

## Links

`T-077`, `T-125`, `artefacts/minimal-kernel/perf-diagnosis.md`.
