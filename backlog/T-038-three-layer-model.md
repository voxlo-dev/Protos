# T-038 — Three-layer kernel: `_macro` as syntax, a closed δ-set, `core.prs`

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Build the kernel `T-036` chose: `_macro` stays syntax, every fixed-arity op becomes a δ-rule with a native body applied without a frame, the purpose splits of ADR 0158 land, `_catch`/`_throw` ship, and policy moves into `core.prs`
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

1. **Kernel (OCaml).** The reader, the special forms with a reading rule of their own
   (`_macro … _end`, `_word`, the variadic pattern blocks, the slot builders), and the δ-set. No
   `_raw`.
2. **δ-set.** A δ-rule is a rule with sorted slots and a native body, reduced without an
   activation (ADR 0157). Native when Protos cannot express it or when it sits on a hot path
   (ADR 0156): arithmetic, sequences, `_typeof`, casts, `_store`, `_exec`, `_eval`, `_if`,
   `_while`, `_sign`, `_catch`, `_throw`, I/O, grammar mutation, the rule and lexical-rule
   constructors. Slot sort checks stay native in the matcher. The complete list goes into
   `konzept.md` (§1.4 is rewritten, with the drift list of `kernel-review.md` §8).
3. **Purpose splits (ADR 0158).** `_exec M` only activates; `_eval TEXT NAME`; `_read P` yields
   text, the `origin` table goes; `_parse` failure throws; `_setnth` and `NIL_KEY` go; `_len` of
   a non-sequence is a RunError. `_glued` follows `T-078`.
4. **Errors (ADR 0154).** Kernel errors thrown to `ERROR` as `[KIND, MESSAGE, WHERE]`, a fallback
   printer for an uncaught one; errors from `core.prs` still name the user's line.
5. **`core.prs`.** Value formatting, `try`/`assert`, the REPL, the corpus runner, dumps, import
   search, split into modules loaded by import.
6. **Module map (ADR 0159).** δ-set and dict defaults in modules of their own, formatting out of
   `oracle.ml`; names fixed in the spec, recorded in `docs/architecture.md`.

The opcode type survives or goes with this build's spec; `T-075` follows that.

**Constraints:** a macro literal is built once per site and keeps its parse cache; a body parses
under its captured grammar (ADR 0031, 0108); a trusted base: Alcotest and an OCaml gate test the
kernel, the Protos-side corpus the layers above (bless per package).

## Acceptance

- The δ-set written down in `konzept.md` as the complete list.
- The corpus green across the move.
- **Budget (ADR 0160):** bubblesort n=200 in the August program shape, on the ProScript programs
  load, at the August build's figure (0.468 s on LEOSLAPTOP), both builds re-measured in one
  session. A miss schedules `T-077`.

## Links

ADR 0154–0160. `artefacts/minimal-kernel/kernel-review.md`, `perf-diagnosis.md`. Prep: `T-072`,
`T-073`, `T-074`. Related: `T-070`, `T-075`, `T-077`, `T-078`.
