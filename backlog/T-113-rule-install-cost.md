# T-113 — Installing a rule costs about 0.2 ms

- **Summary:** Each `_set` rule a language installs adds about 0.2 ms to its load (10 dummy rules: +2 ms on ProScript's 0.085 s), so every new ProScript form makes every program start slower; find where the install time goes and cut it
- **Category:** refactor
- **Importance:** low
- **Effort:** M
- **Depends on:** none

## Why

`T-050` added four ProScript rules and two prelude rules; the bubblesort benchmark rose 0.185 →
0.188 s at n=200, all of it load time, the sorting itself unchanged. The benchmark includes loading
ProScript, so every surface form a sprint adds shows up as a slowdown of every program. Measured on
2026-12-10 by appending ten `_set _rule 95 _pattern _word zzdummyN _end _macro 1 _end` lines.

## What

The cost of one rule install is known by part (the coreutils `_set` path, `_activate`, the
grammar's active-group recompute, propagation to frames) and the dominant part is cut, so a rule
costs a fraction of today's.

## Links

Fits `T-103` (kernel review, hot paths) or sprint 11 `compiled-bodies`.
