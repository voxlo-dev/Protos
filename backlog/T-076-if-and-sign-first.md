# T-076 — `_if` and `_sign` ahead of the kernel build

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Ship the two ops ADR 0155 decided, `_if V T E` and `_sign X`, as ordinary core ops now, and stand ProScript's `if` on `_if` instead of a one-shot loop
- **Category:** feature
- **Importance:** high
- **Effort:** S
- **Depends on:** `T-036` (says where the ops live in the end)

## Why

ADR 0155 split the loop ops by purpose, and its build was filed under the kernel sprint. The two
new ops are small and independent of the layer model, and they are what removes the one-shot-loop
idiom that makes an `if` cost 19 activations and a numeric `+` 88. Waiting for the kernel build
keeps the interpreter unusable for several sprints.

## What

- `_if V T E` and `_sign X` with the semantics of ADR 0155, as entries of the present op table.
- `_whilenot0` renamed `_while`; `_whileneg` removed once nothing uses it.
- `proscript.prs` builds `if` on `_if` and its sign tests on `_sign`; the one-shot loop goes.
- Konzept §1.4, §6.1 and §6.2 describe the three ops.
- They become δ-rules with every other op in the kernel build (`T-038`, ADR 0156).

## Links

ADR 0153, 0155. `artefacts/minimal-kernel/perf-diagnosis.md`.
