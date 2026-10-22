# T-054 — `for` leaks its loop variable

- **Summary:** `for X in … do` writes `X` into whatever frame holds it, the global dict when nothing declared it, so the loop variable outlives the loop unless the caller declares it `local` first
- **Category:** bug
- **Importance:** medium
- **Effort:** S
- **Depends on:** —

## Why

`FOR_M` stores each element with `_store _get _NAME _ELEM`, which writes through to the nearest
binding of the named key. Without a prior `local X`, that is the global dict. Callers work around it
by hand (`PLUS_M` declares `local ITEM = NIL`), and forgetting it clobbers a global silently.

## What

- Decide whether `for` scopes its loop variable to the loop, and if so, make `FOR_M` bind it
  locally; drop the `local … = NIL` workarounds in ProScript and the examples.

## Links

- `examples/proscript.prs` — `FOR_M`, `PLUS_M`
