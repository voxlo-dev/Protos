# T-034 — A rule's slot binding reads its own writes

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A bare identifier operand is dereferenced only when its slot is stored, after sibling slots are already written — so `B <+> A` into slots `A`/`B` yields `2 2` instead of `2 1`, and ProScript needs `TEMP` rescues to avoid it
- **Category:** bug
- **Importance:** medium
- **Effort:** S
- **Depends on:** none

## Why

The binding step promises the aliasing invariant: every slot's operand is evaluated before any
slot is written (konzept §4.2, the two-phase comment on `eval_node`'s `NRule` arm). It holds for
nested rule results, but not for a bare identifier: that evaluates to a `Key` and is dereferenced
by `coerce` in the *write* phase, interleaved with the sibling stores.

Observed, with `A = 1`, `B = 2` and a rule `_bind A <+> _bind B` that prints `A` then `B`:
`B <+> A` prints `2` `2`. Expected `2` `1`.

What this costs today:

- an authoring rule for every rule macro — a slot key must never appear as a bare operand of an
  expression that binds it (the ACC/OP rule);
- the `( TEMP = ACC )` rescues in ProScript's `<=` and `>` (`examples/proscript.prs`, the comment
  above them names exactly this aliasing);
- a caveat in konzept §4.2 that documents the gap instead of closing it.

This is **not** `T-030`. That ticket is about two *activations* sharing one set of keys; this one
is a single binding step reading values it has just overwritten itself.

## What

- A rule's binding step reads every operand value before it writes any slot, bare identifiers
  included: `B <+> A` prints `2` `1`.
- The `TEMP` rescues in `<=`/`>` are gone, and `corpus/compare-matrix` stays green.
- The konzept §4.2 caveat is replaced by the invariant itself; the change is recorded as an ADR,
  since it changes stated semantics.
- Any corpus expectation that shifts is checked by hand, not re-blessed blindly.

**Not in scope:** activation namespaces (`T-030`).

## Links

Found in the 2026-10-06 whole-project review. konzept §4.2/§6.3, `corpus/compare-matrix`.
Related: `T-030`.
