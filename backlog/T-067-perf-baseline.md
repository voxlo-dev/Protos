# T-067 — A reproducible performance baseline

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A committed, one-command benchmark (bubblesort plus load time and a parse-heavy case) with its run-to-run band, measured on `main` before the kernel moves
- **Category:** chore
- **Importance:** medium
- **Effort:** S
- **Depends on:** none

## Why

`T-036` makes "performance measured before and after with a reproducible script" a constraint
on either kernel model — moving primitives into the dict and literal forms behind a quote puts a
lookup or a builder where a direct match was. The only record, `artefacts/perf-bubblesort.md`,
is not reproducible: the committed `scripts_perf.sh` was broken when its first numbers were
taken, and only bubblesort was ever measured. A baseline taken after the kernel moved cannot
be one.

## What

- One command that builds and runs a fixed set of programs with fixed seeds and prints a table:
  bubblesort at a few sizes, the ProScript load alone, and one case dominated by parsing and
  rule matching rather than arithmetic.
- The run-to-run band stated (repeated runs), so a later comparison knows what is noise.
- The baseline recorded for `main` at the start of this sprint, with the commit hash.
- How to run it, in `docs/dev.md`.

## Links

`T-036` (constraints), `artefacts/perf-bubblesort.md`, `scripts_perf.sh`.
