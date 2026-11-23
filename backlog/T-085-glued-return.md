# T-085 — Does `_glued` come back?

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `_glued` left the kernel for the build in one revertible commit (ADR 0165); once the kernel stands, decide whether a surface need (`a[i]` against `f [list]`) brings it back, as a kernel word or through the lexical layer
- **Category:** decision
- **Importance:** low
- **Effort:** S
- **Depends on:** `T-038`

## Why

Spacing-sensitive surface syntax is a real need of many languages, and `_glued` was the only way
to express it. It was removed without a verdict on that need, only to keep it out of the build.

## What

Decide: revert the removal commit (named in ADR 0165) onto the new kernel, express adjacency
another way (a lexical rule, the token's `sep` as data), or drop it for good.

## Links

ADR 0131, 0145, 0165. `corpus/glued-adjacency` as of the removal commit's parent.
