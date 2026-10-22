# T-053 — `examples/base.prs` no longer loads

- **Summary:** `examples/base.prs` fails with `trailing token "="` on line 23 (`RULESET_M = _macro`), from before sprint `live-bodies`; repair it or retire the example
- **Category:** bug
- **Importance:** low
- **Effort:** S
- **Depends on:** —

## Why

`base.prs` uses a bare `KEY = …` assignment before any rule provides `=`, so the file stops at its
first such line. The corpus does not cover it, so the failure went unnoticed.

## What

- Decide whether `base.prs` is still a meaningful example. If it is, make it load and add a corpus
  case; if it is not, remove it.

## Links

—
