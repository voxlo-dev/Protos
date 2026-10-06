# T-033 — `_print` output is held back until the run ends

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A plain run writes `_print` output only after the program finishes, so everything printed before an error is lost, a prompt before `_input` never appears, and a long loop shows nothing
- **Category:** bug
- **Importance:** high
- **Effort:** M
- **Depends on:** none

## Why

`_print` appends to `Eval.printed`, and `bin/main.ml`'s `run_file` writes that log to stdout once
the run has returned. Three observable failures follow:

- **Output is lost on error.** `_print 1` / `_print 2` / `_add X 1` shows only
  `RunError: X: undefined key …` — the 1 and 2 never appear. Print-debugging a failing program is
  impossible, which is exactly when a user reaches for it.
- **Interactive programs hang silently.** A prompt printed before `_input` is not shown before the
  read blocks, so the user sees an empty terminal waiting for input.
- **Long runs show nothing.** A long or endless loop prints nothing until it exits, and every printed
  value stays in memory for the whole run.

Expected: a plain run writes each `_print` the moment it happens, and output produced before an
error is on screen before the error message.

## What

- A plain single-file run streams `_print` output as it happens, including the part before a
  failure.
- What depends on the ordered print log keeps working unchanged: the corpus oracle's
  `out.trace`, `--trace` mode, and the REPL's per-input echo (which today diffs the whole log on
  every input).
- The corpus stays green without re-blessing — this changes when output appears, not what it is.

## Links

Found in the 2026-10-06 whole-project review. `bin/main.ml` (`run_file`, the REPL's `show`),
`lib/eval.ml` (`Print`, `printed`), `lib/oracle.ml` (`dump_trace`).
