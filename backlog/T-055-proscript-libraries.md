# T-055 — ProScript libraries (Math, Collections, String, Set/Map)

- **Summary:** ProScript bakes things like `until` into the language as fixed rules; a library layer of ordinary functions — Math, Collections (`until` lives here), String — keeps the language small and lets a program import only what it uses
- **Category:** feature
- **Importance:** low
- **Effort:** M
- **Depends on:** `T-053`, `T-050`

## Why

`proscript.prs` mixes two kinds of code: the **language** (assignment, operators, `if`/`while`,
blocks, `define`) and **library** code that only computes from its arguments — `until` /
`until … step` (`UNTIL_M`, `UNTIL_STEP_M`) is the first example. As a fixed rule, a library
function costs grammar on every load, takes a head away from every program, and cannot be left out.
With `define` building functions on blocks, a library function needs no rule of its own.

This is deliberately **not** the base layer (`T-053`): the base layer is language-neutral
infrastructure below every language; these libraries are ProScript code, written in ProScript, for
ProScript programs.

## What

- A small set of ProScript libraries, each its own file a program `import`s:
  - **Math** — e.g. `abs`, `min`/`max`, `pow`, integer helpers.
  - **Collections** — ranges (`until`, `until … step`), and with lambdas `map`/`filter`/`reduce`.
  - **String** — e.g. split, join, find, case.
  - **Set and Map** — hash-based, not linear lists; moved here from `T-053` (ADR 0180). Their
    representation may need user types (`T-061`).
- `until` moves out of `proscript.prs` into Collections, keeping its semantics and the zero-step
  error; the corpus cases using it import the library.
- The split rule between language and library is written down: what stays in `proscript.prs`, what
  is a library.

The libraries sit in the programs layer of ADR 0161: no leading `_` in their names, imports only
downward (ProScript, coreutils).

Open: the exact function list per library, the call syntax a library function gets (`run …` or its
own head), and whether a library may install rules at all.

## Links

`examples/proscript.prs` (`until`, `until … step`), `docs/product/reference/4-proscript.md`. Related: `T-053`, `T-061`
(coreutils, module manager), `T-050` (lambdas for `map`/`filter`), `T-049` (ProScript surface).
