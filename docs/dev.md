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
- **Windows PATH gotcha:** `opam env`'s output uses cygdrive-style paths, which don't match
  this project's shell (Git Bash / MSYS uses `/c/...`). `dune` and the mingw toolchain
  (`x86_64-w64-mingw32-ar` etc.) live under two separate directories that must both be on
  `PATH` for a build to succeed:
  ```sh
  export PATH="/c/Users/<user>/AppData/Local/opam/proto/bin:/c/Users/<user>/AppData/Local/opam/.cygwin/root/bin:$PATH"
  ```
  Without the `.cygwin/root/bin` entry, `dune build` fails with `x86_64-w64-mingw32-ar` not found.
- Test framework: Alcotest (`opam install alcotest`).

## Build / debug workflows

- Build: `dune build`
- Test: `dune test`
- Run: `dune exec bin/main.exe`
- Corpus/oracle runner (spec §8/§9) is invoked via `main.ml` CLI flags once implemented
  (`--parse-dump`, `--max-depth`, `--test-lbl`) — not yet built.

## External dependencies

- `alcotest` (+ transitive `cmdliner`, `fmt`, `re`, `stdlib-shims`, `ocaml-syntax-shims`) —
  test framework only, no runtime dependency.

## API reference

No code implemented yet — module stubs only (`lib/*.ml` are empty placeholders per
`docs/architecture.md`'s module map). Once implemented, prefer `codegraph` (after
`codegraph init`) over hand-copied signatures here.
