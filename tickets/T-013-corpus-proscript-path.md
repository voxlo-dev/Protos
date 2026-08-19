# T-013 — The corpus runner's wired ProScript path

- **Summary:** `bin/main.ml` holds `proscript_path = "examples/proscript.prs"` as a constant — the last place where one program is privileged
- **Category:** chore
- **Importance:** low
- **Effort:** S
- **Depends on:** the planned corpus rework, deliberately

## Why

ADR 0058 deleted `--prelude`, but the corpus runner still needs ProScript for its `+proscript`
cases — so `bin/main.ml` holds the path as a constant. That is **test infrastructure knowing
where a fixture lives**, which is ordinary; what is not ordinary is that it is the last place
where one program is privileged, and it was written as a stopgap, not as a design.

Deferred because the user has larger corpus changes planned and this rides along with them.
Deciding it separately would prejudge them for the sake of one string.

## What

Fold it into whatever the corpus rework decides — a per-case declaration, a runner config, or
cases that load ProScript themselves the way `corpus/word-selfload` already does. Any of the
three removes the constant; which one is a question for that rework, not for now.

## Links

Old `docs/backlog.md` item 13 ("BACKLOG 13"). ADR 0058, ADR 0008 (the `+proscript` marker),
`corpus/word-selfload` — the existence proof that a case *can* bootstrap itself.
