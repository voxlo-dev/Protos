# Decisions — sprint kernel-build

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0165 — `_glued` leaves the kernel for the build

- **Ticket:** `T-078`, settled in the sprint planning; amends 0131, 0145, settles 0158's open point provisionally

`_glued` has no user in the bootstrap sources, six corpus uses, and ~95 lines in `parse.ml`,
`grammar.ml` and `build.ml` (kernel review F11). Against that stands a real surface need: telling
indexing `a[i]` from a list argument `f [list]` by spacing, which ProScript has both of (a led
rule on `[` and a list literal) and today resolves without it.

Decided: remove it for the kernel build, without a verdict on the need. The removal is one commit
with nothing else in it, so a `git revert` restores it onto whatever kernel stands then; a stash
was rejected as unversioned and easily lost. Whether it returns, as a kernel word or through the
lexical layer, is `T-085` after `T-038`.

Removal commit: `17219ec` (`refactor: remove _glued`).
