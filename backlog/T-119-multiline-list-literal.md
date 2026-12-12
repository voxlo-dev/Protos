# T-119 — A list literal may span lines

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `[` … `]` across lines is a ParseError (`expected terminal "]"`), so a long list such as a grammar of rule values cannot be written one element per line
- **Category:** ux
- **Importance:** low
- **Effort:** S
- **Depends on:** none

## Why

Writing a grammar as a list of rule values one per line —

```
BF_G = [
    _lexsplit regex (?<OP> [-+<>.,]) end { OP[0] },
    _lexsplit _chars "[]" NIL
]
```

— fails at the first line break. Calls `F(…)` and long lists of data hit the same wall.

## What

- Line breaks inside `[ … ]` (and `( … )` argument lists) are skipped, a trailing comma before the
  close allowed or not — decided in the ticket.
- Covered in `test/protos/proscript-expr.prs`.

## Links

Found while mixing ProScript and Brainf*ck (sprint `lambdas-types`).
