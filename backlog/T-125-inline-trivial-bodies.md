# T-125 — Inline rule bodies that are a single op over their slots

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A rule whose body is one op over its slots (`{ _add A B }`) still pushes a frame per reduction, while a native body reduces without one; reduce such a body the way a native body is reduced, with no observable difference
- **Category:** feature
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-077`

## Why

Much of ProScript and coreutils is rules whose body only forwards its slots to one kernel op —
arithmetic, comparison, list access. Each reduction pays a frame, a slot namespace and a body
parse lookup for what a native body behind the same rule does without any of them
(`docs/behaviour/machine.md`, Activation). The program author should not have to know which
spelling is the fast one.

## What

- A rule body recognised as a single op over its slots reduces without an activation.
- Nothing observable changes: results, evaluation order, bind coercion, errors and their WHERE,
  the depth limit as far as `T-077` allows it to differ.
- The gain is measured with `bench/bench.py` in one session against the build before; no case
  gets slower.
- Dropped if `T-077` decides against this step.

## Links

`T-077`, `T-126`.
