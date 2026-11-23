# Backlog — Protos

Ticket index · template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

**Next ticket: `T-088`**

**Ticket ID = old backlog item number.** `T-009` is what the ADRs and the frozen `artefacts/`
call "BACKLOG 9". Those documents are append-only and were not rewritten, so the mapping is
1:1 by construction and stays that way. `T-016`/`T-017` come from the old "Also open, tracked
elsewhere" section.

## Roadmap to v1.0

The tickets on this board are the v1.0 scope: no new feature tickets until it ships (bugs and
refinements still welcome). Sprints 1–6 (`pattern-elements`, `lexical-rules`, `grammar-values`,
`minimal-kernel`, `usable-speed`, `kernel-prep`) are shipped; sprint 7 `kernel-build` is running; the kernel is decided (ADR 0153–0161). Rule of the
order from here: clear the ground with refactorings, then build the kernel; what builds on its
layer model or calling convention comes after.

| # | Sprint | Tickets | Why together |
| --- | --- | --- | --- |
| 7 | `kernel-build` | `T-078`, `T-082`, `T-083`, `T-084`, `T-038` | the build: `_glued` out, `_catch`/`_throw` (ADR 0154), the purpose splits of ADR 0158, native macros reduced without a frame, `core.prs` op rules |
| 8 | `kernel-refine` | `T-080`, `T-081`, `T-075` if an opcode type survives | on the finished kernel: dispatch by slot sort, the last `_bind*` merge, the op table |
| 9 | `coreutils` | `T-053`, `T-042` | the kernel's language-neutral sublayer (ADR 0161) and the notations; the warning channel lands with its error layer |
| 10 | `lambdas-types` | `T-050`, `T-061` | values that carry behaviour and user types, both hang on the calling convention |
| 11 | `libraries` | `T-055` | ProScript libraries in the programs layer, on coreutils and lambdas |
| 12 | `surface-completion` | `T-049` | the ProScript surface last, once everything it covers exists |
| 13 | `fast-proscript` | `T-071` | the optimised ProScript, written once against the complete surface (ADR 0162) |

Unscheduled: `T-085` (`_glued` back?) `T-086` (ProScript `return`) and `T-087` (element writes in core), after sprint 7; `T-077` (compiled bodies), only if the August figure (ADR 0160) is missed after sprint 7; `T-079` (`__bootstrap__`), a retrofit any time after sprint 7.

## Draft

- [`T-087`](T-087-nth-place-in-core.md) Writing one list element in core — Core code cannot write one element of a list without a rule: `_nth` dereferences its operand, so `_store (_nth X I) V` fails; decide how a core-only `.prs` addresses an element as a place once `_nth` becomes a `core.prs` rule · decision · medium · S · depends on `T-038`
- [`T-086`](T-086-proscript-return.md) ProScript `return` over a per-activation tag — Give `define`d functions `return V` / bare `return` over a fresh `_catch` tag per activation (ADR 0154), once the kernel can run a rule body under a catch without losing the body's self-sight · feature · medium · M · depends on `T-038`
- [`T-085`](T-085-glued-return.md) Does `_glued` come back? — `_glued` left the kernel for the build in one revertible commit (ADR 0165); once the kernel stands, decide whether a surface need (`a[i]` against `f [list]`) brings it back, as a kernel word or through the lexical layer · decision · low · S · depends on `T-038`
- [`T-080`](T-080-typed-slots-dispatch.md) Typed slots and dispatch by slot sort — One word `_bindtype T X` carries a slot's sort as a type id, replacing `_bindplace`/`_bindmacro`/`_bindchar`; parser-equal rules differing only in slot sorts are chosen at bind time, so `int + int` reaches a native body without the `_typeof` cascade · feature · medium · L · after `T-038`, room kept by `T-084`
- [`T-081`](T-081-bindbody-into-bindin.md) `_bindbody` as `_bindin` under the live grammar — One slot mode differing only in grammar; merge the words once the kernel has a value for the live grammar · refactor · low · S · depends on `T-038`
- [`T-055`](T-055-proscript-libraries.md) ProScript libraries (Math, Collections, String) — Library functions like `until` become ordinary functions in importable ProScript libraries instead of fixed rules, in the programs layer (ADR 0161) · feature · low · M · depends on `T-053`, `T-050`
- [`T-061`](T-061-configurable-type-system.md) A configurable type system: types, objects, structs — A program cannot declare its own types; decide how it defines types, objects and real structs, and how they meet `_typeof`, slot sorts, `==` and `_print` · decision · medium · L · depends on `T-036`, `T-050`
- [`T-053`](T-053-base-layer.md) coreutils — The kernel's second sublayer (ADR 0161): quote, comment, import with a module manager, a ruleset manager, Set/Map, formatting, REPL, corpus runner; `numbers.prs` rewritten into the notation layer · feature · low · L · depends on `T-038`
- [`T-077`](T-077-compiled-bodies.md) Compiled bodies: inline trivial rule bodies, resolve slots ahead of time — If the interpreter is still too slow after `T-069` and the kernel build, stop paying one activation per rule reduction: inline bodies that are a single op over their slots, and compile cached units to closures with slots resolved by index · feature · low · XL · depends on the kernel build
- [`T-079`](T-079-bootstrap-word.md) `__bootstrap__` as the interpreter's only grammar — Replace the ~18 syntax words of ADR 0161 by `__bootstrap__ KEYWORD NATIVE`, the native carrying its own pattern; the reader forms become native macros · decision · low · S · depends on `T-038`

## Backlog

- [`T-071`](T-071-proscript-hot-paths.md) An optimised ProScript written in core Protos — A numeric `a + b` costs 88 macro activations, `a == b` 379, an `if` 19 and a range element ~200; write ProScript a second time, directly on core ops with `_if` and `_sign`, as the implementation programs load, and keep today's `proscript.prs` as the demo of the language growing itself · refactor · high · L · depends on `T-076`, `T-049`
- [`T-075`](T-075-opcode-classes.md) Opcode classes as types, one op table — The flat `opcode` type forces four functions to list ~40 foreign opcodes as "not an X opcode" and ~25 arity errors that cannot occur; split it by op class and keep keyword, opcode and arity in one table · refactor · low · M · depends on `T-036`
- [`T-050`](T-050-lambdas.md) Lambdas: functions as values — A function can only exist as a rule (ADR 0106); add a value form with parameters (`{ X Y -> X + Y }`) and an explicit way to apply it, so code can be passed, returned and called · feature · medium · L · depends on `T-032`
- [`T-049`](T-049-proscript-surface-completion.md) ProScript covers every core instruction — Still missing: flexible `for` (`of`, bare count) and `switch` · feature · medium · L
- [`T-042`](T-042-shadowing-warning.md) Should shadowing a rule warn? — A younger rule silently shadows every older rule of its shape or that it conflicts with (ADR 0093); a warning needs a diagnostic channel the interpreter does not have · decision · low · S
