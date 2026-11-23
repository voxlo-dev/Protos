# T-087 — Writing one list element in core

Template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

- **Summary:** Core code cannot write one element of a list without a rule: `_nth` dereferences its operand, so `_store (_nth X I) V` fails; decide how a core-only `.prs` addresses an element as a place once `_nth` becomes a `core.prs` rule
- **Category:** decision
- **Importance:** medium
- **Effort:** S
- **Depends on:** `T-038`

## Why

ADR 0158 dropped `_setnth` on the premise that `_store (_nth X I) V` covers it (ADR 0128). It does
not in core. `_nth L 1` and `_nth _get _word L 1` both dereference `L` before `_nth` sees a place,
so `_store` raises `expected a place, got a int`. Only a `_bindplace`/`_bindraw` slot hands `_nth`
a place, which means a rule. ProScript's `arr[i] = v` works for that reason. `T-083` worked around
it: `regex.prs` builds its `RX_ON` table in append order, and seven corpus cases define a local
`put` rule (ADR 0168).

## What

- The question: how does a core-only `.prs` name element I of key X as a place?
- Known options: `_nth` keeps a place when its operand evaluates to one (a `_get`, or a key in
  target position). An explicit place constructor. Or accept that element writes need a rule.
- Settle it with `T-038`, where `_nth` becomes a frameless `core.prs` rule and slot sorts decide
  what an operand is.

## Links

ADR 0128, 0158, 0168. `artefacts/kernel-build/spec_purpose-splits.md` (package 3).
