# Developer Docs — Protos

<!-- CONTRACT (binding — sections are suggestions, this header is not):
  - PURPOSE: the engineering knowledge that code, tests, and codegraph DON'T capture —
    setup, environment, non-obvious build/debug workflows, external-dependency quirks.
    If a fact is already in the code, the tests, or (in an indexed repo) codegraph, do NOT
    copy it here — link to the source instead. Hand-copied API signatures are the classic
    drift trap.
  - BOUNDARIES: structure → `architecture.md`; product behaviour → `docs/konzept.md`;
    decisions + rationale → `decisions.md`; per-session gotchas & fragile-area warnings →
    project memory; bugs & tech debt → the issue tracker.
  - WHO WRITES: `maintain-docs`. Keep edits factual, no speculation.
  - SPLIT at ~300–500 lines → one file per topic under `dev/`, keep this as the index.
-->

## Setup & environment

- Toolchain: OCaml via `opam` (switch `proto`, OCaml 5.5.0), build system `dune` 3.24.
- **Keep the opam root on a short path (Windows `MAX_PATH`).** Use `C:\opam`, not a deep
  location. opam is not long-path-aware — even with `LongPathsEnabled=1` set machine-wide,
  `opam install` fails while copying dune's deeply nested test-data trees once the resulting
  path passes 260 characters (`Fetch_fail … "open" failed … No such file or directory`).
  A junction with a short name does not help: opam canonicalises `OPAMROOT` back to the real
  path. Only a genuinely short root works.
- **Windows PATH gotcha:** `dune` and the mingw toolchain (`x86_64-w64-mingw32-ar` etc.) live
  under two separate directories that must both be on `PATH` for a build to succeed. Set them
  once as permanent User environment variables (`OPAMROOT=C:\opam`, plus the two `bin`
  directories prepended to `PATH`) so every shell and the VS Code extension inherit them:
  ```sh
  # equivalent per-shell export for Git Bash / MSYS (opam env uses cygdrive paths that don't match)
  export PATH="/c/opam/proto/bin:/c/opam/.cygwin/root/bin:$PATH"
  ```
  Without the `.cygwin/root/bin` entry, `dune build` fails with `x86_64-w64-mingw32-ar` not found.
  The opam entries must come **before** any msys64 `bin` on `PATH` — see the shadowing trap below.
- **PATH-shadowing trap (`ERROR_BAD_EXE_FORMAT`):** OCaml/flexlink invoke
  `x86_64-w64-mingw32-gcc` **unqualified** (`ocamlopt -config` → `c_compiler`), so PATH order
  picks the linker. If a second, older mingw is earlier on PATH — notably **Strawberry Perl's
  `C:\perl\c\bin`** (gcc 8.3.0 / binutils 2.32) — it links the 64-bit exe with a 32-bit
  ImageBase (`0x400000`) and Windows refuses to load it: `dune build` still exits 0, but the
  exe won't run ("keine gültige Anwendung…" / bash "cannot execute binary file: Exec format
  error") and `dune test` dies at the `runtest` alias. Diagnose with
  `objdump -p _build/default/bin/main.exe` — a broken build shows `MinorLinkerVersion 32` and
  `ImageBase 0x400000`; a good one `~46` / `0x1_00400000`. **Fix:** remove `C:\perl\c\bin`
  from PATH (Perl itself keeps working; `c\bin` is only for building XS modules), or ensure
  the opam `.cygwin/root/bin` mingw resolves first. dune's build cache can keep serving a
  previously-broken exe — `rm -rf _build` to force a clean relink after fixing PATH.
- **Fresh-install trap — WSL-style symlinks in the switch's `bin` (`"…flexlink.exe" kann nicht
  gefunden werden`):** opam's internal Cygwin creates the `.exe` stubs in
  `opam/proto/bin` (`flexlink.exe → flexlink.opt.exe`, `ocamlopt.exe`, `ocamlrun.exe`, 12 in
  total) as **WSL reparse points** (`IO_REPARSE_TAG_LX_SYMLINK`). MSYS tools and PowerShell
  report them as ordinary symlinks (`LinkType: SymbolicLink`), but Win32 `CreateProcess`
  cannot follow that tag, so every link step dies with "file not found" — while running
  `flexlink.opt.exe` directly works. It is **not** a missing symlink privilege: Developer Mode
  changes nothing, and recreating them via `MSYS=winsymlinks:nativestrict ln -s` does not help
  either. **Fix:** replace the stubs with real copies —
  ```sh
  cd /c/opam/proto/bin
  for l in $(find . -maxdepth 1 -type l); do t=$(readlink "$l"); rm "$l"; cp "$t" "$l"; done
  ```
  Costs ~40 MB. A later `opam install` / switch rebuild can restore the stubs — rerun then.
  Verify with a throwaway project (`dune build && dune exec`), not just `dune --version`:
  only the **link** step trips this. Note the stubs being present does not by itself mean the
  trap is active: the current `C:\opam` switch has all 12 and still links fine — only apply the
  fix if a link step actually fails.
- Test framework: Alcotest (`opam install alcotest`).

## Build / debug workflows

- Build: `dune build`
- Test: `dune test` — runs both the Alcotest unit suite (75 cases) and the corpus gate (21 cases).
- Run one source: `dune exec bin/main.exe -- [flags] FILE` — prints `out.dict`/`out.trace`
  (and `out.parse` with `--parse-dump`) to stdout. Surface-syntax programs need the prelude:
  `dune exec bin/main.exe -- --prelude prelude/prelude.txt FILE`.

### REPL

`dune exec bin/main.exe -- --repl [--prelude prelude/prelude.txt]` starts an interactive
read-eval-print loop. The dict, grammar and body-id counter persist across inputs (only the
frame stack and unit cache reset each input); a `_macro`/`_pattern` block spanning lines keeps
reading on a `...>` continuation prompt until its `_end`. Each input echoes any `_print` output
then `=> <result>` (the result register, suppressed when nil). Protos errors are reported and
the session continues. `--prelude` loads a bootstrap once at startup. Exit with Ctrl-D/Ctrl-Z.

### CLI flags (`bin/main.ml`, spec §9)

- `--prelude P` — prepend prelude source `P` before the program (the self-extension bootstrap).
- `--parse-dump` — also emit `out.parse` (per-unit node dump; a parser regression net, §8).
- `--max-depth N` — stack-depth ceiling; runaway recursion dies as a `RunError`, not a crash.
- `--test-lbl K` — inject `Lbl(top-level, label K)` into dict key `K` before the run. Stands in
  for the not-yet-implemented `_lblof` so `#jmp` can be exercised (spec §6.4/§11).

### Corpus runner (spec §9)

- Run: `dune exec bin/main.exe -- --corpus corpus --prelude prelude/prelude.txt`
- Regenerate expected files after an intended semantics change: add `--bless` (then hand-review
  the diff before committing — the corpus is a hand-approved oracle, spec §9).
- A case is a dir with `in.src`; expected `out.dict`/`out.trace`, or `out.error` (first token =
  error class) for negative cases; optional `args` (extra per-case flags) and a `+prelude`
  marker to opt into the prelude. Comparison is CRLF-agnostic (Windows checkout-safe).

## External dependencies

- `alcotest` (+ transitive `cmdliner`, `fmt`, `re`, `stdlib-shims`, `ocaml-syntax-shims`) —
  test framework only, no runtime dependency.

## API reference

Prefer `codegraph` (after `codegraph init`) over hand-copied signatures. Module contract:
`artefacts/spec-interpreter1.md` §12; structure map: `docs/architecture.md`. Key deviations
from the §1 spec sketch are logged as decisions 0004–0008 (`docs/decisions.md`).
