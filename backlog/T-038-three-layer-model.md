# T-038 — Three-layer kernel: `_macro` as syntax, a closed δ-set, `core.prs`

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Build the kernel `T-036` chose: ~18 syntax words, every other op a native macro that `core.prs` gives a frameless rule, the `__`/`_` naming, the purpose splits of ADR 0158, `_catch`/`_throw`, and policy moved into the kernel layer
- **Category:** feature
- **Importance:** high
- **Effort:** XL
- **Depends on:** `T-072`, `T-073`, `T-074`, `T-071`

## Why

`T-036` settled the kernel in ADR 0156–0160. Today every op is a parser word and an opcode in
`eval.ml`; policy (value formatting, the REPL, the corpus runner, error decoration) is OCaml. The
build turns the op set into data the dict binds, states the calculus as one complete list, and
moves policy up where it costs nothing on a hot path.

## What

1. **Interpreter (OCaml), ADR 0161.** The reader, and only the syntax the first rule needs:
   `__macro__ … __end__`, `__word__`, the variadic pattern blocks, the slot builders, `__rule__`,
   `__ruleright__`, `__activate__`. No `_raw`, no precedence beyond the reader's.
2. **Native macros.** A new value form, pre-filled in the dict as `__NAME__`, meaningful only as
   a rule body (ADR 0161). Native when Protos cannot express it or when it sits on a hot path
   (ADR 0156): arithmetic, sequences, `__TYPEOF__`, casts, `__STORE__`, `__EXEC__`, `__EVAL__`,
   `__IF__`, `__WHILE__`, `__SIGN__`, `__CATCH__`, `__THROW__`, I/O, grammar mutation, pattern
   atoms, the lexical-rule constructors, `__KEYS__`, `__STR__`. Slot sort checks stay native in
   the matcher. The complete list goes into `konzept.md` (§1.4 is rewritten, with the drift list
   of `kernel-review.md` §8).
3. **`core.prs`.** One rule per native macro at the tightest precedence, stated once as a
   constant; a rule whose body is a native macro reduces without an activation (ADR 0157). Rules
   over the syntax words where they read well (`_rule`, `_pattern`, `_bind`, `_macro`), aliases
   `NIL`, `EOL`, `ERROR`, minimal loading. Spike first: whether `_macro` as a rule keeps a macro
   literal built once per site with its parse cache.
4. **Purpose splits (ADR 0158).** `_exec M` only activates; `_eval TEXT NAME`; `_read P` yields
   text, the `origin` table goes; `_parse` failure throws; `_setnth` and `NIL_KEY` go; `_len` of
   a non-sequence is a RunError. `_glued` follows `T-078`.
5. **Errors (ADR 0154).** Kernel errors thrown to `ERROR` as `[KIND, MESSAGE, WHERE]`, a fallback
   printer for an uncaught one; errors from `core.prs` still name the user's line.
6. **Naming (ADR 0161).** Interpreter words become `__name__`, its pre-filled values `__NAME__`;
   the corpus and the `.prs` files keep `_name` through `core.prs`, the OCaml tests move.
   `examples/` reorganises into `core.prs` and the program layer; formatting, the REPL and the
   corpus runner leave OCaml with coreutils (`T-053`).
7. **Module map (ADR 0159).** Native macros and dict defaults in modules of their own; names
   fixed in the spec, recorded in `docs/architecture.md`.

The opcode type survives or goes with this build's spec; `T-075` follows that.

**Constraints:** a macro literal is built once per site and keeps its parse cache; a body parses
under its captured grammar (ADR 0031, 0108); a trusted base: Alcotest and an OCaml gate test the
kernel, the Protos-side corpus the layers above (bless per package).

## Acceptance

- The native macros and syntax words written down in `konzept.md` as the complete list.
- The corpus green across the move.
- **Budget (ADR 0160):** bubblesort n=200 in the August program shape, on the ProScript programs
  load, at the August build's figure (0.468 s on LEOSLAPTOP), both builds re-measured in one
  session. A miss schedules `T-077`.

## Links

ADR 0154–0161. `artefacts/minimal-kernel/kernel-review.md`, `perf-diagnosis.md`. Prep: `T-072`,
`T-073`, `T-074`. Related: `T-070`, `T-075`, `T-077`, `T-078`, `T-079`.
