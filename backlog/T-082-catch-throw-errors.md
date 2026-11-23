# T-082 — `_catch`/`_throw` and kernel errors as values

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Non-local exit is one dynamic mechanism (ADR 0154): ship `_catch T M` / `_throw T V` with tags as values, throw kernel errors as `[KIND, MESSAGE, WHERE]` to the dict default `ERROR`, and print an uncaught one with a fallback printer
- **Category:** feature
- **Importance:** high
- **Effort:** M
- **Depends on:** none

## Why

ADR 0154 settled non-local exit, but nothing of it is built. Kernel errors are OCaml exceptions
carrying strings (`Located`, the `" (line "` substring scan in `has_line`, the appended "parsed
here" note, kernel review R7), so a program can neither catch nor inspect one. The purpose splits
(`T-083`) need the channel: `_parse` failure is to throw instead of returning its input.

## What

- `_catch T M` runs M and yields the thrown value when a `_throw T V` with the same tag
  unwinds to it; a throw pops the frames it leaves.
- Kernel errors are thrown to `ERROR` as `[KIND, MESSAGE, WHERE]`; WHERE still names the user's
  line, also for an error raised inside a rule body.
- An uncaught throw prints through a fallback printer; the corpus `out.err` cases keep their
  meaning, with every changed case reviewed.
- `return`/`break`/`try` in ProScript move onto fresh per-activation tags where today's mechanism
  allows it, or the spec records why they wait for `T-038`.

## Links

ADR 0032, 0154. `artefacts/minimal-kernel/kernel-review.md` §6 R7. Split from `T-038`.
