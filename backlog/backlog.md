# Backlog — Protos

Ticket index · template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

**Next ticket: `T-046`**

**Ticket ID = old backlog item number.** `T-009` is what the ADRs and the frozen `artefacts/`
call "BACKLOG 9". Those documents are append-only and were not rewritten, so the mapping is
1:1 by construction and stays that way. `T-016`/`T-017` come from the old "Also open, tracked
elsewhere" section.

## Draft

- [`T-017`](T-017-non-local-exit.md) Non-local exit has no replacement — `return`/`break` across frame boundaries went away with the labels; the one-shot-loop idiom covers it at the cost of readability · decision · low
- [`T-036`](T-036-minimal-kernel.md) A minimal kernel: two instructions, a quote, and primitives as dict values — Shrink the interpreter's fixed language to `_store`/`_exec` plus quotation, move every other core op into dict-bound primitives and everything with a policy into Protos code — and decide which layer model carries it: four layers (`T-037`) or three (`T-038`) · decision · low · L · depends on `T-030`, `T-034`
- [`T-037`](T-037-four-layer-model.md) Four-layer model — Implement the minimal kernel with four layers — an OCaml kernel of `_store`/`_exec`/`_raw`, a native primitive library bound in the dict (literal builders included), the `core.prs` bootstrap, and programs; layers 1–3 ship, layer 4 is user code · feature · low · L · depends on `T-036`
- [`T-038`](T-038-three-layer-model.md) Three-layer model — Implement the minimal kernel with three layers — `_macro` stays syntax beside `_store`/`_exec`/`_raw`, the kernel carries a closed list of δ-rules as dict defaults, and everything else moves into `core.prs`; layers 1–2 ship, layer 3 is user code · feature · low · L · depends on `T-036`
- [`T-039`](T-039-numbers-as-grammar.md) Numbers as grammar — The tokenizer still decides what a number is; it could emit only words, with a nud rule in `core.prs` recognising numbers — then even the number grammar is written in Protos · decision · low · M · depends on `T-036`
- [`T-043`](T-043-unit-rule-role.md) A rule role that owns a whole unit — A third role beside nud/led, tried at the start of every unit, so a headless pattern can receive a whole line as one list — deferred by ADR 0094 until a program needs it · feature · low · M

## Backlog

- [`T-044`](T-044-alt-pattern-element.md) An alternative inside a pattern — A pattern has no choice element; alternation exists only between whole rules, so `{ a | b }` cannot be written exactly — decide whether patterns get an `_alt … _end` · decision · medium · M
- [`T-045`](T-045-grammar-scoped-slot.md) A slot parsed under another grammar — A sub-language can only be scoped by `_quote` + `_exec` + shadowing today — decide whether a slot can name the grammar its contents parse under (`_bindin G X`) · decision · medium · L
- [`T-004`](T-004-macro-bodies-parse-live.md) Macro bodies parse live — A macro body is parsed whole at first activation under a frozen `cap`; making it live means dropping both the freeze and the unconditional cache · feature · low · L
- [`T-005`](T-005-collapse-body-record.md) Collapse the `body` record — `type body = { units : node array }` is a one-field record; collapsing it to the bare array is trivial and must wait for `T-004` · chore · low · XS · depends on `T-004`
- [`T-006`](T-006-unpack-unpackmacro.md) `_unpack` / `_unpackmacro` — `_unpackmacro <key>` turns a token sequence into a macro value (nearly free); `_unpack <key>` feeds one back into the parser at runtime (risky, own ADR) · feature · medium · S + L
- [`T-013`](T-013-corpus-proscript-path.md) The corpus runner's wired ProScript path — `bin/main.ml` holds `proscript_path = "examples/proscript.prs"` as a constant — the last place where one program is privileged · chore · low · S
- [`T-014`](T-014-list-setter-syntax.md) What may be an lvalue? — Every writer binds a bare key, so a writer cannot compose with an accessor — `a [ i ] = v` exists only as its own overload, `a [ i ] ++` would need another, `m [ i ] [ j ] = v` cannot be written; decide whether a slot can bind a *place* (key plus path) · decision · medium · M · depends on `T-030`
- [`T-030`](T-030-activation-namespace.md) A rule activation has no namespace of its own — A rule's slots bind under their NT names in the one global dict, so every inner activation clobbers the outer one — nested `while` is broken today, and so are recursive macros · decision · high · M
- [`T-031`](T-031-block-as-scope.md) Is a block a scope? — Does Protos have visible scope syntax — is `{ … }` a namespace boundary, is there a declaration, or does locality stay invisible and tied to the activation alone? · decision · medium · M · depends on `T-030`
- [`T-032`](T-032-functions.md) Functions: parameters and locality — The last missing ProScript feature — the return half stands since ADR 0073; parameters and locality are missing, and both fall out of the scope decision · feature · high · L · depends on `T-030`
- [`T-042`](T-042-shadowing-warning.md) Should shadowing a rule warn? — A younger rule silently shadows every older rule of its shape or that it conflicts with (ADR 0093); a warning needs a diagnostic channel the interpreter does not have · decision · low · S
