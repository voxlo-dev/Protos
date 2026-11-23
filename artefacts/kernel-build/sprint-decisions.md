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

## 0166 — The details of the throw channel

- **Ticket:** `T-082`, settled in its spec (`spec_catch-throw.md`); refines 0154, supersedes 0032

ADR 0154 fixed the mechanism and left the details open. Four of them are settled here.

- **Tag equality is structural, with identity for code.** The kernel has no equality op of its
  own, so `_catch` defines one. Numbers, chars, strings, lists, `NIL` and keys compare by value; a
  macro by its body id; a rule, a pattern and an NT by identity. Comparing by value lets ProScript
  draw fresh tags from a plain counter. Comparing code by identity means two equal-looking blocks
  are never the same target.
- **`ERROR` is the string `"ERROR"`.** It is a dict default and overridable like `NIL`. It stays
  readable in a dump, and a user may throw to it by name.
- **A kernel error is converted once, in the innermost running frame.** The ~130 raise sites keep
  raising the four OCaml exceptions. The innermost frame's handler turns them into a throw while
  the stack is intact, so WHERE is formatted at the throw (0154), and `Located` / `has_line` (kernel
  review R7) go. Frames pop on unwind; 0032's "no pop on the error path" is superseded.
- **The fallback printer sits in `drive_frame0`.** An uncaught `[K, M, W]` leaves as the OCaml
  exception of K, so the CLI, the REPL, the tests and the corpus classes see what they saw before.
  Any other uncaught value is a RunError naming the value.
