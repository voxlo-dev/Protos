# T-013 — The corpus runner's wired ProScript path

- **Summary:** `bin/main.ml` holds `proscript_path = "examples/proscript.prs"` as a constant — the last place where one program is privileged
- **Category:** chore
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

ADR 0058 deleted `--prelude`, but the corpus runner still needs ProScript for its `+proscript`
cases, so `bin/main.ml` holds the path as a constant. Test infrastructure knowing where a fixture
lives would be ordinary. The problem is that this is the last place where the interpreter
privileges one program, and it was written as a stopgap, not as a design. The long-term goal is
that Protos runs without any reference to ProScript (see `T-047`).

## What

- The 48 `+proscript` cases load ProScript themselves, the way `corpus/word-selfload` already does
  (`_read` + `_exec`; ADR 0099 resolves the relative path against the case file).
- The `+proscript` marker, `proscript_path`/`prelude_dir` and the `~proscript` plumbing in
  `bin/main.ml` are gone. `bin/` and `lib/` no longer name ProScript.
- The re-blessed `out.*` differ only where loading through `_exec` necessarily shows up (e.g.
  the `PRS` key in the dict, line numbers in traces). Every such diff is checked, not waved
  through. A shared load idiom, if the spec settles on one, is a decision.

## Links

Old `docs/backlog.md` item 13 ("BACKLOG 13"). ADR 0058, ADR 0008 (the `+proscript` marker),
ADR 0099. `corpus/word-selfload` shows that a case *can* bootstrap itself. Sprint `ebnf-patterns`, `T-047`.
