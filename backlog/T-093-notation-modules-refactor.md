# T-093 — Notation modules on coreutils conventions

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `ebnf.prs`, `regex.prs` and `numbers.prs` became coreutils modules in `T-053` but kept their own shape; bring them to the coreutils conventions and loosen what ties their load order to the importing language
- **Category:** refactor
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-053`

## Why

`T-053` moved the three notations to `kernel/` and filed their surface rules in a ruleset, but
only as far as that needed. Their internals still read like the pre-coreutils files: German
comments, plain-named internal keys (`EB_*`, `RX_*`, `cmt`) instead of kernel-layer `_name` keys,
and a `;` comment rule each that a host's own trivia can break. A module is read under the
importer's live grammar, so ProScript has to load them before its token groups and re-activate
the number rule after them to keep it younger.

## What

- Internals on coreutils conventions: kernel-layer key names, English comments, the `;` trivia
  rule set up the way coreutils sets its own.
- Their load order made as independent of the host's grammar as the kernel allows, or the
  remaining constraint written down; the number rule's re-activation in ProScript revisited.
- Scope beyond that is for the user to sharpen before the run.

## Links

ADR 0140, 0180. `kernel/ebnf.prs`, `kernel/regex.prs`, `kernel/numbers.prs`, `examples/proscript.prs`.
