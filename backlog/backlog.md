# Backlog — Protos

Ticket index · template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

**Next ticket: `T-076`**

**Ticket ID = old backlog item number.** `T-009` is what the ADRs and the frozen `artefacts/`
call "BACKLOG 9". Those documents are append-only and were not rewritten, so the mapping is
1:1 by construction and stays that way. `T-016`/`T-017` come from the old "Also open, tracked
elsewhere" section.

## Roadmap to v1.0

The tickets on this board are the v1.0 scope: no new feature tickets until it ships (bugs and
refinements still welcome). Rule of the order: what shapes the kernel comes before `T-036`, so the
minimal kernel is cut for the finished feature set; what builds on its layer model or calling
convention comes after.

| # | Sprint | Tickets | Why together |
| --- | --- | --- | --- |
| 1 | `pattern-elements` | `T-044`, `T-014`, `T-048` | what a pattern and a slot can express — `_alt`, places, where a slot ends; one bug surface (`build.ml`, lockstep, ADR 0093) |
| 2 | `lexical-rules` | `T-058`, `T-060`, `T-063`, `T-059` | the level below the token: lexical rules replace the chunker, `_lead` goes, groups become sugar (ADR 0129–0131); `T-060` is the same chunking question in `define` |
| 3 | `grammar-values` | `T-045`, `T-043`, `T-062`, `T-057` | reading a section under another language — grammar as a value, `_parse`, the unit role, strings and comments as lexical rules; whether grammars are values and what `_quote` is for are kernel questions |
| 4 | `minimal-kernel` | `T-017`, `T-066`, `T-067`, `T-068`, `T-036` | the kernel decision; errors as values / `_try` and non-local exit are one question; picks `T-037` or `T-038`, the other closes |
| 5 | `kernel-*` | `T-037` *or* `T-038` | the build, likely several sprints, cut by `T-036` |
| 6 | `base-layer` | `T-053`, `T-042` | language-neutral layer on the new kernel; the warning channel lands with its error layer |
| 7 | `lambdas-types` | `T-050`, `T-061` | values that carry behaviour and user types — both hang on the calling convention |
| 8 | `libraries` | `T-055` | ProScript libraries on top of base layer and lambdas |
| 9 | `surface-completion` | `T-049` | the ProScript surface last, once everything it covers exists |

## Draft

- [`T-055`](T-055-proscript-libraries.md) ProScript libraries (Math, Collections, String) — Library functions like `until` become ordinary functions in importable ProScript libraries instead of fixed rules, deliberately apart from the base layer · feature · low · M · depends on `T-053`, `T-050`
- [`T-061`](T-061-configurable-type-system.md) A configurable type system: types, objects, structs — A program cannot declare its own types; decide how it defines types, objects and real structs, and how they meet `_typeof`, slot sorts, `==` and `_print` · decision · medium · L · depends on `T-036`, `T-050`
- [`T-053`](T-053-base-layer.md) A base layer below ProScript — Control helpers, Set/Map, named rulesets, modules and a comment builder, loaded before any language and surviving its unload · feature · low · L · depends on `T-036`
- [`T-037`](T-037-four-layer-model.md) Four-layer model — Implement the minimal kernel with four layers — an OCaml kernel of `_store`/`_exec`/`_raw`, a native primitive library bound in the dict (literal builders included), the `core.prs` bootstrap, and programs; layers 1–3 ship, layer 4 is user code · feature · low · L · depends on `T-036`
- [`T-038`](T-038-three-layer-model.md) Three-layer model — Implement the minimal kernel with three layers — `_macro` stays syntax beside `_store`/`_exec`/`_raw`, the kernel carries a closed list of δ-rules as dict defaults, and everything else moves into `core.prs`; layers 1–2 ship, layer 3 is user code · feature · low · L · depends on `T-036`

## Backlog

- [`T-069`](T-069-namespace-lookup-cost.md) Key resolution rehashes the key for every namespace — Every key access probes each namespace of the env with its own hash of the key and then hashes again to read; a spike without the rehash ran 27–30 % faster · refactor · medium · S
- [`T-070`](T-070-rule-lifetime.md) Does a rule activated inside a function end with it? — `_activate` is global and permanent, so a `define` nested in a function leaks its rule and adds a shadowing copy on every call; decide whether an activation made inside a scope ends with it · decision · medium · M
- [`T-072`](T-072-targets-are-places.md) An effect op's target is whatever evaluates to a place — `_store`, `_del`, `_local`, `_read`, `_setnth` and `_cap` read their target off the shape of the operand node; make the target an evaluated place, so an op needs only values · refactor · medium · M
- [`T-071`](T-071-proscript-hot-paths.md) ProScript's hot paths on `_if` and `_sign` — A numeric `a + b` costs 88 macro activations, `a == b` 379, an `if` 19 and a range element ~200, because type dispatch and branching ride one-shot loops; rewrite those paths once the kernel has `_if` and `_sign` · refactor · medium · M · depends on `T-037` or `T-038`
- [`T-073`](T-073-macro-body-slices.md) A macro body is a token array; `NBuild` holds the bare slice — A deferred or body slot wraps its slice in synthetic `_macro … _end` tokens that `make_macro` strips again, and a body is stored as a list every consumer converts to an array; hold the bare slice as an array throughout · refactor · low · M
- [`T-074`](T-074-one-slot-builder.md) One path builds a slot — A slot value is built four ways (seven `_bind*` words, the `_collect` prefix, `_bindin`, the wordless `Mkslot`); make `_collect` an op on a slot value so the parser's lookahead cases go · refactor · low · M
- [`T-075`](T-075-opcode-classes.md) Opcode classes as types, one op table — The flat `opcode` type forces four functions to list ~40 foreign opcodes as "not an X opcode" and ~25 arity errors that cannot occur; split it by op class and keep keyword, opcode and arity in one table · refactor · low · M · depends on `T-036`
- [`T-050`](T-050-lambdas.md) Lambdas: functions as values — A function can only exist as a rule (ADR 0106); add a value form with parameters (`{ X Y -> X + Y }`) and an explicit way to apply it, so code can be passed, returned and called · feature · medium · L · depends on `T-032`
- [`T-049`](T-049-proscript-surface-completion.md) ProScript covers every core instruction — Still missing: flexible `for` (`of`, bare count) and `switch` · feature · medium · L
- [`T-042`](T-042-shadowing-warning.md) Should shadowing a rule warn? — A younger rule silently shadows every older rule of its shape or that it conflicts with (ADR 0093); a warning needs a diagnostic channel the interpreter does not have · decision · low · S
