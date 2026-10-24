# Backlog — Protos

Ticket index · template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

**Next ticket: `T-062`**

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
| 2 | `lexical-rules` | `T-058`, `T-057`, `T-059`, `T-060` | the level below the token; `T-058` also decides whether `_lead` and the token groups stay, and `T-057` with it; `T-060` is the same chunking question in `define` |
| 3 | `grammar-values` | `T-045`, `T-043` | reading a section under another language — grammar as a value, `_parse`, the unit role; whether grammars are values is a kernel question |
| 4 | `minimal-kernel` | `T-036`, `T-017` | the kernel decision; errors as values / `_try` and non-local exit are one question; picks `T-037` or `T-038`, the other closes |
| 5 | `kernel-*` | `T-037` *or* `T-038` | the build, likely several sprints, cut by `T-036` |
| 6 | `base-layer` | `T-053`, `T-042` | language-neutral layer on the new kernel; the warning channel lands with its error layer |
| 7 | `lambdas-types` | `T-050`, `T-061` | values that carry behaviour and user types — both hang on the calling convention |
| 8 | `libraries` | `T-055` | ProScript libraries on top of base layer and lambdas |
| 9 | `surface-completion` | `T-049` | the ProScript surface last, once everything it covers exists |

## Draft

- [`T-055`](T-055-proscript-libraries.md) ProScript libraries (Math, Collections, String) — Library functions like `until` become ordinary functions in importable ProScript libraries instead of fixed rules, deliberately apart from the base layer · feature · low · M · depends on `T-053`, `T-050`
- [`T-061`](T-061-configurable-type-system.md) A configurable type system: types, objects, structs — A program cannot declare its own types; decide how it defines types, objects and real structs, and how they meet `_typeof`, slot sorts, `==` and `_print` · decision · medium · L · depends on `T-036`, `T-050`
- [`T-058`](T-058-lexical-rules.md) Lexical rules: a regular grammar level below the token — Sequences, options and runs over character classes, longest match, defining a token's extent and structure as grammar; unifies token groups, the literal extent and `_lead`, and replaces `numbers.prs`'s hand-written scanner · decision · medium · L
- [`T-059`](T-059-regex-prs.md) `regex.prs`: regex notation for lexical rules — A core-only library giving lexical rules regex notation, as `ebnf.prs` does for patterns; `numbers.prs` rewritten on it · feature · low · M · depends on `T-058`
- [`T-053`](T-053-base-layer.md) A base layer below ProScript — Control helpers, Set/Map, named rulesets, modules and a comment builder, loaded before any language and surviving its unload · feature · low · L · depends on `T-036`
- [`T-017`](T-017-non-local-exit.md) Non-local exit has no replacement — `return`/`break` across frame boundaries went away with the labels; the one-shot-loop idiom covers it at the cost of readability, and errors are raised by `_exec`ing an undefined key · decision · low
- [`T-036`](T-036-minimal-kernel.md) A minimal kernel: two instructions, a quote, and primitives as dict values — Shrink the interpreter's fixed language to `_store`/`_exec` plus quotation, move every other core op into dict-bound primitives and everything with a policy into Protos code — and decide which layer model carries it: four layers (`T-037`) or three (`T-038`) · decision · low · L · depends on `T-030`, `T-034`
- [`T-037`](T-037-four-layer-model.md) Four-layer model — Implement the minimal kernel with four layers — an OCaml kernel of `_store`/`_exec`/`_raw`, a native primitive library bound in the dict (literal builders included), the `core.prs` bootstrap, and programs; layers 1–3 ship, layer 4 is user code · feature · low · L · depends on `T-036`
- [`T-038`](T-038-three-layer-model.md) Three-layer model — Implement the minimal kernel with three layers — `_macro` stays syntax beside `_store`/`_exec`/`_raw`, the kernel carries a closed list of δ-rules as dict defaults, and everything else moves into `core.prs`; layers 1–2 ship, layer 3 is user code · feature · low · L · depends on `T-036`
- [`T-043`](T-043-unit-rule-role.md) A rule role that owns a whole unit — A third role beside nud/led, tried at the start of every unit, so a headless pattern can receive a whole line as one list — deferred by ADR 0094 until a program needs it · feature · low · M

## Backlog

- [`T-060`](T-060-define-pattern-split.md) `define` splits its pattern at whitespace only — `WORDS_M` cuts a `define` pattern at whitespace, but a call is chunked under the token groups, so `define a<b = …` installs a terminal no call can spell · bug · medium · S
- [`T-057`](T-057-glued-pattern-element.md) An adjacency pattern element (`_glued`) — A pattern cannot ask whether two tokens touch; `_glued` would make `a.b`, `f(x)` vs `f (x)` or `x++` vs `x ++` distinguishable · decision · low · M
- [`T-050`](T-050-lambdas.md) Lambdas: functions as values — A function can only exist as a rule (ADR 0106); add a value form with parameters (`{ X Y -> X + Y }`) and an explicit way to apply it, so code can be passed, returned and called · feature · medium · L · depends on `T-032`
- [`T-049`](T-049-proscript-surface-completion.md) ProScript covers every core instruction — Still missing: flexible `for` (`of`, bare count) and `switch` · feature · medium · L
- [`T-048`](T-048-slot-before-led-terminal.md) A slot cannot end at a terminal that is also a led — A slot followed by a pattern terminal parses at `loosest`, so a terminal that is also a led (`=`) is swallowed; `local x = v` declares before it evaluates · bug · medium · M
- [`T-044`](T-044-alt-pattern-element.md) An alternative inside a pattern — A pattern has no choice element; alternation exists only between whole rules, so `{ a | b }` cannot be written exactly — decide whether patterns get an `_alt … _end` · decision · medium · M
- [`T-045`](T-045-grammar-scoped-slot.md) A slot parsed under another grammar — A sub-language can only be scoped by `_quote` + `_exec` + shadowing today — decide whether a slot can name the grammar its contents parse under (`_bindin G X`) · decision · medium · L
- [`T-014`](T-014-list-setter-syntax.md) What may be an lvalue? — Every writer (`=`, `+=` …, `++`/`--`, the list setter) binds a bare key, so a writer cannot compose with an accessor — `a[i] += v` needs its own overload, `m[i][j] = v` cannot be written; decide whether a slot can bind a *place* (key plus path) · decision · medium · M
- [`T-042`](T-042-shadowing-warning.md) Should shadowing a rule warn? — A younger rule silently shadows every older rule of its shape or that it conflicts with (ADR 0093); a warning needs a diagnostic channel the interpreter does not have · decision · low · S
