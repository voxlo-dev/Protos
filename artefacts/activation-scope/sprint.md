# Sprint — activation-scope

Date: 2026-10-14 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**An activation gets a namespace of its own, and functions follow from it.** Every key a body
writes lives in the one global dict today, so an inner activation clobbers the outer one. On
`main` this means nested `while` silently runs once, nested `for` dies, and a recursive macro
computes 16 for 5!. ProScript's workarounds (`RUNIF`, `TEMP`, `for` built on `_whilenot0`, a
table of allowed nestings) all come from this one cause. The sprint decides the engine in the
core (`T-030`), then the surface on top of it (`T-031`), then harvests functions with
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

What shall change: §1.1 and §5.4 get rewritten by `T-030`'s answer. Frames carry bindings, and
konzept states which keys are local, which activation owns them, and how a name resolves.
`docs/proscript.md`'s nesting table goes once the nestings work.

## Decisions

none yet. `T-030` and `T-031` are open `decision` tickets; their specs settle them.

---

## Board

### Tickets

- [`T-030`](../../backlog/T-030-activation-namespace.md) A rule activation has no namespace of its own — Every key a rule body writes — its slots and its scratch keys alike — lives in the one global dict, so an inner activation clobbers the outer one; nested `while` silently runs once, nested `for` dies, and a recursive macro computes garbage · open
- [`T-031`](../../backlog/T-031-block-as-scope.md) Is a block a scope? — Does Protos have visible scope syntax — is `{ … }` a namespace boundary, is there a declaration, or does locality stay invisible and tied to the activation alone? · open
- [`T-032`](../../backlog/T-032-functions.md) Functions: parameters and locality — The last missing ProScript feature — the return half stands since ADR 0073; parameters and locality are missing, and both fall out of the scope decision · open
