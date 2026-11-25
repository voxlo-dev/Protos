# T-092 — coreutils tools: formatting, REPL, corpus runner, dumps

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** The tools ADR 0156 moved out of OCaml get their home in coreutils: value formatting (what `_print` streams, dispatching on `_typeof`), the REPL, the corpus runner with `--bless`, and dict dumps, over two new natives `__KEYS__` and `__STR__`
- **Category:** feature
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-053`

## Why

ADR 0156 decided that formatting, the REPL and the corpus runner are Protos code, not
interpreter code, but they still have no layer to live in that is not a language. coreutils
(`T-053`) is that layer; these tools are its consumers rather than its foundation, so they come
once the ruleset and module managers stand.

## What

- **Value formatting:** what `_print` streams, dispatching on `_typeof`, written in kernel-layer
  code.
- **REPL** and **corpus runner** (including `--bless`) as coreutils modules; the binary's role
  in starting them stays as small as the module manager allows.
- **Dumps:** the dict listing the corpus `out.dict` files pin.
- **Natives:** `__KEYS__` (the dict's keys, for dumps) and `__STR__` (a value as text through
  the fallback printer, for formatting); moved here from `T-084` (ADR 0169).

Done when the corpus runs through the coreutils runner with unchanged `out.*` files, unless a
change is reviewed case by case.

## Links

ADR 0156, 0169. `T-053`, `corpus/`, `docs/dev.md` (`--bless`).
