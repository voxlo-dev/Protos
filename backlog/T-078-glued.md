# T-078 — Does `_glued` stay?

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `_glued` has no user in the bootstrap sources, only six corpus uses, and threads through ~95 lines of `parse.ml`, `grammar.ml` and `build.ml`; decide whether ProScript should use it (`a[i]` against `[list]`) or it leaves the kernel
- **Category:** decision
- **Importance:** low
- **Effort:** S
- **Depends on:** —

## Why

The kernel review (finding F11) and ADR 0158 left it open. A word with no consumer costs parser
complexity; a surface that tells indexing from a list literal by whitespace is a real need of
many languages, and `_glued` is the only way to express it.

## What

Decide before the kernel build (`T-038`): either ProScript adopts `_glued` where the surface
needs it, or `_glued` and its rule-group handling (ADR 0131, 0145) go.

## Links

`artefacts/minimal-kernel/kernel-review.md` §3 F11. ADR 0131, 0145, 0158.
