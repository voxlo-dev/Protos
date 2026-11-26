# T-093 — Notation modules on coreutils conventions

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `ebnf.prs`, `regex.prs` and `numbers.prs` became coreutils modules in `T-053` but kept their own shape; bring them to the coreutils conventions, loosen what ties their load order to the importing language, and make coreutils load once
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
- **coreutils loads once.** A language that `_eval`s coreutils while it is already loaded resets
  its state (`_CU_STACK`, `_CU_CUR`, the ruleset `coreutils.prs`) and installs every rule twice:
  `_import _word proscript.prs` fails in `_CU_LEAVE_M` on the emptied stack, and the REPL cannot
  shadow `_print` (it reads `_CU_LAST` instead). Either the loading line probes first or coreutils
  builds itself idempotently; the T-092 utilities (`_list`, `_each`, `_eq`, ...) are there to write the
  notations on.
- Scope beyond that is for the user to sharpen before the run.

## Links

ADR 0140, 0180. `kernel/ebnf.prs`, `kernel/regex.prs`, `kernel/numbers.prs`, `examples/proscript.prs`.
