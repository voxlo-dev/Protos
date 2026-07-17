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

```sh
dune exec bin/main.exe
```

Not yet implemented — module stubs only, see [docs/architecture.md](docs/architecture.md).

## Contributing

Developers and AI agents: start with [AGENTS.md](./AGENTS.md) for project structure, code
style, and conventions.
