# T-037 — Four-layer model: kernel, native library, `core.prs`, programs

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Implement the minimal kernel with four layers — an OCaml kernel of `_store`/`_exec`/`_raw`, a native primitive library bound in the dict (literal builders included), the `core.prs` bootstrap, and programs; layers 1–3 ship, layer 4 is user code
- **Category:** feature
- **Importance:** low
- **Effort:** L
- **Depends on:** `T-036` (chooses between this and `T-038`)

## Why

One of the two layer models `T-036` weighs. Its strength is the smallest possible *syntax*: the
parser knows two instructions and one quote form, and even `_macro` is a builder over a raw value.
Its honest cost: layer 2 is compiled OCaml too — only its *binding* to names is data — so total
OCaml shrinks little. What moves is policy, not code volume.

## What

1. **Kernel (OCaml, compiled):** reader, Pratt parser, pattern matcher with its extent modes and
   shape checks, `_store`, `_exec`, `_raw … _end`, numbers and keys.
2. **Native library (OCaml, reachable as dict values, overridable):** arithmetic, sequence ops,
   `_typeof`, casts, loops, I/O, `_rule`, the builders over raw values (macro, string, slot,
   pattern, `_opt`/`_rep`/`_quote` as pattern values that splice), and the tooling primitives
   `T-036` lists (`_fail`, `_try`, `_keys`, `_str`, fresh-state run, …).
3. **`core.prs`:** gives the library its syntax (rules whose macro is the primitive), and holds
   everything with a policy — sorts, errors, REPL, corpus runner, dumps — split into modules
   loaded through the existing import mechanism.
4. **Programs:** ProScript and everything above it.

Acceptance: the corpus green across the move, the performance budget agreed in `T-036` met, the
REPL working as a layer-3/4 program.

## Links

`T-036` (decision, shared scope and constraints), `T-038` (the alternative), `T-006`.
