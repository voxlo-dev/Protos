# T-098 — The benchmark as a group of the Protos test framework

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `bench/bench.py` runs frozen copies of the example algorithms from Python; make the benchmark a group of `T-094`'s test framework that times the real examples and checks their results, so measuring is one command beside the tests
- **Category:** feature
- **Importance:** low
- **Effort:** S
- **Depends on:** `T-094`

## Why

The recorded bubblesort baseline was not reproducible and the committed script was broken once
already; a second harness in Python, on copies of the examples, drifts from the code it measures. The
suite's total runtime is no benchmark — it mixes many tiny tests and is dominated by interpreter
start-up, so a hot-path regression drowns in it.

## What

- A bench group, run on request (not part of the `dune test` gate), that times the examples on fixed
  inputs, checks each result and prints a table comparable across runs.
- Whatever clock it needs from the kernel.
- `bench/bench.py` goes once the group reproduces its cases; `docs/dev.md` names the one command.

## Links

`T-094`, `T-077` (shaped against this measurement), `bench/bench.py`.
