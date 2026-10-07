# T-038 — Three-layer model: kernel with a closed δ-set, `core.prs`, programs

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Implement the minimal kernel with three layers — `_macro` stays syntax beside `_store`/`_exec`/`_raw`, the kernel carries a closed list of δ-rules as dict defaults, and everything else moves into `core.prs`; layers 1–2 ship, layer 3 is user code
- **Category:** feature
- **Importance:** low
- **Effort:** L
- **Depends on:** `T-036` (chooses between this and `T-037`)

## Why

The alternative to `T-037`. With `_macro` (abstraction) in the kernel, everything that is only
abstraction and composition can be written in Protos, and the separate native layer collapses.
What remains native is not a layer but a **list** — and that list is the precise definition of the
calculus, worth stating in full in `konzept.md` the way McCarthy listed his seven.

## What

1. **Kernel (OCaml):** syntax (`_store`, `_exec`, `_macro`, `_raw`, literals) plus a closed set of
   δ-rules, bound in the dict like `EOL`. **Membership criterion:** not expressible in Protos
   (I/O, reflection — `_typeof`/`_keys`, grammar mutation — `_rule`, raw builders, unwinding —
   `_fail`/`_try`, fresh-state run) **or** unreasonably slow in it (arithmetic, sequences).
   Roughly 25 entries. Making data into a decision (zero test, key equality) is in the set:
   macros give Church-style booleans, but not a boolean from a value.
2. **`core.prs`:** everything that is a policy — sorts, errors, comparisons, string and list
   functions over the base ops, REPL, corpus runner, dumps, import logic — split into modules
   (`core/types.prs`, `core/errors.prs`, `core/repl.prs`, …).
3. **Programs:** ProScript and everything above it.

**Option: tail-call optimisation in the kernel.** If a body's last unit is an `_exec`, the frame
is reused — recursion becomes iteration, the depth limit stops killing loops, and `_whilenot0`
leaves the δ-set for `core.prs`.

The price is a heavier `core.prs`: a bug there breaks everything, so it needs its own tests
beside the kernel's OCaml gate; a per-bind sort check in Protos is expensive (measure — a single
check may have to come back as a δ-rule); its errors must still point at the user's line.

Acceptance: the δ-set written down in `konzept.md` as the complete list, the corpus green across
the move, the performance budget agreed in `T-036` met.

## Links

`T-036` (decision, shared scope and constraints), `T-037` (the alternative), `T-030` (closures
would shrink the δ-set further).
