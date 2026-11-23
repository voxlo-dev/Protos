# T-086 — ProScript `return` over a per-activation tag

Template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

- **Summary:** Give `define`d functions `return V` / bare `return` over a fresh `_catch` tag per activation (ADR 0154), once the kernel can run a rule body under a catch without losing the body's self-sight
- **Category:** feature
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-038`

## Why

`T-082` shipped `_catch`/`_throw`, `throw`, `try … catch` and `break`, but not `return`. A function
still leaves early only through a flag and a nested `if`. On today's ops `define` cannot wrap the
body in a `_catch`. A wrapper macro as the rule body breaks recursion: the user's body parses
under its own capture from the `define` line, where the rule does not exist yet (ADR 0113). Capturing
the body text to re-read it inside the wrapper is a BuildError (`_bindbody` may not sit inside a
`_cap`). ADR 0167 has the reasoning.

## What

- `return V` and bare `return` (yields `NIL`) leave the innermost `define`d function, and a
  recursive function works.
- A block passed to another function returns from its own function.
- A stored block that returns after its function has ended is a RunError (dead tag, ADR 0154).
- The kernel route is `T-038`'s to choose: a native macro that runs a rule body under a catch, or
  a body slot whose text can be captured.

## Links

ADR 0154, 0166, 0167. `artefacts/kernel-build/spec_catch-throw.md` (package 4 spike).
