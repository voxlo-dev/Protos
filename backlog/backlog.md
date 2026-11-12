# Backlog — Protos

Ticket index · template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

**Next ticket: `T-080`**

**Ticket ID = old backlog item number.** `T-009` is what the ADRs and the frozen `artefacts/`
call "BACKLOG 9". Those documents are append-only and were not rewritten, so the mapping is
1:1 by construction and stays that way. `T-016`/`T-017` come from the old "Also open, tracked
elsewhere" section.

## Roadmap to v1.0

The tickets on this board are the v1.0 scope: no new feature tickets until it ships (bugs and
refinements still welcome). Sprints 1–3 (`pattern-elements`, `lexical-rules`, `grammar-values`)
are shipped. Rule of the order from here: decide the kernel, make the interpreter usable with
what is already decided, clear the ground with refactorings that hold under either layer model,
then build the kernel; what builds on its layer model or calling convention comes after.

| # | Sprint | Tickets | Why together |
| --- | --- | --- | --- |
| 4 | `minimal-kernel` (running) | `T-017`, `T-066`, `T-067`, `T-068`, `T-036` | the kernel decision: three layers (`T-038`), `T-037` closed, the August speed as budget, ops as `core.prs` rules over native macros (ADR 0156–0161) |
| 5 | `usable-speed` | `T-069`, `T-076`, `T-071`, `T-070` | the measured costs, none of which waits for the kernel: key resolution, the two ops ADR 0155 already decided, a ProScript written on them, and the lifetime of a rule a function activates. Ends with a new baseline |
| 6 | `kernel-prep` | `T-072`, `T-073`, `T-074`, `T-078` | `_glued` decided before the build, and behaviour-neutral refactorings: targets as places is the precondition of the calling convention, bare body slices the code shape of a macro value, one slot builder a smaller parser |
| 7 | `kernel-*` | `T-038`, `T-075` if an opcode type survives | the build, likely several sprints: native macros and `core.prs` op rules without a frame, `_catch`/`_throw` (ADR 0154), the purpose splits of ADR 0158, policy into `core.prs` |
| 8 | `coreutils` | `T-053`, `T-042` | the kernel's language-neutral sublayer (ADR 0161) and the notations; the warning channel lands with its error layer |
| 9 | `lambdas-types` | `T-050`, `T-061` | values that carry behaviour and user types, both hang on the calling convention |
| 10 | `libraries` | `T-055` | ProScript libraries in the programs layer, on coreutils and lambdas |
| 11 | `surface-completion` | `T-049` | the ProScript surface last, once everything it covers exists |

Unscheduled: `T-077` (compiled bodies), only if the August figure (ADR 0160) is missed after sprint 7; `T-079` (`__bootstrap__`), a retrofit any time after sprint 7.

## Draft

- [`T-055`](T-055-proscript-libraries.md) ProScript libraries (Math, Collections, String) — Library functions like `until` become ordinary functions in importable ProScript libraries instead of fixed rules, in the programs layer (ADR 0161) · feature · low · M · depends on `T-053`, `T-050`
- [`T-061`](T-061-configurable-type-system.md) A configurable type system: types, objects, structs — A program cannot declare its own types; decide how it defines types, objects and real structs, and how they meet `_typeof`, slot sorts, `==` and `_print` · decision · medium · L · depends on `T-036`, `T-050`
- [`T-053`](T-053-base-layer.md) coreutils — The kernel's second sublayer (ADR 0161): quote, comment, import with a module manager, a ruleset manager, Set/Map, formatting, REPL, corpus runner; `numbers.prs` rewritten into the notation layer · feature · low · L · depends on `T-038`
- [`T-077`](T-077-compiled-bodies.md) Compiled bodies: inline trivial rule bodies, resolve slots ahead of time — If the interpreter is still too slow after `T-069`, `T-071` and the kernel build, stop paying one activation per rule reduction: inline bodies that are a single op over their slots, and compile cached units to closures with slots resolved by index · feature · low · XL · depends on the kernel build, `T-071`
- [`T-079`](T-079-bootstrap-word.md) `__bootstrap__` as the interpreter's only grammar — Replace the ~18 syntax words of ADR 0161 by `__bootstrap__ KEYWORD NATIVE`, the native carrying its own pattern; the reader forms become native macros · decision · low · S · depends on `T-038`

## Backlog

- [`T-038`](T-038-three-layer-model.md) Three-layer kernel — Build the kernel `T-036` chose: ~18 syntax words, every other op a native macro that `core.prs` gives a frameless rule, the purpose splits of ADR 0158 land, `_catch`/`_throw` ship, and policy moves into `core.prs` · feature · high · XL · depends on `T-072`, `T-073`, `T-074`, `T-071`
- [`T-078`](T-078-glued.md) Does `_glued` stay? — No bootstrap user, six corpus uses, ~95 lines of parser; decide whether ProScript uses it (`a[i]` against `[list]`) or it leaves the kernel · decision · low · S
- [`T-069`](T-069-namespace-lookup-cost.md) Key resolution rehashes the key for every namespace — Every key access probes each namespace of the env with its own hash of the key and then hashes again to read; a spike without the rehash ran 27–30 % faster · refactor · medium · S
- [`T-070`](T-070-rule-lifetime.md) Does a rule activated inside a function end with it? — `_activate` is global and permanent, so a `define` nested in a function leaks its rule and adds a shadowing copy on every call; decide whether an activation made inside a scope ends with it · decision · medium · M
- [`T-072`](T-072-targets-are-places.md) An effect op's target is whatever evaluates to a place — `_store`, `_del`, `_local`, `_read`, `_setnth` and `_cap` read their target off the shape of the operand node; make the target an evaluated place, so an op needs only values · refactor · medium · M
- [`T-076`](T-076-if-and-sign-first.md) `_if` and `_sign` ahead of the kernel build — Ship the two ops ADR 0155 decided, `_if V T E` and `_sign X`, as ordinary core ops now, so the optimised ProScript (`T-071`) does not wait for the whole kernel build · feature · high · S · depends on `T-036`
- [`T-071`](T-071-proscript-hot-paths.md) An optimised ProScript written in core Protos — A numeric `a + b` costs 88 macro activations, `a == b` 379, an `if` 19 and a range element ~200; write ProScript a second time, directly on core ops with `_if` and `_sign`, as the implementation programs load, and keep today's `proscript.prs` as the demo of the language growing itself · refactor · high · L · depends on `T-076`
- [`T-073`](T-073-macro-body-slices.md) A macro body is a token array; `NBuild` holds the bare slice — A deferred or body slot wraps its slice in synthetic `_macro … _end` tokens that `make_macro` strips again, and a body is stored as a list every consumer converts to an array; hold the bare slice as an array throughout · refactor · low · M
- [`T-074`](T-074-one-slot-builder.md) One path builds a slot — A slot value is built four ways (seven `_bind*` words, the `_collect` prefix, `_bindin`, the wordless `Mkslot`); make `_collect` an op on a slot value so the parser's lookahead cases go · refactor · low · M
- [`T-075`](T-075-opcode-classes.md) Opcode classes as types, one op table — The flat `opcode` type forces four functions to list ~40 foreign opcodes as "not an X opcode" and ~25 arity errors that cannot occur; split it by op class and keep keyword, opcode and arity in one table · refactor · low · M · depends on `T-036`
- [`T-050`](T-050-lambdas.md) Lambdas: functions as values — A function can only exist as a rule (ADR 0106); add a value form with parameters (`{ X Y -> X + Y }`) and an explicit way to apply it, so code can be passed, returned and called · feature · medium · L · depends on `T-032`
- [`T-049`](T-049-proscript-surface-completion.md) ProScript covers every core instruction — Still missing: flexible `for` (`of`, bare count) and `switch` · feature · medium · L
- [`T-042`](T-042-shadowing-warning.md) Should shadowing a rule warn? — A younger rule silently shadows every older rule of its shape or that it conflicts with (ADR 0093); a warning needs a diagnostic channel the interpreter does not have · decision · low · S
