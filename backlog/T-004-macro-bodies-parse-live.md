# T-004 — Macro bodies parse live (drop the body-parse freeze)

- **Summary:** A macro body is parsed whole at first activation under a frozen `cap`; making it live means dropping both the freeze and the unconditional cache
- **Category:** feature
- **Importance:** low
- **Effort:** L
- **Depends on:** none — deliberately closed for now, reopening it needs an ADR

## Why

The top level parses live — unit *i* sees the grammar unit *i−1* installed. A macro body does
not: `ensure_body` reads **every** unit of the body (`Parse.parse_unit` in a loop) at first
activation under the macro's frozen `cap`, and caches the result in `macro.parse` forever. A
`_bindbody` slot has the same limit at parse time: the body is read before the enclosing rule
has run, so the grammar cannot grow inside it (ADR 0085).

This is not a refactor. Dropping the freeze without the cache gives *first activation* freeze —
order-dependent and strictly worse. Doing it properly needs a gv-versioned per-macro cache, i.e.
reinstating the invalidation machinery ADR 0030 deleted, plus `--parse-dump` coverage for
body parses (otherwise the new surface has no regression net).

**Decided against, for now:** ADR 0031 kept the `cap` freeze precisely because it is what allows
`macro.parse` to be one cache with no invalidation. Reopening this is a sprint, not a cleanup.

## What

Drop the `cap` freeze and the unconditional body-parse cache, replacing them with a
gv-versioned per-macro cache, and extend `--parse-dump` to cover body parses.

## Links

Old `docs/backlog.md` item 4 ("BACKLOG 4"). ADR 0030, ADR 0031, ADR 0085. Blocks `T-005`.
