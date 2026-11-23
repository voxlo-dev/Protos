# T-038 — Three-layer kernel: `core.prs` over ~18 syntax words

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Move the op set onto native macros: the parser keeps ~18 syntax words, `core.prs` gives every other op a frameless rule and owns precedence, interpreter words become `__name__`, the complete list goes into `konzept.md`, and the build meets the August budget
- **Category:** feature
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-084`

## Why

`T-036` settled the kernel in ADR 0156–0161. With native macros reducing without a frame
(`T-084`), the parser words can become rules that the dict binds: the calculus is stated as one
complete list, and the interpreter holds only what the first rule needs.

## What

1. **Interpreter (ADR 0161).** The reader and only the syntax the first rule needs:
   `__macro__ … __end__`, `__word__`, the variadic pattern blocks, the slot builders,
   `__rule__`, `__ruleright__`, `__activate__`. No `_raw`, no precedence beyond the reader's.
2. **`core.prs`.** One rule per native macro at the tightest precedence, stated once as a
   constant; rules over the syntax words where they read well (`_rule`, `_pattern`, `_bind`,
   `_macro`); aliases `NIL`, `EOL`, `ERROR`; minimal loading.
3. **Naming (ADR 0161).** Interpreter words `__name__`, pre-filled values `__NAME__`; the corpus
   and the `.prs` files keep `_name` through `core.prs`, the OCaml tests move. `examples/`
   reorganises into `core.prs` and the program layer.
4. **`konzept.md` §1.4** rewritten as the complete list of syntax words and native macros, with
   the drift list of `kernel-review.md` §8.

Formatting, the REPL and the corpus runner leave OCaml with coreutils (`T-053`), not here.

**`_macro` as a rule (spike, ADR 0169):** a body-slot `NBuild` keeps build-once and its parse
cache, but a body slot balances only its own head, so `_macro BODY _end` is cut by a nested
`_pattern … _end`. Widen the balance to every opener closing on the same terminal, or keep
`__macro__` visible.

**Constraints:** a macro literal is built once per site and keeps its parse cache; a body parses
under its captured grammar (ADR 0031, 0108); Alcotest and an OCaml gate test the kernel, the
corpus the layers above (bless per package).

## Acceptance

- The native macros and syntax words written down in `konzept.md` as the complete list.
- The corpus green across the move.
- **Budget (ADR 0160, 0162):** bubblesort n=200 in the August program shape, on the ProScript
  programs load, at the August build's figure (0.468 s on LEOSLAPTOP), both builds re-measured
  in one session. A miss schedules `T-077`.

## Links

ADR 0154–0162. `artefacts/minimal-kernel/kernel-review.md`, `perf-diagnosis.md`. Split into
`T-082`, `T-083`, `T-084` and this ticket. Related: `T-075`, `T-077`, `T-079`, `T-080`, `T-081`, `T-085`.
