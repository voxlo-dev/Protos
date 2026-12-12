# Developer Docs — Protos

## Setup & environment

- Toolchain: OCaml via `opam` (switch `proto`, OCaml 5.5.0), build system `dune` 3.24.
- Test framework: Alcotest (`opam install alcotest`).
- Platforms: Windows and Linux both build and run. On Linux (Linux Mint 22, kernel 7.0) the opam
  switch's `bin` is on `PATH` through `eval $(opam env)`; none of the Windows traps below apply.

> **Machine-specific values live in project memory, not here.** This project is developed on
> more than one PC, and the opam root, the exact `PATH` export and which mingw is present
> differ per machine — a concrete path written down here is wrong on the next box. This section
> therefore describes only what holds everywhere; `<opam-root>` is a placeholder.

- **Keep the opam root on a short path (Windows `MAX_PATH`).** opam is not long-path-aware —
  even with `LongPathsEnabled=1` set machine-wide, `opam install` fails while copying dune's
  deeply nested test-data trees once the resulting path passes 260 characters
  (`Fetch_fail … "open" failed … No such file or directory`). A junction with a short name does
  not help: opam canonicalises `OPAMROOT` back to the real path. Only a genuinely short root
  works — so prefer a top-level directory on the system drive over the default under
  `AppData\Local`.
- **Two directories must both be on `PATH`:** `<opam-root>/proto/bin` (the switch: `dune`,
  `ocamlopt`, `flexlink`) and `<opam-root>/.cygwin/root/bin` (opam's internal Cygwin, which
  ships the **full mingw toolchain** — `x86_64-w64-mingw32-gcc` 14 *and* the binutils
  `…-ar`/`…-ld`). Without the second, `dune build` fails with `x86_64-w64-mingw32-ar` not
  found. Set both as permanent User environment variables (`OPAMROOT` plus the two `bin`
  directories) so every shell and the VS Code extension inherit them. `opam env`'s own output uses cygdrive-style paths that do not
  match Git Bash / MSYS (`/c/...`), so a per-shell `export PATH=…` has to be written by hand.
- **PATH-shadowing trap (`ERROR_BAD_EXE_FORMAT`):** OCaml/flexlink invoke
  `x86_64-w64-mingw32-gcc` **unqualified** (`ocamlopt -config` → `c_compiler`), so PATH order
  picks the linker. An old mingw earlier on PATH — notably **Strawberry Perl's `c\bin`**
  (gcc 8.3.0 / binutils 2.32) — links the 64-bit exe with a 32-bit ImageBase and Windows
  refuses to load it: `dune build` still exits 0, but the exe won't run ("keine gültige
  Anwendung…" / bash "cannot execute binary file: Exec format error") and `dune test` dies at
  the `runtest` alias. Diagnose with `objdump -p _build/default/bin/main.exe`:

  | build | `MinorLinkerVersion` | `ImageBase` |
  | --- | --- | --- |
  | broken | 32 | `0x400000` |
  | good | ~46 | 64-bit base (e.g. `0x140000000`) |

  **Fix:** prepending the two opam directories above is *sufficient* — `.cygwin/root/bin` ships
  its own gcc 14, so it wins the unqualified lookup over the stale entry (verified: clean relink
  → `ImageBase 0x140000000` / linker 46, `dune test` green). Removing the offending PATH entry
  outright also works and is the durable fix; Strawberry Perl itself keeps working, `c\bin` is
  only for building XS modules. An msys64 `mingw64/bin` ahead of it is a third option, but
  prefer opam's — that is the toolchain the switch was built with. Either way dune's build cache
  keeps serving the previously-broken exe, so `rm -rf _build` afterwards to force a clean relink.
- **Fresh-install trap — WSL-style symlinks in the switch's `bin` (`"…flexlink.exe" kann nicht
  gefunden werden`):** opam's internal Cygwin may create the `.exe` stubs in
  `<opam-root>/proto/bin` (`flexlink.exe → flexlink.opt.exe`, `ocamlopt.exe`, `ocamlrun.exe`,
  12 in total) as **WSL reparse points** (`IO_REPARSE_TAG_LX_SYMLINK`). MSYS tools and PowerShell
  report them as ordinary symlinks (`LinkType: SymbolicLink`), but Win32 `CreateProcess`
  cannot follow that tag, so every link step dies with "file not found" — while running
  `flexlink.opt.exe` directly works. It is **not** a missing symlink privilege: Developer Mode
  changes nothing, and recreating them via `MSYS=winsymlinks:nativestrict ln -s` does not help
  either. **Fix:** replace the stubs with real copies —
  ```sh
  cd <opam-root>/proto/bin
  for l in $(find . -maxdepth 1 -type l); do t=$(readlink "$l"); rm "$l"; cp "$t" "$l"; done
  ```
  Costs ~40 MB. A later `opam install` / switch rebuild can restore the stubs — rerun then.
  Verify with a throwaway project (`dune build && dune exec`), not just `dune --version`:
  only the **link** step trips this. The stubs being present does not by itself mean the trap is
  active — a switch can have all 12 and still link fine. Only apply the fix if a link step
  actually fails.

## Build / debug workflows

- Build: `dune build`
- Test: `dune test` — runs the Alcotest unit suite (612 cases) and the Protos tests (one run per file under
  `test/protos/`, see below). The unit
  suite is one executable: `test/unit/test_protos.ml` only calls `Alcotest.run`; each suite lives in
  `test/unit/test_<suite>.ml` (`lex`, `grammar`, `parse`, `build`, `groups`, `frame`, `eval`,
  `oracle`) exposing `suite`, and helpers used by more than one suite are in `test/unit/helpers.ml`.
  With nothing rebuilt, dune replays nothing and prints nothing — a cached red test stays
  invisible. `dune test --force` reruns and reports both; use it for any "is it green" claim.
- Run one source: `dune exec bin/main.exe -- [flags] FILE` — prints what the program prints (`--trace` adds
  the dict and trace dumps, `--parse-dump` the parse dump). A program that uses surface syntax loads
  ProScript itself with `_coreutils` and `_import _word proscript.prs` — no switch (ADR 0058); see
  `examples/helloworld.prs`. `--bare` skips the prelude: `examples/helloworld-bare.prs` builds its syntax
  from `__bootstrap__` alone. A relative path resolves
  against the running file's directory (ADR 0099), so an example runs from any cwd; the REPL resolves
  against the cwd. A file a test reaches this way must be a `deps` of its dune stanza.

### REPL

`dune exec bin/main.exe -- kernel/repl.prs` starts the read-eval-print loop, a Protos program on
coreutils (ADR 0181). The dict and grammar persist across inputs, each `_eval`'d in turn; an input
whose ParseError waits for a closing terminal (`_end`, ProScript's `}`) keeps reading on a `...>`
prompt and then runs again from its start. Each input echoes any `_print` output, then
`=> <result>` unless it is nil or the value just printed; errors print as `! KIND: MESSAGE` and the
session continues. It starts on the kernel and coreutils, no surface grammar; relative paths
resolve against `kernel/`, so ProScript loads with `_import _word ../examples/proscript.prs`. Exit
with Ctrl-D/Ctrl-Z. Piping input from PowerShell prepends a BOM to the first line, which then fails
as an undefined key; start such input with an empty line.

### CLI flags (`bin/main.ml`, spec §9)

- `--trace` — single-file mode: print the sectioned `=== out.dict === / === out.trace ===` dump
  (a debug view). Without it a run prints only what the program itself printed, each `_print` as it happens — output
  before an error stays on screen.
- `--parse-dump` — also emit `out.parse` (per-unit node dump; a parser regression net, §8). Body units
  are listed beside top-level ones; a body unit served from the cache is not a parse and is not listed.
- `--max-depth N` — stack-depth ceiling; runaway recursion dies as a `RunError`, not a crash.
- `--prelude PATH` — drive this file instead of the `prelude.prs` beside the binary; `--bare` drives none,
  leaving the interpreter's syntax words and `__` pre-fills alone (`docs/behaviour/prelude.md`). dune copies
  `kernel/prelude.prs` next to `bin/main.exe` and the test executables, so an edit needs a rebuild to take
  effect. A prelude error is fatal: `prelude error: <path>: <Class>: <msg>`, exit 1.

### Protos tests (ADR 0183)

- Acceptance tests are Protos programs under `test/protos/`, one file per layer (`kernel`, `coreutils`,
  `notations`, `proscript-*`, `examples`), each its own process and its own `runtest` rule in the root
  `dune`; `examples/helloworld-bare.prs` runs with `--bare` and is diffed against
  `test/protos/helloworld-bare.expected`. Run one: `dune exec bin/main.exe -- test/protos/kernel.prs`. A green file prints only
  `NAME: P/T passed`; a red one prints one line per failed check and exits 1. `dune test` prints those
  lines before alcotest's, so grep for `passed` as well as alcotest's summary.
- The framework is `kernel/test.prs`, a coreutils module: `_test NAME M`, `_expect ACTUAL EXPECTED`
  (by `_eq`), `_expect_error KIND M` (yields `[KIND, MESSAGE, WHERE]`, ADR 0166), `_report NAME`, and
  `<<<TEXT>>>`, a string literal for expected text in core-syntax lines. `_output M` yields
  what M printed, collected through the prelude's `_SINK`. `test/protos/test.prs` tests the framework itself.
- **A file's shape:** load coreutils, import `test.prs` in a ruleset of its own (`tests`), notes as a
  `;` comment in another (`notes`); then per section the program at the top level — a rule a line
  activates is in force from the next line, a lexical rule only for lines read after it — and a `_test`
  right after it pinning its point, never a dump. Sections share one dictionary and grammar: a section
  that adds rules files them in its own ruleset and unloads it (`_unload` drops only what `_set` filed;
  ProScript `define`/`rule … end` forms stay, so give their head words unique names); a module loaded
  once stays loaded. What cannot share a process gets a file of its own (`proscript-unload.prs`), as
  does a test needing a CLI flag (`kernel-depth.prs`, run with `--max-depth 50`).
- **Under ProScript** notes are `//` and `<<<…>>>` does not lex: build expected text with
  `_join [ … ] EOL`, a `"` with `_char 34`; a path or text with `.` goes in a key first.
- A test that writes files names them `*.tmp`; relative paths resolve against the test file, which
  dune copies read-only, so they point at the repo root (`../../x.tmp`, gitignored).
- **Writing core syntax** means writing *core*, and core is not the surface language — but since
  ADR 0071 the difference is the missing *grammar*, not a second parser. A core op is a nud, so it
  nests freely (`_store N _add N 1`) and stands wherever an expression may; what core lacks is
  anything a `_rule` installs: `_print 9 - 4` is a trailing-token ParseError because `-` is a
  ProScript rule. Each operand is exactly one nud atom (ADR 0075). `_list`/`_text` collect to the end
  of their line, so an `_expect` with one puts it last or stores the list first.
- **One unit per line, unless something is still open.** A unit is a maximal Pratt parse
  (ADR 0079): a line break ends it when the parse is complete and is skipped when it is not. A second
  op after a *complete* one on the same line is a trailing token (ADR 0150), and a comment is trivia
  the lexer drops (ADR 0144). Inside a `{ }` block everything above applies unchanged (ADR 0085); a
  `( … )` value slot is one expression, so two statements there still need `;`.
- The sandbox holds only a rule's `deps`: a test file loading a new kernel or example file lists it, or
  the test fails under `dune test` while a direct run passes.
- Write test files with LF line endings: a `\r` from a CRLF write lands inside `<<<…>>>`.

### Benchmark

- Run: `python bench/bench.py` (builds first; `--no-build`, `-r N` runs per case, `-c CASE`
  repeatable). Prints a Markdown table: median, min, max and band (max−min over median) per case.
  A full run (10 runs per case, the largest sizes bubblesort n=400, quicksort n=1200,
  matrix_mul n=200, parse n=10000) takes about a minute.
- `--exe PATH` benches another binary (implies `--no-build`), run with `--prelude` on this tree's
  `kernel/prelude.prs`: copy the build before a change to `.temp/bench-base.exe` and compare it
  with the new build in one session. Both sides read this tree's `kernel/` and `examples/`, so
  `--exe` isolates interpreter changes; a change to a `.prs` layer needs its base measured
  before the edit.
- Cases: `load` (ProScript alone), `bubblesort`, `quicksort`, `matrix_mul` with their lambda twins
  `bubblesort_lambda`, `quicksort_lambda`, `matrix_mul_lambda` (frozen copies of the `examples/`
  bodies, each in a pure `define` and a pure lambda form, so editing an example never moves the
  numbers) and
  `parse` (distinct assignment lines, each parsed once: segmentation and rule matching rather
  than arithmetic).
  Data comes from seed 42; every run's output is checked against a Python reference, so a
  broken program shows `FAILED`, not a fast time.
- Generated programs land in `.temp/bench/` and stay there for re-running one by hand.
- **Compare only runs from the same session on the same machine**, both sides built fresh. A
  number recorded on another day measures the environment as much as the code. Differences
  inside the band (≈2–7 %) are noise.
- **Every active lexical rule costs per token** (≈16 µs each on LEOSLAPTOP), so load time scales
  with tokens × lexical rules: a long `.prs` file activates the lexical rules it does not need
  itself (notations, literals) last, as `examples/proscript.prs` does.

## OCaml gotchas

- **Argument evaluation order is unspecified — never rely on it for side-effecting reads.**
  `f (read_sort st) (read_name st)` desyncs the token cursor because both arguments read off
  the same mutable cursor and OCaml is free to evaluate either first.
  Bind each read to its own `let` in the intended order, then call the function with the
  already-evaluated values.

## External dependencies

- `alcotest` (+ transitive `cmdliner`, `fmt`, `re`, `stdlib-shims`, `ocaml-syntax-shims`) —
  test framework only, no runtime dependency.

## API reference

Prefer `codegraph` (after `codegraph init`) over hand-copied signatures. Module contract and
structure map: `docs/architecture.md`. Decisions 0004–0008 (`docs/decisions.md`) record where the
implementation departed from the original Interpreter #1 sketch.
