# T-084 — Native macros: a rule with a native body reduces without a frame

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Add the native macro as a value form (`__NAME__`, pre-filled in the dict, meaningful only as a rule body); a rule whose body is one reduces without an activation (ADR 0157); the δ-set and the dict defaults leave `eval.ml` and `build.ml` for modules of their own (ADR 0159)
- **Category:** feature
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-083`

## Why

Today every op is a parser word and an opcode in `eval.ml` (1058 lines: evaluator, driver,
every op, file I/O). ADR 0156/0157 make an op a rule with sorted slots and a native body. That
only holds the August budget (ADR 0160) if such a rule costs no activation (~0.5–0.7 µs and two
namespaces each). This ticket builds the mechanism; `T-038` then moves the op set onto it.

## What

- **Spike first:** does `_macro` as a rule keep a macro literal built once per site with its
  parse cache? The answer shapes `T-038`.
- A native macro value per δ-op: arithmetic, sequences, `__TYPEOF__`, casts, `__STORE__`,
  `__EXEC__`, `__EVAL__`, `__IF__`, `__WHILE__`, `__SIGN__`, `__CATCH__`, `__THROW__`, I/O,
  grammar mutation, pattern atoms, the lexical-rule constructors. `__KEYS__` and `__STR__` moved
  to `T-053` (ADR 0169).
- A rule whose body is a native macro reduces without a frame; slot sort checks stay native in
  the matcher.
- The module map gets the δ-set and the dict defaults as modules of their own; names fixed in
  the spec, recorded in `docs/architecture.md`.
- The spec decides whether the opcode type survives; `T-075` follows that.
- Room for dispatch by slot sort (`T-080`) is kept, not built.

## Links

ADR 0156, 0157, 0159, 0160, 0161. `artefacts/minimal-kernel/kernel-review.md` §5, §6 R8;
`perf-diagnosis.md`. Split from `T-038`.
