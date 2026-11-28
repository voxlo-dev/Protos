# T-103 — A final review of the minimal kernel: what can shrink, what can be faster

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Once coreutils, the Protos tests and the efficient ProScript stand, review the OCaml kernel and the prelude as a whole for what is no longer needed, what a layer above now does, and where it pays to optimise — and cut the findings into tickets
- **Category:** refactor
- **Importance:** medium
- **Effort:** L
- **Depends on:** `T-097`, `T-071`

## Why

The kernel grew through many sprints, each moving policy out of OCaml (ADR 0156, 0161, 0181, 0183).
What stayed behind was never looked at in one pass: modules and flags that only tests or debugging
still use, natives a coreutils rule could replace or that one family native could merge, aliases
kept for a transition. A small kernel is the project's point; the review comes after the first release (ADR 0192).

## What

- An inventory of `lib/`, `bin/` and `kernel/prelude.prs`: per module, flag, native and prelude
  binding, who uses it today (kernel, coreutils, ProScript, tests only, nobody).
- Known candidates: `lib/oracle.ml`, now mostly forwarding to `eval.ml` and used by the unit tests
  plus the CLI's `--trace` (redundant beside coreutils' `_dump`) and `--parse-dump`; the output
  family (`T-099`); natives a layer could express (`T-095`, `T-096`).
- Hot paths worth optimising, measured rather than guessed (`T-098`'s benchmark, `T-077`).
- Every finding becomes a ticket or a decision; moving a module boundary is an ADR (AGENTS.md).

## Links

ADR 0156, 0161, 0181, 0183. `T-077`, `T-095`, `T-096`, `T-098`, `T-099`.
