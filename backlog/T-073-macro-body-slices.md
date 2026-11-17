# T-073 — A macro body is a token array; `NBuild` holds the bare slice

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A deferred or body slot wraps its slice in synthetic `_macro … _end` tokens that `make_macro` strips again, and a body is stored as a list every consumer converts to an array; hold the bare slice as an array throughout
- **Category:** refactor
- **Importance:** low
- **Effort:** M
- **Depends on:** none

## Why

`Parse.defer_wrap` and `Parse.wrap_body` put `_macro` and `_end` tokens around a slice so that it
looks like an inline macro; `Build.make_macro` removes them; `Parse.guard` and `make_macro` check
that they are there. `macro.toks` is a list, built from an array and turned back into one on every
activation (`Array.of_list` in `Eval.activate`, 31 million tokens copied in one bubblesort run at
n=200). Six conversions between list and array exist for one value.

An inline macro is a token slice plus the grammar it was read under. Holding exactly that is the
code shape of the `_raw` value `T-036` discusses, whichever layer model is chosen.

## What

- `NBuild` and `macro` hold the body as a token array without wrapper tokens; `capture_build`
  strips the wrapper once, where it reads it.
- No synthetic `_macro`/`_end` tokens, no "must begin with `_macro`" checks.
- An explicit inline `_macro … _end` as the whole of a body slot still passes through as itself.
- `Eval.rechunk_rest` reuses `Parse.rechunk`.
- Behaviour unchanged; error lines of a body still point into the source.

## Links

`artefacts/minimal-kernel/kernel-review.md` (R2, R6), `T-036`, ADR 0010, 0019, 0085.
