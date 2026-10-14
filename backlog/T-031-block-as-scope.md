# T-031 — Is a block a scope?

- **Summary:** Does Protos have visible scope syntax — is `{ … }` a namespace boundary, is there a declaration, or does locality stay invisible and tied to the activation alone?
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-030`

## Why

Most languages hang scopes on block statements, and the surface for that already exists here:
`{ … }` is an ordinary ProScript rule over a `_bindbody` slot (ADR 0085), not a core construct.
Declaring it a scope would therefore be no delimiter work, but a **semantic** attribution to an
existing rule — block delimiters stay grammar-driven (ADR 0080), so scope and delimiter are
independent questions.

A block scope alone does **not** fix the cases `T-030` measures: nested `while` runs the same
block text twice, and both activations would see the same block scope. `T-030` therefore goes first.
It also decides, at engine level, whether a `{ … }` that arrives through a slot runs in its own
namespace or in the call site's. This ticket starts from that answer and decides the *surface*:
what a program can write to shield a name, or to reach past a local to an outer one.

## What

Decide which scope surface the language has — if any.

Known options:

- **None.** Locality is purely a property of the activation (`T-030`), invisible in the source.
  Cheap, no new syntax, and enough for the observed failures — but nothing lets a program
  shield a name on purpose.
- **The block is the boundary.** `{ … }` shields. Requires an answer to what that means for a
  `{ }` passed as a `macro`/`defer`/`body` slot and run elsewhere, and to what an assignment to an outer
  name does (write through, or create a new one?).
- **Explicit declaration.** A `_local`-like construct, or a rule over one. Explicit and
  independent of blocks, but new language surface in a core whose thesis is minimality
  (ADR 0026, ADR 0022 on grammar sprawl).

To be decided alongside, once a surface is chosen: whether it lives in the core or in ProScript.

## Links

`examples/proscript.prs` (the `{ }` rule), ADR 0080, ADR 0085. Related: `T-030` (the engine,
first), `T-032` (functions).
