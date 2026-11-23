# T-083 — Purpose splits: `_exec`, `_eval`, `_read`, `_parse`, `_setnth`, `_len`

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Land ADR 0158 on today's ops: `_exec M` only activates, `_eval TEXT NAME` drives text, `_read P` yields text and the `origin` table goes, `_parse` failure throws, `_setnth` and `NIL_KEY` go, `_len` of a non-sequence is a RunError
- **Category:** refactor
- **Importance:** high
- **Effort:** M
- **Depends on:** `T-082`

## Why

Several ops carry two purposes (kernel review F1–F4, F9, F10). `_exec` activates a macro and
drives a string as a nested top level; `_read K P` writes a key so `_exec K` can find the file
again through the `origin` side table; `_parse` reports failure by returning its input, so a
caller cannot tell "no match" from "matched its own text". Splitting them before the kernel
restructure keeps the restructure itself behaviour-neutral.

## What

- `_exec M` activates a macro (and ignores `Nil`), nothing else; `_eval TEXT NAME` drives TEXT
  as the stream NAME, so `import` is `_eval (_read P) P`.
- `_read P` yields the file's text; the `origin` table, `exec_named` and the node inspection in
  `exec` go.
- `_parse` failure throws (`T-082`); callers in the `.prs` files catch it.
  Since `T-082` a ParseError raised inside an activation during `_parse` (an action macro run by `Parse.parse_text`) already arrives as a `Thrown` to `ERROR` and bypasses `_parse`'s `exception ParseError _` decline; the spec settles both paths together.
- `_setnth` goes (`_store` on a `_nth` place covers it, ADR 0128); `NIL_KEY` goes.
- `_len` of anything but a scalar or a sequence is a RunError.
- Every `.prs` file and corpus case moves along; changed corpus cases are reviewed case by case.

## Links

ADR 0061, 0099, 0128, 0158. `artefacts/minimal-kernel/kernel-review.md` §3. Split from `T-038`.
