# T-106 — Product reference: natives, prelude, coreutils, modules, ProScript

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** End-user reference under `docs/product/reference/`, one page per layer — 0 kernel natives, 1 prelude, 2 coreutils, 3 notation modules (ebnf, regex, numbers), 4 ProScript — each word with its form, operands, result and a short example, dry and complete (ADR 0184)
- **Category:** feature
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-105`

## Why

A user who wants to write Protos has no place to look a word up: the natives live in
`native.ml`, the prelude and coreutils words in their `.prs` sources and in ADRs, ProScript in a
guided reading of its source. The rulebook (`T-105`) is written for agents and contributors; a
user needs a lookup.

## What

- `docs/product/index.md` (from the workspace template) as the entry page, and
  `docs/product/reference/` with `0-kernel-natives.md`, `1-prelude.md`, `2-coreutils.md`,
  `3-modules.md`, `4-proscript.md`, English.
- Per word: form (pattern), operands and their sorts, result, errors where they matter, one
  example that runs. Complete against the sources — a word missing from a page is a bug.
- Each page says which layer it is and what loading it takes (`--bare`, prelude, `_coreutils`,
  `_import`, ProScript).
- `README.md` points to `docs/product/`.

## Links

ADR 0184, `T-105`, `T-107`.
