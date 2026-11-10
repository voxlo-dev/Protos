# Decisions — sprint minimal-kernel

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0153 — Kernel ops are judged by purpose, not only by count

- **Ticket:** none, settled in the sprint planning

The kernel line so far (ADR 0071, 0074, 0081, konzept §6.2's "no `_ifz`, because the surface can
build it") treated a smaller instruction set as better by default. `T-036` inherits that framing:
two instructions, a quote, everything else moved out. The last sprint already went the other way
once: splitting `_rule` from `_activate` (ADR 0152) added an op and made both readable, because
one op no longer built *and* installed.

Minimality stays a criterion, but it is weighed against usability and understandability. Every
kernel op has one unambiguous purpose, and an op that carries two meanings is a candidate for a
split even if that grows the kernel. A merge or move that removes an op is welcome when it
makes no remaining op harder to understand.

This sets the measure for `T-017` (whether the loop ops split into loop, branch and exit),
`T-066` (the review checks purpose and refactoring potential, not only what could move up) and
`T-036` (the layer model is chosen for clarity as well as size).
