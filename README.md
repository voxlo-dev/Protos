# Protos

**Protos** (Greek *πρῶτος*, "the first / the original" — the root of *proto-*) is a language
that bootstraps itself from minimal core primitives and extends its own grammar at runtime.
A small dictionary-based core is grown, through a meta layer, into a user-extensible surface syntax.

This repo holds a from-scratch OCaml implementation (Interpreter #1).
See the [product docs](docs/product/index.md) — a tutorial and a reference per layer — and
[docs/behaviour.md](docs/behaviour.md) for the language's rules, layer by layer.

## Installation

Protos needs OCaml (5.x) with `opam` and `dune`, plus `alcotest` for the test suite.

### Linux

```sh
# Debian/Ubuntu: apt install opam   |  Fedora: dnf install opam  |  Arch: pacman -S opam
opam init                    # once per machine
opam switch create proto 5.5.0
eval $(opam env)
opam install dune alcotest
```

### Windows

opam has native Windows support (winget, or the installer from ocaml.org); it brings its own
Cygwin/mingw toolchain.

```powershell
winget install OCaml.opam
opam init                    # once per machine, answer yes to the Cygwin setup
opam switch create proto 5.5.0
opam install dune alcotest
```

Two directories must be on `PATH`: `<opam-root>\proto\bin` and `<opam-root>\.cygwin\root\bin`
(the mingw linker). Keep `<opam-root>` on a **short** path — opam is not long-path-aware.
[docs/dev.md](docs/dev.md) has the details and the known Windows traps (`ImageBase`/PATH
shadowing, symlink stubs).

### Build

```sh
dune build
dune test   # 612 unit tests + the Protos tests in test/protos/
```

## Usage

Run a Protos source file (`.prs` = Protos source):

```sh
dune exec bin/main.exe -- examples/helloworld.prs
```

A program that uses the surface syntax (arithmetic, comparisons, logic, control flow) loads
**ProScript** — the bootstrap program — itself, in one line; the interpreter has no switch for it:

```prs
_eval _read _word proscript.prs _word proscript.prs
```

A relative path resolves against the directory of the file that reads it, and `_eval` drives the text from the directory of its path, so this is how a program
next to `proscript.prs` loads it, from any working directory.

A plain run prints only what the program printed, as it prints it. Add `--trace` for the full dump — the final
dictionary (`out.dict`) and the `_print` trace (`out.trace`) — or `--parse-dump` for the per-unit
parse tree. See [docs/dev.md](docs/dev.md) for all CLI flags and the tests.

Or start an interactive session (state persists across inputs):

```sh
dune exec bin/main.exe -- kernel/repl.prs
```

The REPL is itself a Protos program on coreutils, with no surface syntax. Load ProScript with
`_eval _read _word ../examples/proscript.prs _word ../examples/proscript.prs` (paths resolve against `kernel/`).
Exit with Ctrl-D/Ctrl-Z.

## Project outline

```
protos/
├── bin/main.ml          ← CLI entry point (run a file, flags)
├── lib/                 ← the interpreter
│   ├── types.ml         ← value & element model (ADT-heavy, exhaustive matching)
│   ├── lex.ml           ← tokeniser
│   ├── grammar.ml       ← runtime-extensible grammar (_pattern/_macro/_rule)
│   ├── parse.ml         ← unit parser driven by that grammar
│   ├── build.ml         ← macro values from tokens, pattern checks, rule install
│   ├── frame.ml         ← frame stack, depth limit, error context
│   ├── eval.ml          ← evaluation, activation, the top-level driver
│   ├── native.ml        ← the kernel ops as native macros
│   ├── defaults.ml      ← dict pre-fills and prelude boot
│   └── oracle.ml        ← dict / trace dumps for --trace and the unit tests
├── kernel/prelude.prs   ← binds every op `_name` as a rule over its native
├── examples/            ← .prs programs
│   ├── proscript.prs    ← the bootstrap: surface syntax built from the core
│   └── helloworld · helloworld-bare · bubblesort · quicksort · control · functions · matrix_mul ·
│       struct · ebnf-demo · regex-demo · numbers-demo · brainfck · calc (.prs), each pinned by
│       test/protos/examples.prs (helloworld-bare by its own `--bare` run)
├── test/
│   ├── unit/            ← Alcotest unit suite
│   └── protos/          ← self-checking Protos tests, one file per layer (dune test gate)
├── docs/                ← durable docs (behaviour, architecture, decisions, proscript, dev)
├── backlog/             ← the kanban: backlog.md is the board, T-NNN-*.md the tickets
└── artefacts/           ← ephemeral per-sprint working docs (sprint file, specs, decisions)
```

## Contributing

Developers and AI agents: start with [AGENTS.md](./AGENTS.md) for project structure, code
style, and conventions. Known gaps and deliberately deferred work live on the board —
[backlog/backlog.md](./backlog/backlog.md), with one ticket file each next to it. Settled
design decisions are indexed in [docs/decisions.md](./docs/decisions.md), their reasoning in
the sprint that settled them.
