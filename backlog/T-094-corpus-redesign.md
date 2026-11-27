# T-094 — A Protos test framework replaces the snapshot corpus

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** The acceptance corpus is a golden-file oracle run by OCaml: 159 directories whose `out.dict` dumps are ~92% of every fixture line, so each coreutils change floods the diff, needs a bless round and hides the real failure; replace it with a small test framework written in Protos, where tests check themselves, and pilot it on one layer
- **Category:** feature
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-092`, `T-093`

## Why

The corpus grew one case per change since the v2 migration. A case pins the whole dictionary
(`out.dict`, 28,574 of ~32,800 fixture lines) beside the 672 lines of printed output that carry its
point, so any change to a layer's private keys rewrites dozens of cases: too many files, `--bless`
after every run, diffs too long to review, CRLF noise, and a context flood for the agent, in which a
real failure does not stand out. ADR 0156 moves the runner out of OCaml anyway; porting today's runner
would carry that shape along.

## What

- A test framework in Protos: a test is a named block of assertions on values (`_expect`) and on the
  text a program prints (captured, compared against an inline expected string). A passing test is
  silent; a failing one prints one line naming the test, the expected and the actual value; a run ends
  with `N/M passed` and fails the build when anything failed.
- A test pins an error as a value: the kernel already throws every interpreter error to `ERROR` as
  `[KIND, MESSAGE, WHERE]` (ADR 0166), so `_catch ERROR` reaches RunError, ParseError and BuildError
  (source read from a string) — no new native for errors.
- A native `_output M` yields as a string what M printed, through every printer (kernel `_print`,
  coreutils', ProScript's `print`, an example program); also useful beyond tests (`_write _output M P`).
- Isolation is **one process per test file**: the dune rule runs every file under the tests directory
  as its own run; tests inside a file share a dictionary and are written not to disturb each other.
- Files organised by layer (kernel, coreutils, notations, ProScript, examples) — few files, many tests.
- Tests use the programs in `examples/` instead of redefining them.
- Pilot: one layer's corpus cases migrated (coreutils proposed) while the old corpus still runs beside.
- Settled while shaping: no dict dumps as an oracle (`_dump` stays a debug tool); `_keys`/`_dump` keep
  hiding `__` keys; coreutils keeps `_CU_EMIT`/`_CU_STR`/`_CU_KEYS` here; `_CU_EMIT` is `T-099`'s question, the
  other two revisit with `T-061` if per-type `_string` hooks change the picture.

Out: migrating the remaining cases and removing the old corpus (`T-097`); the benchmark (`T-098`); one output native (`T-099`); the
610 OCaml unit tests stay.

## Links

ADR 0156, 0166, 0181. `T-097`, `T-098`, `T-099`, `T-042`, `corpus/`,
`docs/dev.md` (corpus runner, `--bless`).
