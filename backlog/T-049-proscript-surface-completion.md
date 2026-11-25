# T-049 — ProScript covers every core instruction

- **Summary:** A ProScript program still has to drop to raw `_`-instructions for some loop shapes; the efficient `proscript.prs` gets the missing forms — flexible `for` (`of`, bare count) and `switch` — while the demo stays as it is (ADR 0179)
- **Category:** feature
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-071`

## Why

ProScript is meant to be the surface a program is written in, but a few loop shapes still have
no ProScript form: a counted loop needs `0 until n` spelled out, and anything other than "every
element in order" goes back to `while` with a hand-kept counter.

## What

`input`, `readfile`/`writefile … to`, `delete`, `+=` and its siblings, `toint`/`tofloat`/`tochar`,
`typeof` and `until … step` exist. What is left, as rules in the efficient `proscript.prs` only
(`proscript-demo.prs` keeps its smaller surface), with no core changes:

- **More flexible `for`:**
  - `for … of …` as a second iteration form beside `for … in …`; the spec settles what it
    means compared to `in` (index vs. element).
  - `for i in n` without `until`: a number as the sequence counts `0 … n-1`.
- **`switch`** — a multi-way branch on one value, with a default case.

Done when each form has a corpus case and is specified in `docs/konzept.md` §9.

## Links

`examples/proscript.prs`, `T-071`. Related: `T-048` (a key slot before a terminal: check that
`x += v` parses), `T-014` (`a [ i ] += v` needs a writable place, out of scope here).
