# T-031 — ProScript blocks are scopes, `local` declares

- **Summary:** Build ADR 0102 in ProScript — `{ … }` runs its body in `_scope`, a `local x = v` rule declares, ProScript's own rules keep their scratch in `local` and drop the clobbering workarounds
- **Category:** feature
- **Importance:** high
- **Effort:** M
- **Depends on:** `T-030`

## Why

ProScript works around global slots instead of nesting: `IF_M` rescues its condition into
`RUNIF`, post-increment into a global `TEMP`, `for` drives `_whilenot0` because `while` does not
nest, `+` on sequences is written in core ops only, and `docs/proscript.md` keeps a table of the
nestings that work. Once `T-030` gives the core scopes, ProScript can use them and the workarounds
lose their reason.

## What

- **Block rule:** `{ … }` wraps its body in `_scope`, so every block is a scope. A `local` in it
  dies with the block. An undeclared write goes outward (ADR 0102).
- **`local` rule:** `local x = v` declares `x` in the innermost scope and yields `v`. Its own body
  must be a raw `_macro … _end`, not `{ … }`: a block body is a scope of its own, and the
  declaration would die in it.
- **ProScript's own rules** keep their scratch keys in `local` (`ITID`/`ITREM`/`ITCUR`, `RES`,
  `IFRES`, `PL*`, …). `for` and `until` may build on `while`. `RUNIF`, `TEMP` and the
  core-ops-only restriction on `PLUS_M` go, or stay with a stated reason.
- **Docs:** `docs/proscript.md` drops the nesting table and the workaround explanations, and
  describes `{ }` as a scope and `local`.

**Acceptance:** the corpus holds a nested `for` in `for`, `while` in `while`, `+` on strings
inside a `for`, a block-local `local` that does not leak, and an `if` body writing an outer
variable. `brainfck.prs` and every example still run.

## Links

ADR 0102, `examples/proscript.prs`, `docs/proscript.md` ("Grenzen"). Related: `T-030`
(prerequisite), `T-032`.
