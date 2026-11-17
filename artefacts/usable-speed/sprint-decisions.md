# Decisions — sprint usable-speed

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0162 — The kernel build is measured on `proscript.prs`; `T-071` follows `T-049`

- **Ticket:** none, settled in the sprint planning; amends 0160

`T-071` writes ProScript a second time, directly on core ops. Written before `T-049` completes
the surface (flexible `for`, `switch`), it would have to be written again for what `T-049` adds.
So it moves behind `T-049`. That pulled the ground from under ADR 0160, which held the kernel
build (`T-038`) to the August figure measured on the `T-071` load, and from under `T-038`'s
dependency on `T-071`.

Decided: the kernel build is measured on the `proscript.prs` current at that time, same program
(bubblesort n=200, August shape), same figure (≈0.47 s), both builds re-measured in one session.
`T-038` and `T-077` no longer depend on `T-071`; a miss still schedules `T-077`. Rejected:
suspending the figure until `T-071` exists (the kernel build would ship unmeasured), and keeping
`T-071` before the kernel (double work).

The figure is now harder to reach: the self-growing `proscript.prs` pays its layers on every
op, and the kernel build has to win that back on its own.

## 0163 — An activation lives as long as the innermost scope it is made in

- **Ticket:** `T-070`; supersedes 0109

`_activate` was global and permanent (0109), so a `define` in a function body installed a new
rule of the same shape on every call and nothing withdrew it: the helper leaked to top level, the
head `run` gathered a history of 2,014 rules in the benchmark's quicksort at n=1000, and every
install re-walked that history once per frame on the stack (15.6x against the hoisted form).

Decided: **an activation lives as long as the innermost scope open when it is made**, the scope
`_local` would declare in — `Act` namespaces are skipped, and with no scope open (frame 0, a
nested top level driven by `_exec` on text, so every `import`) it is global as before. When that
scope closes, normally or by an error unwinding through it, each of its rules still installed is
withdrawn like a `_deactivate`, and an older rule it shadowed is in force again. `_deactivate`
before the close is legal; the close then skips that rule. A rule value escaping the scope stays
a value and can be activated again. Definers that are meant to install for their caller run in a
raw macro body, as `local` already does; ProScript's `{ }`-bodied definers (`tokengroup` and its
siblings, `define`) move to that shape.

Independently of the lifetime, an install no longer re-walks a head's history: the active group
is updated from the previous one when the new rule shadows nothing or only rules of its own shape
(exactly the full walk's result there), and falls back to the full walk otherwise. A removal of an
inactive rule leaves the group as it is.

Rejected: **explicit** — the kernel stays global and `define` becomes ProScript policy; `define`
cannot see where the enclosing function ends, so it reduces to "define once and reuse", which a
program can already do. **Unchanged plus pruning** — a rule of the same shape evicts the older one
from the history; it fixes the cost but keeps the leak, and loses the revival on `_deactivate`
that a DSL taking over a head relies on.

Consequences: a `define` inside any block — also `if … then { … }` at top level — is local to that
block. A history is bounded by the rules installed at top level plus those of the scopes open on
the stack; a re-run `define` in a body adds one rule per open activation and withdraws it on exit.
