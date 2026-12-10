# T-114 — `S[I]` binds looser than a call

- **Summary:** ProScript's call `F(…)` is a led at 96, tighter than every keyword form, but `S[I]` stays at 92 below `run` (95), so `run f to xs[0]` indexes the call's result while `run f to g(1)` calls inside the slot; give indexing the call's precedence
- **Category:** ux
- **Importance:** low
- **Effort:** S
- **Depends on:** `T-050`

## Why

In the last slot of a `define` call, `run pair 1 to k[0]` reads as `(run pair 1 to k)[0]` today, while
`run pair 1 to f(1)` passes `f(1)`. Two postfix forms that look alike bind differently; a program
needs brackets for one and not for the other.

## What

`S[I]` binds like `F(…)`, so both postfix forms fit any slot; the precedence table in
`docs/behaviour/proscript.md` shows them together, and existing programs keep their meaning.
