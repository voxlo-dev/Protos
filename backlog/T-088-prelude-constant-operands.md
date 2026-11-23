# T-088 — Prelude rules over natives with constant operands

Template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

- **Summary:** Let a prelude rule bind a native with some operands fixed (`_scope A` → `__SCOPE__ NIL A`), so op variants that differ only in a flag or mode become one native and their surface words live in `kernel/prelude.prs`
- **Category:** refactor
- **Importance:** low
- **Effort:** M
- **Depends on:** `T-038`, `T-086`

## Why

A native-bodied prelude rule maps its slots 1:1 to the native's operands (ADR 0161), so every
surface variant needs a native of its own: `__SCOPE__`/`__CATCHING__`, `__RULE__`/`__RULERIGHT__`,
`__LEXRULE__`/`__LEXSPLIT__`/`__LEXSKIP__`. The interpreter decides surface spelling that the
prelude should own. Writing a variant as a rule with a macro body that calls the general op
does not work: a raw slot hands the body a key rather than the value, a `_bind` slot stamps a site
on a macro, and every call costs an activation (probed 2026-11-23 on `_scope` over `_catching`:
corpus 28/152, and `_scope` runs for every ProScript block).

## What

- A prelude rule can fix operands of its native body to constants. The form is the spec's to
  choose.
- One native per family: scope (`_scope M` = no key, `_catching K M`), rule (`right` flag),
  lexical rule (chunk · split · skip). The natives count drops from 47 to 44.
- With one native for matching and parsing, the prelude can split `_parse` into `_match` (a
  lexical rule) and `_parse` (a grammar). ADR 0158 F3 kept `_parse` whole to avoid a new kernel
  word, which no longer applies when the word lives in the prelude.
- Native-bodied rules keep their fast path (no activation).

## Links

ADR 0158 (F3), 0161, 0170, 0172.
