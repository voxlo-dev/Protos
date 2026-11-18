# Sprint — kernel-prep

Date: 2026-11-18 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**Clear the ground for the kernel build (`T-038`) with behaviour-neutral refactorings.** Three
shapes in today's code stand in the way of ADR 0157's calling convention and a smaller parser: an
effect op reads its target off the operand node instead of receiving an evaluated place (`T-072`),
a macro body is wrapped in synthetic `_macro … _end` tokens and stored as a list every activation
copies back into an array (`T-073`), and a slot value is built four ways (`T-074`), which is also
the occasion to review the `_bind*` family for one clear purpose per word.

**Acceptance signal:**
- `T-072`, `T-073`, `T-074` shipped; unit tests and corpus green after each, every corpus change
  reviewed case by case.
- The `_bind*` review's outcome is in `T-074`'s spec: each word's purpose stated, overlaps fixed or
  ticketed for the kernel build.
- `python bench/bench.py` re-run against the `usable-speed` close figures, both sides in one
  session, the figures recorded at close.

## Non-goals

- **`T-078` (`_glued`).** Decided later, before `T-038` builds; this sprint leaves `_glued` as it is.
- **The kernel build** (`T-038`), opcode classes (`T-075`), `__bootstrap__` (`T-079`), and the
  purpose splits of ADR 0158 — `_setnth` and `NIL_KEY` stay until the kernel build removes them,
  so `T-072` still covers `_setnth`.
- **The optimised ProScript** (`T-071`) and **compiled bodies** (`T-077`).

## Behaviour context

No `docs/behaviour.md`; `docs/konzept.md` holds the rules. The slice this sprint works in:

- **§1.4 Effect ops, §4.4 Bind coercion.** `_store` `_local` `_del` `_setnth` `_read` (and `_cap`)
  keep a named target, and the target must be a **place**; a bare identifier parses as a place,
  `_nth` on a place extends its path without reading (ADR 0128). Shall change (`T-072`, ADR 0157):
  the target is *evaluated* to a place instead of matched off the node; a non-place is a RunError
  naming what it got; the transparent-cast arm goes; value operand first, then target, as today.
- **§5.1 A macro is a token list plus a grammar capture.** An inline literal freezes the grammar it
  was parsed under, an executed definition the one live when it runs. Unchanged; `T-073` changes
  only the representation (a bare token array, no wrapper tokens), error lines still point into
  the source.
- **§3.3 The bind keyword carries the sort** (ADR 0065), **§3.4 `_collect`**, **§3.4b–e deferred,
  body and `_bindin` slots** (ADR 0141, 0150). `_collect` nests and composes with every bind word.
  Shall change (`T-074`): `_collect` becomes an op on a slot value, one path builds a slot; the
  build-time shape checks stay where they are. The `_bind*` table may tighten where the review
  finds overlap — any change to it is written back into §3.3 at close.

## Decisions

- 0164 — the `_bind*` review: raw is a sort, `_collect` an op, a macro's site follows its value (`T-074`)

## Pipeline

| # | Tickets | Workflow | Strategy | Mode | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | `T-072` | minimal-workflow | — | — | — |
| 2 | `T-073` | minimal-workflow | — | — | — |
| 3 | `T-074` | dynamic-workflow | — | — | — |

Row 1 needs a spec because some store targets become legal: the spec lists the corpus cases that
pin today's errors and decides each. Row 3's spec opens with the `_bind*` review.

---

## Board

### Tickets

- [`T-072`](../../backlog/T-072-targets-are-places.md) An effect op's target is whatever evaluates to a place — `_store`, `_del`, `_local`, `_read`, `_setnth` and `_cap` read their target off the shape of the operand node; make the target an evaluated place, so an op needs only values · to test
- [`T-073`](../../backlog/T-073-macro-body-slices.md) A macro body is a token array; `NBuild` holds the bare slice — A deferred or body slot wraps its slice in synthetic `_macro … _end` tokens that `make_macro` strips again, and a body is stored as a list every consumer converts to an array; hold the bare slice as an array throughout · to test
- [`T-074`](../../backlog/T-074-one-slot-builder.md) One path builds a slot — A slot value is built four ways (seven `_bind*` words, the `_collect` prefix, `_bindin`, the wordless `Mkslot`); make `_collect` an op on a slot value so the parser's lookahead cases go, and review the `_bind*` family for one clear purpose per word · [spec](spec_one-slot-builder.md) · to test
