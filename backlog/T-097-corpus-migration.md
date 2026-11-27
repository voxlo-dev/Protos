# T-097 — Migrate the corpus into the Protos test framework, retire the old runner

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Once `T-094`'s framework stands, rewrite every remaining corpus case as tests in it, grow `examples/` with the corpus programs worth showing, and remove `corpus/`, `--bless` and the OCaml corpus runner
- **Category:** refactor
- **Importance:** medium
- **Effort:** L
- **Depends on:** `T-094`

## Why

Two acceptance suites side by side keep both costs: the old corpus still floods diffs and needs
blessing until it is gone. The cases are not worth moving one to one — most pin a dictionary dump
whose point is a single value or line, and several overlap.

## What

- Every corpus case still worth keeping is rewritten as tests in the layer files `T-094` set up, from
  what its `notes` say it checks — not from its `out.*` files; overlapping cases merge, obsolete ones go
  (named in the run's report).
- Cases that load an example test that example; corpus programs that read as a demonstration
  (with their `notes` as the comment) move into `examples/` and get tested there.
- `corpus/`, `--bless`, the corpus mode of `bin/main.ml` and whatever of `lib/oracle.ml` only the
  corpus used are removed; `docs/dev.md`, `docs/architecture.md`, `AGENTS.md` describe the new suite.
- `dune test` stays the one gate: unit tests plus the Protos tests.

## Links

`T-094`, `corpus/`, `bin/main.ml`, `lib/oracle.ml`.
