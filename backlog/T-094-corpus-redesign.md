# T-094 — A new corpus, designed from scratch

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** The acceptance corpus grew case by case since the v2 migration and its runner is OCaml; redesign it from the ground up — what a case pins, how cases are organised and how the runner and `--bless` work as coreutils code (ADR 0156)
- **Category:** feature
- **Importance:** medium
- **Effort:** XL
- **Depends on:** `T-092`

## Why

The corpus (156 cases) started as the v2 prototype's suite and grew one case per change, pinning
output in `out.*` files whose shape follows the OCaml runner (`out.dict` dumps print slots via
the Oracle). ADR 0156 moves the runner out of OCaml, and the language has changed underneath it
more than once (kernel build, `__bootstrap__`, coreutils, the ProScript split). Porting the old
runner into coreutils would carry that history along; the user wants the corpus rethought
instead.

## What

To be shaped before it is pulled:

- What a case pins (output, dict state, errors, warnings) and in which form.
- How cases are organised — by layer (kernel, coreutils, notations, ProScript, demo) or otherwise.
- The runner and `--bless` written in coreutils, over the formatting and dumps of `T-092`.
- How the existing 156 cases migrate, or which are dropped.
- Whether a dump keeps hiding every `__` key (since `T-093`: the prelude keeps coreutils' text in `__COREUTILS__`), or shows what a program writes there.
- Whether coreutils keeps reaching the kernel's printer, renderer and key list under private aliases (`_CU_EMIT`, `_CU_STR`, `_CU_KEYS`) beside the `_print`/`_string`/`_keys` that shadow them, once the runner writes its output in coreutils (with `T-061` if per-type `_string` hooks change the picture).
- Whether coreutils keeps reaching the kernel's printer, renderer and key list under private aliases (`_CU_EMIT`, `_CU_STR`, `_CU_KEYS`) beside the `_print`/`_string`/`_keys` that shadow them, now that the REPL and the runner write output in coreutils.

## Links

ADR 0156. `T-092` (formatting, dumps), `corpus/`, `docs/dev.md` (`--bless`).
