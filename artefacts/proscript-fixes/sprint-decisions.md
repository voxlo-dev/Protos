# Decisions — sprint proscript-fixes

Maintenance on branch `proscript-fixes`, not a sprint: two bugs found at the REPL.
`perf-bubblesort.md` in the `artefacts/` root came out of the same session.

These sections predate the current ADR shape: each carries a `**Status:**` line — status,
date, sprint and any supersede relation — where a section written today would carry
`**Ticket:**`. Content is unchanged from `docs/decisions.md`; only the order was flipped to
ascending so new sections append at the bottom. The one-line index over all decisions is
[`docs/decisions.md`](../../docs/decisions.md).

## 0064 — A rule expression is statically untyped; the guard stops judging it

- **Status:** accepted · 2026-08-17 · maintenance, no sprint · hotfix for BACKLOG 9, which stays open
- **Context:** `Parse.guard` (§4.2) treated `NLit` and `NRule` as one category, "a value
  expression", and let it bind only to a `value`/`nil`/`char` slot. That was exact while every
  expression result was a number. It stopped being exact at ADR 0036 (a rule may produce a
  **sequence**) and became actively wrong at the block literal: `BLOCKLIT_M` reduces to its
  `macro`-typed `BLOCK_M` slot, so `{ … }` *is* a rule expression that yields a meta value.
  Consequence, reported from the REPL: `if 1 < 2 then { … } else { … }` was a ParseError in
  **both** branches — ProScript's own block literal was unusable at the site it was built for,
  and every conditional had to be written `_macro … _end`.
- **Decision:** `NRule` joins `NKey` as statically unknown. The guard keeps judging what it can
  actually see — literals (`NLit`) and inline builds (`NBuild`, whose type the leading token
  fixes) — and defers a rule's result to the runtime `coerce`, which tag-checks it anyway (§6.2).
  One case split in [parse.ml:231](../../lib/parse.ml#L231).
- **Consequences:** `{ … }` binds directly in `if`/`while`/`for`, and a rule expression reaches a
  `listof value` slot (verified: a list literal now binds to one). The cost is **diagnosis, not
  safety**: `1 + 1 = 5` was a ParseError and is now `RunError: expected a key (lvalue slot)`.
  Nothing becomes unchecked — the runtime check was always there; it just reports later and
  without a parse position.
- **Why this is a hotfix and not the answer:** it does **not** fix BACKLOG 9's own motivating
  case. A sequence literal nested in another still fails, now at the element slot rather than at
  the guard, because that slot is `value`-typed and the coercion rejects a sequence. The real
  question — where a slot's sort comes from at all — is BACKLOG 11, and the guard's remaining job
  shrinks or changes shape depending on how 11 is answered. So 9 stays open, with its scope
  reduced to what this did not solve.
