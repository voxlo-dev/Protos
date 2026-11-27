# T-100 — A coreutils reload reads under the host's lexical rules

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `_coreutils` after `_unload` of coreutils evaluates `__COREUTILS__` under whatever lexical rules the host has active, so a host `;` comment eats coreutils' first line and the reload fails with a ParseError; `_import` reads a module in isolation (ADR 0182), the reload does not
- **Category:** bug
- **Importance:** low
- **Effort:** S
- **Depends on:** `T-093`

## Why

Observed in `test/protos/coreutils.prs`: with `_comment _word ; EOL` active, `_unload C1` then `_store C3 _coreutils`
gives `ParseError: _word: expected a token other than "\n" (line 1 in <…>)`. Expected: coreutils reloads as it
loads from the prelude, whatever the host defined. The test works around it by unloading its comment ruleset
first.

## What

A reload of coreutils sees the prelude alone, like a first load, and the workaround in
`test/protos/coreutils.prs` goes.

## Links

ADR 0182, `kernel/prelude.prs` (`_coreutils`), `test/protos/coreutils.prs`.
