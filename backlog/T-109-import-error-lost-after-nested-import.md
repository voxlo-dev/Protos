# T-109 — A module's error is lost once it has imported another module

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** an error in a module after its own `_import` of another module is swallowed: the load stops at the failing line, the importer goes on as if the import had succeeded, and the run exits 0
- **Category:** bug
- **Importance:** high
- **Effort:** S
- **Depends on:** none

## Why

Found while adding `_number` to `kernel/numbers.prs`: a stray `_end` in the module did not raise an error. Loading
simply stopped at that line, and every later definition was missing.

Reproduction (a `k/` folder beside the program):

- `k/tiny.prs`: `_store Y 1`
- `k/b7.prs`: `_import _word tiny.prs` · `_print _word M1` · `_store Z _pattern _word a _end _end` · `_print _word M2`
- the program: `_coreutils` · `_import _word k/b7.prs` · `_print _word host_after`

Observed: `M1`, `host_after`, exit 0. Expected: the ParseError from line 3 of `b7.prs`, as it is reported without
the `_import _word tiny.prs` line, or when `b7.prs` runs through `_eval`.

Likely cause: in `_CU_IMPORT_M` in `kernel/coreutils.prs`, the flags `_CU_LOADED`/`_CU_FAILED` are global scratch
keys. `_CU_FRAMES` does not save them. The nested import sets `_CU_LOADED` to 1, so the outer load reads its own
throw as success, and `_CU_ERR` is never rethrown. Every module that imports its language first is exposed, such
as `numbers.prs` on `regex.prs`.

## What

- An error anywhere in a module reaches the importer as an error, whatever the module imported before it.
- The failed module is unloaded as on a first-level failure.
- A Protos test covers a nested import followed by an error.

## Links

`kernel/coreutils.prs` (`_CU_IMPORT_M`, `_CU_FRAMES`), `test/protos/coreutils.prs`; ADR 0182; related `T-100`.
