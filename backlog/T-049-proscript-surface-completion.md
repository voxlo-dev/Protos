# T-049 — ProScript covers every core instruction

- **Summary:** A ProScript program still has to drop to raw `_`-instructions for input, type conversion and some loop shapes; still missing: `+=`-style compound assignment, more flexible `for` forms and `switch`
- **Category:** feature
- **Importance:** medium
- **Effort:** L
- **Depends on:** none

## Why

ProScript is meant to be the surface a program is written in, but a few things still have no
ProScript form, so a program has to fall back to raw core instructions (`_input`, `_int`,
`_float`, `_char`) or awkward loop forms. The loops are the most noticeable gap: a counted loop
needs `0 until n` spelled out, there is no step, and anything other than "every element in
order" goes back to `while` with a hand-kept counter.

## What

`input`, `readfile`/`writefile … to`, `delete`, `toint`/`tofloat`/`tochar`, `typeof` and
`until … step` are in `examples/proscript.prs` and documented in `docs/proscript.md`. What is left,
again as ProScript rules with no core changes:

- **Compound assignment** — `+=`, and the same form for the other arithmetic operators where it
  is cheap (`-=`, `*=`, `/=`, `%=`).
- **More flexible `for`:**
  - `for … of …` as a second iteration form beside `for … in …`. The spec settles what it
    means compared to `in` (index vs. element).
  - `for i in n` without `until`: a number as the sequence counts `0 … n-1`.
- **`switch`** — a multi-way branch on one value, with a default case.

Done when each form has a corpus case and is documented in `docs/proscript.md`.

## Links

`examples/proscript.prs`, `docs/proscript.md`. Related: `T-048` (a key slot before a terminal:
check that `x += v` parses), `T-014` (`a [ i ] += v` needs a writable place, out of scope here).
