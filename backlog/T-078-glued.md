# T-078 — `_glued` leaves the kernel for the build

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Remove `_glued` and its rule-group handling (ADR 0131, 0145) in one commit that a revert restores, so the kernel build does not carry ~95 lines of parser for a word with no bootstrap user; whether it returns is `T-085`
- **Category:** refactor
- **Importance:** medium
- **Effort:** S
- **Depends on:** none

## Why

The kernel review (finding F11) found no user of `_glued` in the bootstrap sources, six corpus
uses, and ~95 lines threaded through `parse.ml`, `grammar.ml` and `build.ml`. Carrying it through
the kernel restructure costs on every parser change; the surface need behind it (`a[i]` against
`f [list]`) is real but not settled. ADR 0165 removes it for the build and defers the verdict.

## What

- `_glued`, its parse and grammar handling and the glued/plain rule-group logic go, in **one**
  commit `refactor: remove _glued` with nothing else in it, so `git revert` restores it.
- The corpus cases using it (`glued-adjacency`, the `_glued` lines of `comment-lexical`) are
  removed or rewritten; unit tests likewise. konzept and `docs/proscript.md` lose their mentions.
- The commit hash goes into ADR 0165's sprint-decisions section, for `T-085`.

## Links

ADR 0131, 0145, 0158, 0165. `artefacts/minimal-kernel/kernel-review.md` §3 F11. `T-085`.
