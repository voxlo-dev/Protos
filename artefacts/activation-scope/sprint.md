# Sprint — activation-scope

Date: 2026-10-14 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**An activation gets a namespace of its own, and functions follow from it.** Every key a body
writes lives in the one global dict today, so an inner activation clobbers the outer one. On
`main` this means nested `while` silently runs once, nested `for` dies, and a recursive macro
computes 16 for 5!. ProScript's workarounds (`RUNIF`, `TEMP`, `for` built on `_whilenot0`, a
table of allowed nestings) all come from this one cause. The sprint builds the namespace model in the
core (`T-030`), then ProScript's blocks and `local` on top of it (`T-031`), then functions with
parameters and recursion (`T-032`).

**Acceptance signal:** the three probes (nested `while`, nested `for`, recursive factorial
without a rescue key) are corpus cases and green. A recursive ProScript function terminates
without shared global state. `corpus/recursion` is rewritten for the new semantics.

## Non-goals

- **Lvalues/places** (`T-014`). It stays in the backlog; this sprint only fixes which
  namespace a key resolves in.
- **Non-local exit** (`T-017`). A function returns the value of its last unit (ADR 0073/0087),
  with no `return`.
- **The minimal kernel** (`T-036`–`T-039`). Whatever the namespace becomes, it is built on the
  current core.
- **ProScript features beyond functions.** ProScript changes only to use the mechanism and to
  drop the workarounds it makes unnecessary.

## Behaviour context

No `behaviour.md`; `konzept.md` is the slice. What holds today:

- §1.1: the dict is the only program state. A frame holds only body identity and the result
  register, carries **no local variables**, and is not addressable.
- §5.4: slot keys are global scratch under the post-order discipline (§4.2). There is no
  hygiene, and a recursive macro must rescue its state itself.
- §4.2 / ADR 0090: a bind step reads every operand before it writes any slot.
- §5.1: a macro captures the grammar at its definition site (`cap`), not bindings.
- §9: every corpus case dumps the global dict (`out.dict`); `out.trace` is the gate.

What shall change (ADR 0101–0103): a frame carries bindings. §1.1 and §5.4 describe activation
namespaces, `_scope`/`_local`, innermost-out resolution and call-site code.
`docs/proscript.md`'s nesting table goes once the nestings work.

## Decisions

- [0101](sprint-decisions.md) A rule activation holds its slots in its own namespace; `_scope … _end` + `_local` declare; reads and writes resolve innermost-out to the dict; code bound through a slot runs at its call site
- [0102](sprint-decisions.md) Every ProScript `{ … }` is a scope; `local x = v` declares, an undeclared write goes outward
- [0103](sprint-decisions.md) A function is a rule: call syntax is its pattern, parameters are its slots; the definer parses the body after installing the rule
- [0104](sprint-decisions.md) A slot-bound macro keeps its first site; `_store`/`_local`/`_rule` forget it
- [0105](sprint-decisions.md) `_scope M` yields a scoped copy of a macro; each activation opens a fresh scope
- [0106](sprint-decisions.md) ProScript stays keyword-led; a function is a mixfix `define <pattern> = <body>`, every call goes through `run`
- [0107](sprint-decisions.md) `_quote` nests when its delimiters differ and its closer is not the line end

---

## Board

### Tickets

- [`T-030`](../../backlog/T-030-activation-namespace.md) Activation namespaces in the core — Build ADR 0101 in the core — a rule activation holds its slots in its own namespace, `_scope … _end` + `_local` declare, reads and writes resolve innermost-out to the dict, and code bound through a slot runs at its call site · [spec](spec_activation-namespaces.md) · to test
- [`T-031`](../../backlog/T-031-block-as-scope.md) ProScript blocks are scopes, `local` declares — Build ADR 0102 in ProScript — `{ … }` runs its body in `_scope`, a `local x = v` rule declares, ProScript's own rules keep their scratch in `local` and drop the clobbering workarounds · [spec](spec_activation-namespaces.md) · to test
- [`T-032`](../../backlog/T-032-functions.md) Functions as rules — Build ADR 0103/0106 in ProScript — `define <mixfix pattern> = <body>` installs a `run`-headed rule whose slots are the parameters; the body is parsed after the rule exists, so a function can call itself · [spec](spec_functions.md) · to test
