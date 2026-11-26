# T-096 — `_end` as a bootstrappable terminal

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** The interpreter knows `_end` and a fixed set of openers (`_macro`, `_pattern`, `_opt`, `_rep`, `_alt`) that the macro reader balances; a layer cannot add an `_end`-closed form like `_list … _end`, so make the block terminal bootstrappable and find a form that a layer can extend
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-092`

## Why

`T-092` wanted `_list A B _end` and `_text C … _end` in coreutils. Inside a macro body the
`_end` closes the body instead, because the macro reader finds a body's extent by counting `_end`
against openers hard-wired in `lex.ml` (`is_end_opener`). `_list`/`_text` now run to the end of the
line, so they must be the last operand there. The kernel's own words come from the prelude through
`__bootstrap__` (ADR 0173); the block terminal and its openers are the last piece of reader syntax that
does not.

## What

- The question: how a body's extent is found when a layer may add `_end`-closed forms — the openers as
  a set the prelude (and coreutils) extend, a terminal per form, or extent from the parse instead of
  a token count. The memory of ADR 0079/0085 holds: extent must not depend on parsing content.
- `_end` and its openers installed through `__bootstrap__` or the grammar, not named in `lex.ml`.
- `_list` and `_text` in coreutils move to the closed form once it exists.

## Links

ADR 0079, 0085, 0173, 0181. `lib/lex.ml` (`is_end_opener`), `kernel/prelude.prs`, `kernel/coreutils.prs`.
