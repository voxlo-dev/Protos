# T-095 — Concatenating two sequences natively

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** coreutils' `_cat` joins two sequences element by element in Protos, and every `_print` pays for it; make concatenation native — a new `__CAT__`, or `__APPEND__` taking a second sequence
- **Category:** refactor
- **Importance:** medium
- **Effort:** S
- **Depends on:** `T-092`

## Why

Since `T-092` (ADR 0181) coreutils formats and prints in Protos, and its `_cat` is an `_each` loop
that appends one element per activation. It sits on the hot path: `_string`, `_join`, `_dump`, the
ruleset keys and every list a program prints run through it. ADR 0156 makes an op native when Protos
code would sit on a hot path; `T-092` held this back as a δ-set change to measure first.

## What

- Measured first: what `_cat` costs in a print-heavy program and in the bubblesort figure.
- Then one of the two: a native `__CAT__` (with a kernel word), or `_append A B` also concatenating
  when B is a sequence of A's kind. The second takes no new word but makes `_append` of a list onto
  a list ambiguous (element or concatenation), so it is a real choice.
- coreutils' `_cat` sits on the native, unchanged for its callers.

## Links

ADR 0156, 0169, 0181. `kernel/coreutils.prs` (`_cat`), `lib/native.ml` (`op_append`).
