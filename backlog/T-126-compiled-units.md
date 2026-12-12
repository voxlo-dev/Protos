# T-126 — Compile cached units to closures with slots resolved by index

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A macro's units are parsed once and cached, yet every evaluation redoes the per-node work — slot shapes, operand sorts, allocations, name resolution; compile a cached unit to closures that decide these once, slots reached by index, falling back to name resolution where the language demands it
- **Category:** feature
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-125`

## Why

Parses are cached per macro value and position (`docs/behaviour/machine.md`, Macros), so the
parse cost is already paid once. The frame is cheap too (ADR 0206: ~0.04 µs). What a reduction
still pays is dynamic work per node on every evaluation: slot shapes and operand sorts decided
again, closures and lists allocated, a place record per key read, and name resolution walking the
environment cell by cell (bubblesort n=200: 1.1 M lookups, 3.5 M cells walked). Compiling a
cached unit makes those decisions once.

## What

- A cached unit runs as compiled closures: per-node decisions taken at compile time, the
  allocations of the tree walk removed where the value semantics allow.
- A slot of the running activation is reached by index while no namespace in front of the slot
  namespace holds the key; otherwise, and for `_get` on a string, a computed key, a stored helper
  in its caller's namespaces, by name (ADR 0206).
- Compiled code hangs off the parse cache: only units cached under the macro's capture with an
  empty delta compile; a unit parsed after a grammar change of its own activation stays
  uncompiled, as it stays uncached today.
- Starts with a spike measured against the build after `T-125`; dropped if it does not pay.
- The gain is measured with `bench/bench.py` in one session against the build before; no case
  gets slower.

## Links

`T-077`, `T-125`, `artefacts/minimal-kernel/perf-diagnosis.md`.
