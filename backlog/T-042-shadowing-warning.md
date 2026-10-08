# T-042 — Should shadowing a rule warn?

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A younger rule silently shadows every older rule of its shape or that it conflicts with (ADR 0093) — a warning would catch accidental redefinitions, but the interpreter has no diagnostic channel at all; adding one is a new principle
- **Category:** decision
- **Importance:** low
- **Effort:** S
- **Depends on:** none

## Why

ADR 0093 keeps redefinition silent: strict rejection breaks re-running a definition (`import` twice,
a macro that runs twice), and ProScript's `PLUS_M` shadows `+` deliberately. A silent shadow can
still be a mistake — a DSL that reuses a head without meaning to.

## What

Decide whether the interpreter gets a warning channel (stderr, never mixed into `_print` output or
the corpus `out.*` files), and if so whether shadowing is its first user. Weigh: how a program
silences an intended redefinition (`_unrule` first, or a marker), and whether the corpus pins
warnings.

## Links

ADR 0093 · `lib/build.ml` (`install_rule`) · `T-040`.
