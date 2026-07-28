# Protos

**Protos** (Greek *πρῶτος*, "the first / the original" — the root of *proto-*) is a language
that bootstraps itself from minimal core primitives and extends its own grammar at runtime.
A small dictionary-based core is grown, through a meta layer
(`_t`/`_nt`/`_pattern`/`_macro`/`_expr`), into a user-extensible surface syntax.

This repo holds **Interpreter #1**, a from-scratch OCaml implementation. See
[docs/konzept.md](docs/konzept.md) for the full language design and
[artefacts/spec-interpreter1.md](artefacts/spec-interpreter1.md) for the implementation spec.

## Installation

```sh
opam install alcotest
dune build
```

See [docs/dev.md](docs/dev.md) for Windows-specific PATH setup.

## Usage

Run a Protos source file. Programs that use the surface syntax (arithmetic, comparisons,
logic) need the bootstrap prelude prepended:

```sh
dune exec bin/main.exe -- --prelude prelude/prelude.txt path/to/program.txt
```

This prints the final dictionary (`out.dict`) and the `_print` trace (`out.trace`). Add
`--parse-dump` for the per-unit parse tree. See [docs/dev.md](docs/dev.md) for all CLI flags
and the corpus runner.

Or start an interactive session (state persists across inputs):

```sh
dune exec bin/main.exe -- --repl --prelude prelude/prelude.txt
```

```sh
dune test   # 58 unit tests + a 17-case acceptance corpus
```

## Contributing

Developers and AI agents: start with [AGENTS.md](./AGENTS.md) for project structure, code
style, and conventions. Known gaps and deliberately deferred work live in
[BACKLOG.md](./BACKLOG.md).
