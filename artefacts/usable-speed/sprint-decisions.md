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
