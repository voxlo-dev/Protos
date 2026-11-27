# Developer Docs — Protos

## Setup & environment

- Toolchain: OCaml via `opam` (switch `proto`, OCaml 5.5.0), build system `dune` 3.24.
- Test framework: Alcotest (`opam install alcotest`).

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
- Test: `dune test` — runs both the Alcotest unit suite (476 cases) and the corpus gate (141 cases). The unit
  suite is one executable: `test/unit/test_protos.ml` only calls `Alcotest.run`; each suite lives in
  `test/unit/test_<suite>.ml` (`lex`, `grammar`, `parse`, `build`, `groups`, `frame`, `eval`,
  `oracle`) exposing `suite`, and helpers used by more than one suite are in `test/unit/helpers.ml`.
  With nothing rebuilt, dune replays nothing and prints nothing — a cached red test stays
  invisible. `dune test --force` reruns and reports both; use it for any "is it green" claim.
- Run one source: `dune exec bin/main.exe -- [flags] FILE` — prints `out.dict`/`out.trace`
  (and `out.parse` with `--parse-dump`) to stdout. A program that uses surface syntax loads
  ProScript itself — no switch (ADR 0058); see `examples/helloworld.prs`. A relative path resolves
  against the running file's directory (ADR 0099), so an example runs from any cwd; the REPL resolves
  against the cwd, a corpus case against its own directory. A file a test or corpus
  case reaches this way must be a `deps` of its dune stanza.

### REPL

`dune exec bin/main.exe -- kernel/repl.prs` starts the read-eval-print loop, a Protos program on
coreutils (ADR 0181). The dict and grammar persist across inputs, each `_eval`'d in turn; an input
whose ParseError waits for a closing terminal (`_end`, ProScript's `}`) keeps reading on a `...>`
prompt and then runs again from its start. Each input echoes any `_print` output, then
`=> <result>` unless it is nil or the value just printed; errors print as `! KIND: MESSAGE` and the
session continues. It starts on the kernel and coreutils, no surface grammar; relative paths
resolve against `kernel/`, so ProScript loads with
`_eval _read _word ../examples/proscript.prs _word ../examples/proscript.prs`. Exit with Ctrl-D/Ctrl-Z.

### CLI flags (`bin/main.ml`, spec §9)

- `--trace` — single-file mode: print the sectioned `=== out.dict === / === out.trace ===` dump
  (the corpus oracle's view). Without it a run prints only what the program itself printed, each `_print` as it happens — output
  before an error stays on screen.
- `--parse-dump` — also emit `out.parse` (per-unit node dump; a parser regression net, §8). Body units
  are listed beside top-level ones; a body unit served from the cache is not a parse and is not listed.
- `--max-depth N` — stack-depth ceiling; runaway recursion dies as a `RunError`, not a crash.
- `--prelude PATH` — drive this file instead of the `prelude.prs` beside the binary; `--bare` drives none,
  leaving the interpreter's syntax words and `__` pre-fills alone (konzept §1.4). dune copies
  `kernel/prelude.prs` next to `bin/main.exe` and the test executables, so an edit needs a rebuild to take
  effect. A prelude error is fatal: `prelude error: <path>: <Class>: <msg>`, exit 1.

### Corpus runner (spec §9)

- Run: `dune exec bin/main.exe -- --corpus corpus`
- **`dune test` prints the corpus result *before* alcotest's**, so `dune test | tail` shows the unit
  suite and hides a red corpus. Grep for `N/M passed` as well, always.
- Regenerate expected files after an intended semantics change: add `--bless` (then hand-review
  the diff before committing — the corpus is a hand-approved oracle, spec §9). Two checks make that
  review cheap, and they answer different questions:
  - **File level, before content:** `git status --short corpus/ | grep -v '^ M'`. `--bless`
    regenerates `out.error` too, so a case that now dies is silently rewritten into a negative case
    expecting exactly that — and the next run reports all-green. A modified `out.dict` is ordinary;
    a *new* or *deleted* file means the case changed class, which is a decision, never a side effect.
  - **Semantic level:** `git diff --name-only corpus/ | grep -v out.dict`. Empty means no program
    output moved anywhere. This matters because `out.dict` is noisy by design — it dumps
    ProScript's own scratch keys, so any edit to `examples/proscript.prs` drifts ~35 goldens on macro
    ids and residue keys with no behaviour change at all. `out.trace` is the gate; `out.dict` is
    mostly weather.
- **Blessing one case:** `--bless` takes a whole corpus directory, so copy the case into a sibling
  directory of `corpus/` (its `../../examples` paths must still resolve), run
  `--corpus <dir> --bless` there, then copy the files back. Copy `examples/` fresh beside it each
  time when the sibling is not under the repo root: a stale copy silently runs the old ProScript.
- **Writing a core-only case** (one that loads no ProScript) means writing *core*, and core is not the
  surface language — but since ADR 0071 the difference is the missing *grammar*, not a second
  parser. A core op is a nud, so it nests freely (`_store N _add N 1` is fine) and stands
  wherever an expression may. What a core-only case still cannot use is anything a `_rule`
  installs: `_print 9 - 4` is a trailing-token ParseError because `-` is a ProScript rule, not
  because `_print`'s operand is special. Each operand is exactly one nud atom (ADR 0075), so a
  surface operator in operand position needs `( )` — which is itself a rule, hence unavailable
  here. `KEY = …` needs the `=` rule installed (ASSIGN_M); before that — or for anything not
  going through `=` — bind with `_store KEY <expr>` (ADR 0076). Install the rules the case is about and drive them from a bare unit.
- **One unit per line, unless something is still open.** A unit is a maximal Pratt parse
  (ADR 0079): a line break ends it when the parse is complete and is skipped when it is not, so a
  case may spread one expression over several lines. A second op after a *complete* one on the
  same line is still a trailing token (ADR 0150), and a comment is no unit: it is trivia the lexer drops
  (ADR 0144). **A core-only case has no comment rule unless it installs a `_lexskip` one**
  (ProScript's comments are `_lexskip` rules), so put a core case's prose in its `notes`, not its `in.src`.
  Inside a `{ }` block everything above applies unchanged — a body segments like the top level
  (ADR 0085). A `( … )` value slot does not: that is one expression, so two statements there still
  need `;`.
- A case is a dir with `in.src`; expected `out.dict` and `out.trace` for a positive case, or
  `out.error` (first token = error class) for a negative one; optional `args` (extra per-case
  flags). The runner drives the prelude before every case like any run, and nothing else (ADR 0100, 0170): a case that speaks ProScript starts with
  `_eval _read _word ../../examples/proscript.prs _word ../../examples/proscript.prs` — the path
  resolves against the case (ADR 0099), and no key holds the source, so it stays out of `out.dict`. Comparison is CRLF-agnostic (Windows
  checkout-safe). There is no `out.parse` file — the node-dump oracle (`--parse-dump`) is a unit-
  test surface only, not part of the corpus gate.
- `dune test` runs the corpus in the build sandbox, which holds only the files the root `dune`
  rule lists as `deps`. A new `examples/*.prs` that ProScript loads (like `numbers.prs`) goes into
  that list, or every ProScript case fails there while `dune exec … --corpus corpus` passes.

### Benchmark

- Run: `python bench/bench.py` (builds first; `--no-build`, `-r N` runs per case, `-c CASE`
  repeatable). Prints a Markdown table: median, min, max and band (max−min over median) per case.
  A full run takes about 3 minutes.
- Cases: `load` (ProScript alone), `bubblesort`, `quicksort`, `matrix_mul` (frozen copies of the
  `examples/` bodies, so editing an example never moves the numbers) and `parse` (distinct
  assignment lines, each parsed once: segmentation and rule matching rather than arithmetic).
  Data comes from seed 42; every run's output is checked against a Python reference, so a
  broken program shows `FAILED`, not a fast time.
- Generated programs land in `.temp/bench/` and stay there for re-running one by hand.
- **Compare only runs from the same session on the same machine**, both sides built fresh. A
  number recorded on another day measures the environment as much as the code. Differences
  inside the band (≈2–7 %) are noise.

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
