# T-036 — A minimal kernel: two instructions, a quote, and primitives as dict values

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Decide the kernel the v1.0 build is cut for: which of the parser's 60 words stay syntax, which become dict-bound primitives and which become Protos code, under which calling convention, and with which layer model, four layers (`T-037`) or three (`T-038`)
- **Category:** decision
- **Importance:** low
- **Effort:** L
- **Depends on:** `T-017`, `T-066`, `T-067`
- **Settled:** ADR 0156–0160 — three layers (`T-038`), `T-037` closed

## Why

The project has been moving one way for several sprints: core ops became expressions (ADR 0071),
the meta layer became the expression layer (ADR 0074), pattern elements, grammars and rules became
values (ADR 0077, 0141, 0152), and literal forms and comments became lexical rules (ADR 0143,
0144, 0149). The parser still knows 60 words: 42 fixed-arity ops and 18 special forms. 24 of
them only build pattern, slot and rule values. Taken to its end, the line gives a kernel small
enough to state as a calculus.

**Primitives move from the grammar into the data.** `_add` has to add somewhere, since `_store`
and `_exec` alone cannot compute. Primitives do not disappear. They become a value form (native,
activated like a macro) bound in a pre-filled dict, the way Scheme binds `+` and Forth builds on a
dictionary of native words: nameable, inspectable (`_typeof`), overridable.

**Irreducible** is what the reader needs while reading: the Pratt loop, the pattern matcher with
its shape checks, the lexical-rule chunker, `digit+`, and the two ways a slot's extent is found,
by precedence (`_bind*`, `_binddefer`) and by token balance up to the terminal behind it
(`_bindbody`, `_bindin`). Three quote forms need the reader today: `_macro … _end`, `_word` and
the name a `_bind*` reads.

**The calculus anchor** is McCarthy's 1960 Lisp: quote, application and a small set of primitives
as δ-rules, an applied calculus with a store.

Size is one criterion (ADR 0153). An op stays or splits when that gives it one clear purpose,
even at the cost of a larger kernel.

## What

Decide whether Protos adopts this kernel, and with which layer model.

- **`T-037`, four layers:** kernel (`_store`/`_exec`/`_raw`), a native primitive library that
  includes the literal builders (`_macro` = raw + a builder), `core.prs`, programs.
- **`T-038`, three layers:** kernel with `_macro` as syntax and a closed set of δ-rules,
  `core.prs` with everything else, programs.

The questions to settle, with the review's findings (`kernel-review.md`) as input:

1. **The calling convention.** A core op already behaves as a nud rule at the tightest precedence
   with sorted slots. Six places read the shape of an operand node instead of its value; the
   targets of `_store`, `_del`, `_local`, `_read`, `_setnth` and `_cap` are the main one
   (`T-072`). Is a primitive a native body behind a rule the bootstrap installs, and how is it
   applied without paying an activation?
2. **`_raw`.** Strings are lexical rules and pattern blocks read evaluated elements, so a raw
   value would serve `_macro` and the two slot modes that wrap a slice. Is code as a value a
   program computes on a v1.0 goal, or does `_macro` stay syntax? This is most of the difference
   between the two models.
3. **Pattern blocks.** `_pattern`/`_opt`/`_rep`/`_alt … _end` stay variadic forms, or become
   unary builders over a list, which leaves `_end` closing one form and needs a list writable in
   core.
4. **Purpose splits and drops** the review proposes: `_exec` against driving a text (`_eval`),
   `_read` without a target key, `_parse` against `_match`, `_setnth`, `NIL_KEY`, `_glued`,
   `_len` on a non-sequence.
5. **Where the ops of ADR 0154 and 0155 live:** `_catch`, `_throw`, `_while`, `_if`, `_sign`
   (kernel, primitive or `core.prs`).
6. **Rule lifetime** (`T-070`), if it becomes a kernel mechanism.
7. **The module map.** Primitives out of `eval.ml`, the dict out of `build.ml`, value formatting
   out of `oracle.ml`.

What moves up into Protos regardless of model. Mechanism stays down, policy goes up:

| Component | Stays in the kernel | Moves up | Needs |
| --- | --- | --- | --- |
| Types | value representation, the one-step deref on bind | slot sorts as checker macros | `_typeof` |
| Errors | raising `[KIND, MESSAGE, WHERE]` to `ERROR` with the location formatted at the throw (ADR 0154), a fallback printer for an uncaught one | formatting, `try`, `assert`, what a user error looks like | `_catch`, `_throw` |
| Corpus runner | a minimal OCaml gate | the runner | `_keys`, directory listing, a fresh-state run |
| Dumps | `--parse-dump` (nodes are not values) | value formatting | `_keys`, `_typeof` |
| REPL | — | all of it | `_catch` |
| `_print` | write text to stdout | value → text, dispatching on `_typeof` (a char answers 7, ADR 0091) | `_str` |
| CLI | take a file and arguments | `--trace` & co. as tools | `ARGS` default |
| Depth limit | the check | the value, as a dict default like `EOL` | — |
| Import | reading a file, driving a text under a name | search paths, modules | — |

- **Warnings that bind either model:** a trusted base. Alcotest and an OCaml gate keep testing
  the kernel, the Protos-side corpus tests the layers above it (a bless once froze a total failure
  as green). Fresh-state runs need their own semantics: what is shared with the caller, how the
  result comes back.
- **Constraints:** a macro literal is built once per site and carries its parse cache; a body
  parses under its captured grammar (ADR 0031, 0108); errors from Protos code still name the
  user's source line; a REPL story.
- **Performance.** `bench/bench.py` against `perf-baseline.md`, both sides re-measured in one
  session. `perf-diagnosis.md` prices the move: an activation costs ~0.5–0.7 µs, a policy written
  in Protos pays one per rule it uses, and ProScript's type dispatch already makes `a + b` 88
  activations. The budget has to say which baseline figure the build must hold, given that
  `T-069` and `T-071` shift it independently of the model. A minimal kernel is faster than today
  only if a native body behind a rule is applied without a frame (`a - b` then costs no
  activation instead of one). It is slower if arguments travel through `_store` plus `_exec`, or
  if a per-bind policy such as a sort check becomes Protos code.

Natural first cut, either model: the pure calculators (arithmetic, `_len`, `_nth`, `_append`,
`_typeof`, the casts) as dict primitives. Preparatory refactorings valid under both: `T-072`,
`T-073`, `T-074`.

## Links

`artefacts/minimal-kernel/kernel-review.md`, `perf-diagnosis.md`, `perf-baseline.md`. ADR 0031,
0071, 0074, 0077, 0101, 0152–0155. Variants: `T-037`, `T-038`. Related: `T-069`–`T-075`,
`T-053`, `T-061`.
