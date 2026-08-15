# Protos

**Protos** (Greek *πρῶτος*, "the first / the original" — the root of *proto-*) is a language
that bootstraps itself from minimal core primitives and extends its own grammar at runtime.
A small dictionary-based core is grown, through a meta layer
(`_word`/`_bind`/`_pattern`/`_macro`/`_rule`), into a user-extensible surface syntax.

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

Run a Protos source file:

```sh
dune exec bin/main.exe -- examples/helloworld.prs
```

A program that uses the surface syntax (arithmetic, comparisons, logic) loads **ProScript** — the
bootstrap program — itself, in two lines; the interpreter has no switch for it:

```
_read PRS _word examples/proscript.prs
_exec PRS
```

Paths resolve against the working directory, so run examples from the repo root.

A plain run prints only what the program printed. Add `--trace` for the full dump — the final
dictionary (`out.dict`) and the `_print` trace (`out.trace`) — or `--parse-dump` for the per-unit
parse tree. See [docs/dev.md](docs/dev.md) for all CLI flags and the corpus runner.

Or start an interactive session (state persists across inputs):

```sh
dune exec bin/main.exe -- --repl
```

The REPL starts bare — core only. Load ProScript with the same two lines to get the surface syntax.

```sh
dune test   # 142 unit tests + a 45-case acceptance corpus
```

## Contributing

Developers and AI agents: start with [AGENTS.md](./AGENTS.md) for project structure, code
style, and conventions. Known gaps and deliberately deferred work live in
[BACKLOG.md](./BACKLOG.md).
