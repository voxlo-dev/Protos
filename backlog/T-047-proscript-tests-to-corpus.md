# T-047 — ProScript unit tests move to the corpus

Template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

- **Summary:** The unit suite `proscript` runs programs against `examples/proscript.prs` and `brainfck.prs` — move those tests into the corpus so the unit tests reference no ProScript at all
- **Category:** refactor
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-013` (the new cases load ProScript the way `T-013` settles)

## Why

ProScript is a program written in Protos, not part of the interpreter (ADR 0058). The long-term
goal is that Protos builds and is tested **without any reference to ProScript**. ProScript is just
one program a user may load. Today the unit tests read `../examples/proscript.prs` and
`../examples/brainfck.prs` directly (`real_proscript`, `run_proscript`, `brainfck_body`), and
`test/dune` declares those files as deps. A test of "does ProScript's `for` rule work" is an
acceptance test of a program, and that is what the corpus is for.

## What

- Every test in the `proscript` suite that checks program behaviour becomes a corpus case
  (`in.src` + hand-checked `out.*`, an error case through `out.error`). The cases load ProScript
  through `T-013`'s mechanism, not the `+proscript` marker.
- A test that cannot be expressed as a corpus case (e.g. it asserts more than the error class)
  is rewritten against a mini prelude, or else named in the spec with the reason it stays.
- Afterwards nothing under `test/` names `examples/`: `real_proscript`/`run_proscript`/
  `brainfck_body` and the `deps` in `test/dune` are gone. The `proscript` suite either disappears
  or keeps only the named exceptions.
- No coverage is lost: each removed unit test maps to a case, and the spec lists the mapping.

## Links

Sprint `ebnf-patterns`. `T-013`, `T-046`. ADR 0058, ADR 0008. `corpus/word-selfload`.
