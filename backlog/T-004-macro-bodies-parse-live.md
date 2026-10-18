# T-004 — Macro bodies parse live

- **Summary:** A body parses unit by unit under its `cap` plus the grammar changes of its own activation; `_bindbody` finds its end by token balance; the body-parse cache and `--parse-dump` follow
- **Category:** feature
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

The top level parses live: unit *i* sees the grammar that unit *i−1* installed. A macro body does
not. `ensure_body` reads **every** unit of the body at first activation under the macro's frozen
`cap`, and caches the result in `macro.cache` forever. A `_bindbody` slot has the same limit at
parse time, because the body is read before the enclosing rule has run (ADR 0085). As a result,
a rule installed inside a body cannot be used on the body's next line. A local function (`T-052`)
needs exactly that, and `define`'s raw-text body (`T-051`) exists only to work around it.

The variant is settled (ADR 0108): the grammar stays lexical. A body never sees rules installed
elsewhere after its snapshot, so the invalidation machinery that ADR 0030 deleted is not needed.

## What

- A body (`_macro … _end` and `_bindbody`) parses one unit at a time. Each unit is parsed under
  `cap` plus the grammar changes its own activation has made so far, callees included
  (ADR 0108).
- A `_bindbody` slot finds its end by a token balance of the rule's own delimiters, not by parsing
  (ADR 0110). Its units are parsed lazily.
- A body that changes no grammar behaves exactly as today, cache included. A body that changes the
  grammar on every activation does not re-parse needlessly when its changes are the same.
- `--parse-dump` covers body parses, so the new surface has a regression net.
- konzept §3.4c, §5.1 and §5.2 describe the new rule. ADR 0031 and 0085 are revisited.

## Links

ADR 0030, 0031, 0085, 0108, 0110. Unblocks `T-005`, `T-051`, `T-052`.
