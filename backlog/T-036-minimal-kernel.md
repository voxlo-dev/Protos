# T-036 — A minimal kernel: two instructions, a quote, and primitives as dict values

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Shrink the interpreter's fixed language to `_store`/`_exec` plus quotation, move every other core op into dict-bound primitives and everything with a policy into Protos code — and decide which layer model carries it: four layers (`T-037`) or three (`T-038`)
- **Category:** decision
- **Importance:** low
- **Effort:** L
- **Depends on:** `T-017`, `T-066`, `T-067`

## Why

The project has been moving one way for several sprints: core ops became expressions
(ADR 0071), the meta layer became the expression layer (ADR 0074), pattern elements became values
(ADR 0077), and the newline terminal became a dict default instead of a keyword (ADR 0081). The
parser still hard-codes ~35 keywords. Taken to its end, that line gives a kernel small enough to
state as a calculus.

**Primitives move from the grammar into the data.** `_add` has to add somewhere — `_store` and
`_exec` alone cannot compute. Primitives do not disappear; they become a value form (native,
activated like a macro) bound in a pre-filled dict, the way Scheme binds `+` and Forth builds on
a dictionary of native words — nameable, inspectable (`_typeof`), overridable.

**Literal forms become functions over one quote.** Internally a `_macro … _end` is already a
token slice plus the grammar it was parsed under (`NBuild`), and `_binddefer`/`_bindbody` already
capture token slices. Making that intermediate a value — a **raw** from `_raw … _end` — lets
string, slot and pattern builders be primitives over it, lets the rule that captured a region
decide what it means, and leaves `_end` closing only one form. Code becomes data a program can
compute as a value of its own, not only as source text driven through `_exec` (ADR 0053).

**Irreducible** is what the parser needs while reading: the Pratt loop, the pattern matcher with
its shape checks, and the three ways a slot's extent is found — by precedence (`_binddefer`),
units until a terminal (`_bindbody`), tokens until a terminal (`_quote`'s scan).

**The calculus anchor** is McCarthy's 1960 Lisp: quote + application + a small set of primitives
as δ-rules — an *applied* calculus with a store. It approaches a pure one only once activations
have parameters (`T-030`).

## What

Decide whether Protos adopts this kernel, and with which layer model. Under ADR 0153, size is one
criterion alongside usability and understandability: an op stays or splits when that gives it a
single clear purpose, even at the cost of a larger kernel.

- **`T-037` — four layers:** kernel (`_store`/`_exec`/`_raw`) · native primitive library incl.
  the literal builders (`_macro` = raw + a builder) · `core.prs` · programs.
- **`T-038` — three layers:** kernel with `_macro` as syntax and a closed set of δ-rules ·
  `core.prs` with everything else · programs.

Common to both, and part of this decision:

- **The calling convention** — the crux. Without parser-known arities, arguments reach a
  primitive assembler-style (`_store` into argument keys, then `_exec`) or through rules the
  bootstrap installs, the rule's macro being the primitive itself. Both pass through dict keys,
  hence `T-030` and `T-034` first.
- **What moves up into Protos** regardless of model — mechanism stays down, policy goes up:

  | Component | Stays in the kernel | Moves up | Needs |
  | --- | --- | --- | --- |
  | Types | value representation, the one-step deref on bind | slot sorts as checker macros | `_typeof` |
  | Errors | raising with location (only the kernel knows tokens/frames), a fallback printer | taxonomy, formatting, `assert` | `_fail`, `_try`, errors as values |
  | Corpus runner | a minimal OCaml gate | the runner | `_keys`, directory listing, a fresh-state run |
  | Dumps | `--parse-dump` (nodes are not values) | value formatting | `_keys`, `_typeof` |
  | REPL | — | all of it | `_try` |
  | `_print` | write text to stdout | value → text, dispatching on `_typeof` (a char answers 7, ADR 0091) | `_str` |
  | CLI | take a file and arguments | `--trace` & co. as tools | `ARGS` default |
  | Depth limit | the check | the value, as a dict default like `EOL` | — |
  | Import | `_read` | search paths, modules | — |

- **Warnings that bind either model:** a trusted base — Alcotest and an OCaml gate keep testing
  the kernel, the Protos-side corpus tests the layers above it (a bless once froze a total failure
  as green). Fresh-state runs need their own semantics (what is shared with the caller, how the
  result comes back). Catchable errors collide with ADR 0032 — the frame stack must unwind, and
  the chain must be copied into the error value first.
- **Constraints:** a raw/macro literal is built once per site and carries its parse cache (else a
  loop re-parses every iteration); building from a raw parses under its captured grammar
  (ADR 0031); errors from Protos code still name the user's source line; performance measured
  before and after with a reproducible script; a REPL story.

- **Where comments live:** today `//` and `/* */` are ProScript rules, so `UNLOAD_PROSCRIPT`
  (ADR 0093) takes them with it and a DSL loaded after the unload has none. Whether comments are
  layer-1/2 (survive any unload) or language grammar is this ticket's layer question.
- **Number grammar left in the lexer:** `Lex.literal_end` still knows that `.digit` and `e±digit`
  continue a digit-led chunk — the last number knowledge in the kernel; `T-058` would move it up.

Natural first cut, either model: the pure calculator ops (arithmetic, `_len`/`_nth`, `_typeof`,
casts) as dict primitives.

## Links

ADR 0031, ADR 0032, ADR 0053, ADR 0071, ADR 0074, ADR 0077, ADR 0081. Variants: `T-037`,
`T-038`. Related: `T-015`, `T-023`, `T-030`, `T-033` (a text-only `_print` streams by
construction), `T-034`, `T-039`, `T-058`.
