# T-070 — Does a rule activated inside a function end with it?

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `_activate` is global and permanent, so a `define` nested in a function leaks its rule and adds a shadowing copy on every call; decide whether an activation made inside a scope ends with it, and build it
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

A `define` in a function body runs on every call and activates a new rule each time. Nothing
withdraws it. Observed:

- After `run outer 4`, a function `inner` defined inside `outer` is callable from top level.
- Each further call adds a rule of the same shape on the head `run`, which every `define`d
  function shares. `Grammar.active` re-walks the head's whole history on each install and
  `Frame.propagate` repeats that for every macro frame on the stack. In the benchmark's quicksort
  the history reaches 2,014 rules at n=1000, and the same algorithm with its helpers hoisted to
  top level runs 15.6x faster (2.3 s against 36.6 s).

A global, permanent activation is what `import` needs: a file's rules must outlive the `_exec`
that ran it. A nested function wants the opposite. The kernel has no mechanism that ties a rule
to a scope; ADR 0112's frame delta only decides what a running body *sees*.

## What

Settle the lifetime of an activation. Options known so far:

- **Scoped:** an activation made while a `_scope` is open is withdrawn when that scope closes.
  `import` at top level is unaffected; an import inside a block would become local.
- **Explicit:** activations stay permanent in the kernel; `define` in a body becomes ProScript
  policy (deactivate on exit, or define once and reuse).
- **Unchanged:** nested `define` is documented as global, and only the cost is fixed.

Whichever is chosen, an install must no longer re-walk a head's whole history, and a re-run
`define` must not grow it without bound.

## Links

`artefacts/minimal-kernel/perf-diagnosis.md` (Quicksort), `T-068`, `T-036` (a scoped lifetime is a
kernel mechanism), `T-053` (named rulesets, modules), ADR 0106, 0112, 0152.
