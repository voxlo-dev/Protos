# T-050 — Lambdas: functions as values

- **Summary:** A function can only exist as a rule (ADR 0106); add a value form with parameters (`{ X Y -> X + Y }`) and an explicit way to apply it, so code can be passed, returned and called
- **Category:** feature
- **Importance:** medium
- **Effort:** L
- **Depends on:** `T-032`

## Why

After `T-032` a function is a rule: it can be called but not passed. Higher-order code (`map`,
`filter`, callbacks) needs a function as a value. Protos parses a unit before it evaluates it,
and the grammar is what gives a call its arity. A value has no arity at parse time, so
`f 3 2` cannot parse when `f` is a parameter holding a lambda. Applying a lambda therefore needs
an explicit form with a delimited argument list.

There is a second limit. A lambda that leaves the activation it was made in still refers to that
namespace (ADR 0104, accepted limit). Closures that outlive their activation have to be settled
here or ruled out.

## What

- A lambda literal with parameters. The direction is a parameter list inside the block
  (`{ X Y -> X + Y }`, `{ -> … }` for none), so `{` stays the one block head.
- An explicit application form, e.g. `( F ) 3 2` or `apply F to 3 2`. The spec picks one.
- A decision on capture: a lambda keeps the activation it was made in alive, or it may only see
  what it takes as parameters.

**Acceptance:** a `map` written in ProScript applies a lambda to every element of a list, and a
function can return a lambda that is applied afterwards. If capture is ruled out, the spec says
so.

## Links

ADR 0104 (site accepted limit), ADR 0106 (lambdas deferred). Related: `T-032`, `T-017`.
