# T-036 — A minimal kernel: `_store`, `_exec`, `_raw` and a dict of primitives

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Shrink the interpreter's fixed language to two instructions (`_store`, `_exec`) and one quotation form (`_raw … _end`); every other core op and literal form becomes a primitive value in a pre-filled dict, given syntax by a bootstrap that runs before ProScript
- **Category:** decision
- **Importance:** low
- **Effort:** L
- **Depends on:** `T-030`, `T-034` — and in practice most of the backlog; this is the last step, not the next one

## Why

The project has been moving one way for several sprints: core ops became expressions
(ADR 0071), the meta layer became the expression layer (ADR 0074), pattern elements became values
(ADR 0077), and the newline terminal became a dict default instead of a keyword (ADR 0081). The
parser still hard-codes ~35 keywords. Taken to its end, that line gives a kernel small enough to
state as a calculus.

**Primitives move from the grammar into the data.** `_add` has to add somewhere — `_store` and
`_exec` alone cannot compute. So primitives do not disappear; they become a value form (native,
activated like a macro) bound in a pre-filled dict, the way Scheme binds `+` and Forth builds on
a dictionary of native words. They become nameable, inspectable (`_typeof`) and overridable.

**Literal forms move from the parser into functions over one quote.** Internally a `_macro … _end`
is already a token slice plus the grammar it was parsed under (`NBuild`), and `_binddefer`/
`_bindbody` already capture token slices and wrap them. Making that intermediate a value — a
**raw**: tokens plus frozen grammar, returned by `_raw … _end` — turns the literal forms into
primitives over it: a macro, a string (tokens carry their whitespace, so text is exact), a slot,
a pattern. `_end` then closes only `_raw`, so the reserved-closer list collapses to one word, and
what a captured region *means* is decided by the rule that captured it, not by the parser.

**What stays irreducible** is what the parser needs while reading: the Pratt loop, the pattern
matcher, and the three ways a slot's extent is found — by precedence (`_binddefer`), units until
a terminal (`_bindbody`), tokens until a terminal (`_quote`'s scan). Those modes would yield a
raw instead of a fixed wrapping.

**The calculus anchor** is McCarthy's 1960 Lisp: `quote` + evaluation/application + a handful of
primitives. Here: `_raw` as quote, `_exec` as application, `_store` as binding, the sequence ops
over raw values as `car`/`cdr`/`cons`. It is an *applied* calculus with a store — primitives are
δ-rules. It only approaches a pure one if activations get parameters (`T-030`), at which point
`_macro` is close to λ and `_exec` to application. Code becomes data a program can compute,
which also closes the self-extension thesis (`T-006`'s `_unpackmacro` falls out of it).

## What

Decide whether Protos adopts this kernel, and if so its shape:

- **The kernel:** parser (Pratt + pattern matching + extent modes, numbers, keys, `_raw … _end`),
  the instructions `_store` and `_exec`, and a native primitive value form. Everything else —
  arithmetic, sequence ops, `_typeof`, casts, loops, I/O, `_rule`, and the builders for macro,
  string, slot and pattern — is a dict default.
- **The calling convention** — the crux. Without fixed arities in the parser, arguments reach a
  primitive either assembler-style (`_store` into argument keys, then `_exec`) or through rules a
  bootstrap installs (`_rule … _pattern _word _add _bind A _bind B _end ADD`, the rule's macro
  being the primitive itself). Both pass through dict keys, which is why `T-030` (activation
  namespaces) and `T-034` (binding reads its own writes) must be settled first.
- **The bootstrap layer** — a program before ProScript (`core.prs`) that gives the primitives
  their syntax. It will be the least readable code in the project; that is acceptable only if it
  stays small.

Constraints any answer must meet:

- **Identity and caching.** A raw literal is built once per site and carries its body-parse cache,
  as `NBuild` does today. Otherwise a loop re-parses its body on every iteration.
- **Frozen grammar.** Building a pattern or macro from a raw parses under the raw's captured
  grammar (ADR 0031), never the current one — else this inherits `_unpack`'s open question.
- **Diagnostics.** Errors inside primitives still name the source line and the operand, not just
  argument keys.
- **Performance is measured, not assumed:** a benchmark (bubblesort or similar) before and after,
  with a reproducible script — the recorded baseline is not.
- **The REPL story.** It starts without a grammar today; decide whether it loads `core.prs` or
  stays at assembler level.

Natural first cut, if adopted: the pure calculator ops (arithmetic, `_len`/`_nth`, `_typeof`,
casts) as dict primitives — no control flow, no parse-time effects.

## Links

ADR 0031, ADR 0053 (`_exec` on a string), ADR 0071, ADR 0074, ADR 0077, ADR 0081.
Related: `T-006` (largely absorbed by `_raw`), `T-015` (sequence ops over raw values), `T-023`
(rule dispatch), `T-030`, `T-034`.
