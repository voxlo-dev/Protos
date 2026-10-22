# Backlog — Protos

Ticket index · template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

**Next ticket: `T-057`**

**Ticket ID = old backlog item number.** `T-009` is what the ADRs and the frozen `artefacts/`
call "BACKLOG 9". Those documents are append-only and were not rewritten, so the mapping is
1:1 by construction and stays that way. `T-016`/`T-017` come from the old "Also open, tracked
elsewhere" section.

## Draft

- [`T-053`](T-053-base-layer.md) A base layer below ProScript — Control helpers, Set/Map, named rulesets, modules and a comment builder, loaded before any language and surviving its unload · feature · low · L · depends on `T-036`
- [`T-054`](T-054-for-leaks-loop-variable.md) `for` leaks its loop variable — Without a prior `local X`, the loop variable is written to the global dict and outlives the loop · bug · medium · S
- [`T-055`](T-055-until-as-function.md) `until` as a function — `a until b` is a hand-written rule; rewrite it with `define` now that functions are ordinary blocks · feature · low · S
- [`T-017`](T-017-non-local-exit.md) Non-local exit has no replacement — `return`/`break` across frame boundaries went away with the labels; the one-shot-loop idiom covers it at the cost of readability · decision · low
- [`T-036`](T-036-minimal-kernel.md) A minimal kernel: two instructions, a quote, and primitives as dict values — Shrink the interpreter's fixed language to `_store`/`_exec` plus quotation, move every other core op into dict-bound primitives and everything with a policy into Protos code — and decide which layer model carries it: four layers (`T-037`) or three (`T-038`) · decision · low · L · depends on `T-030`, `T-034`
- [`T-037`](T-037-four-layer-model.md) Four-layer model — Implement the minimal kernel with four layers — an OCaml kernel of `_store`/`_exec`/`_raw`, a native primitive library bound in the dict (literal builders included), the `core.prs` bootstrap, and programs; layers 1–3 ship, layer 4 is user code · feature · low · L · depends on `T-036`
- [`T-038`](T-038-three-layer-model.md) Three-layer model — Implement the minimal kernel with three layers — `_macro` stays syntax beside `_store`/`_exec`/`_raw`, the kernel carries a closed list of δ-rules as dict defaults, and everything else moves into `core.prs`; layers 1–2 ship, layer 3 is user code · feature · low · L · depends on `T-036`
- [`T-039`](T-039-numbers-as-grammar.md) Numbers as grammar — The tokenizer still decides what a number is; it could emit only words, with a nud rule in `core.prs` recognising numbers — then even the number grammar is written in Protos · decision · low · M · depends on `T-036`
- [`T-043`](T-043-unit-rule-role.md) A rule role that owns a whole unit — A third role beside nud/led, tried at the start of every unit, so a headless pattern can receive a whole line as one list — deferred by ADR 0094 until a program needs it · feature · low · M

## Backlog

- [`T-056`](T-056-token-groups.md) Token groups: chunking becomes grammar — `_tokengroup`/`_tokensingle` declare character groups whose boundaries split tokens, as rule values withdrawn by `_unrule`; settles `T-039` as keep · decision · medium · L
- [`T-050`](T-050-lambdas.md) Lambdas: functions as values — A function can only exist as a rule (ADR 0106); add a value form with parameters (`{ X Y -> X + Y }`) and an explicit way to apply it, so code can be passed, returned and called · feature · medium · L · depends on `T-032`
- [`T-049`](T-049-proscript-surface-completion.md) ProScript covers every core instruction — Still missing: flexible `for` (`of`, bare count) and `switch` · feature · medium · L
- [`T-048`](T-048-slot-before-led-terminal.md) A slot cannot end at a terminal that is also a led — A slot followed by a pattern terminal parses at `loosest`, so a terminal that is also a led (`=`) is swallowed; `local x = v` declares before it evaluates · bug · medium · M
- [`T-044`](T-044-alt-pattern-element.md) An alternative inside a pattern — A pattern has no choice element; alternation exists only between whole rules, so `{ a | b }` cannot be written exactly — decide whether patterns get an `_alt … _end` · decision · medium · M
- [`T-045`](T-045-grammar-scoped-slot.md) A slot parsed under another grammar — A sub-language can only be scoped by `_quote` + `_exec` + shadowing today — decide whether a slot can name the grammar its contents parse under (`_bindin G X`) · decision · medium · L
- [`T-006`](T-006-unpack-unpackmacro.md) `_unpack` / `_unpackmacro` — `_unpackmacro <key>` turns a token sequence into a macro value (nearly free); `_unpack <key>` feeds one back into the parser at runtime (risky, own ADR) · feature · medium · S + L
- [`T-014`](T-014-list-setter-syntax.md) What may be an lvalue? — Every writer binds a bare key, so a writer cannot compose with an accessor — `a [ i ] = v` exists only as its own overload, `a [ i ] ++` would need another, `m [ i ] [ j ] = v` cannot be written; decide whether a slot can bind a *place* (key plus path) · decision · medium · M · depends on `T-030`
- [`T-042`](T-042-shadowing-warning.md) Should shadowing a rule warn? — A younger rule silently shadows every older rule of its shape or that it conflicts with (ADR 0093); a warning needs a diagnostic channel the interpreter does not have · decision · low · S
