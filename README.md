# Protos

**Protos** (Greek *πρῶτος*, "the first") is a language that starts with almost nothing: its parser
knows exactly one word, `__bootstrap__`, and the interpreter offers a few dozen native functions.
Everything else is written in Protos itself, at runtime. Operators, loops, functions, string
literals and comments are rules a program adds, each usable on the very next line.

Because no syntax is built in, none is fixed. The same interpreter runs C-like code, EBNF and regex
notations, a [calculator language](examples/calcscript.prs) or Brainfuck, and a program can hand a section of itself to a
different grammar halfway through.

How it came to be, from one word to these languages: [the video (11 min)](https://youtu.be/Zi4AuOq3_Yo).

![factorial as a new ! operator in the Protos REPL](docs/media/factorial.gif)

This REPL session loads **ProScript**, a surface language written in Protos
(`examples/proscript.prs`), defines a function, turns it into a new postfix operator `N !` and
uses it on the very next line; [`examples/factorial.prs`](examples/factorial.prs) is the same program as a file.

## Documentation

- **[Tutorial: Build a ProScript](docs/product/tutorials/proscript.md).** Start here: a small
  language built step by step in the REPL, from one rule to functions.
- **[Reference](docs/product/index.md).** Every word of every layer: kernel natives, prelude,
  coreutils, the notation modules, ProScript.
- **[Examples](examples/).** Programs that each show one idea, from `helloworld.prs` to a
  Brainfuck takeover (`brainfck.prs`) and a ruleset that turns ProScript into Brainfuck and back (`brainfck-mixed.prs`).

## Installation

Protos needs OCaml 5.x with `opam` and `dune`, plus `alcotest` for the tests.

### Linux

```sh
# Debian/Ubuntu: apt install opam   |  Fedora: dnf install opam  |  Arch: pacman -S opam
opam init                    # once per machine
opam switch create proto 5.5.0
eval $(opam env)
opam install dune alcotest
```

### Windows

opam has native Windows support (winget, or the installer from ocaml.org) and brings its own
Cygwin/mingw toolchain.

```powershell
winget install OCaml.opam
opam init                    # once per machine, answer yes to the Cygwin setup
opam switch create proto 5.5.0
opam install dune alcotest
```

Two directories must be on `PATH`: `<opam-root>\proto\bin` and `<opam-root>\.cygwin\root\bin`
(the mingw linker). Keep `<opam-root>` on a short path, since opam is not long-path-aware.
[docs/dev.md](docs/dev.md) covers the known Windows traps.

### Build

```sh
dune build
dune test    # unit tests and the self-checking Protos tests
```

## Running

```sh
dune exec bin/main.exe -- examples/helloworld.prs          # a program
dune exec bin/main.exe -- kernel/repl.prs                  # the REPL
dune exec bin/main.exe -- --bare examples/helloworld-bare.prs   # on the kernel alone
```

A run prints what the program prints. A relative path inside a program resolves against that
program's own directory, so `_import _word proscript.prs` works from any working directory. In the
REPL, which already has coreutils, load ProScript with `_import _word ../examples/proscript.prs`; Ctrl-D
(Ctrl-Z on Windows) quits. Debug flags are in [docs/dev.md](docs/dev.md).

## Project layout

```
protos/
├── bin/          ← the command-line entry point
├── lib/          ← the interpreter (OCaml)
├── kernel/       ← the layers in Protos: prelude, coreutils, notation modules, REPL, test framework
├── examples/     ← example programs, ProScript and its tutorial demo
├── test/         ← unit tests and self-checking Protos tests
├── docs/         ← product docs, language rules, architecture, decisions, dev setup
├── backlog/      ← open work, one ticket per file
└── artefacts/    ← per-sprint working docs
```

## Contributing

Developers and AI agents start with [AGENTS.md](AGENTS.md): structure, code style, conventions and
where each doc lives. Open work is on [backlog/backlog.md](backlog/backlog.md), settled design
decisions in [docs/decisions.md](docs/decisions.md).

## License

[MIT](LICENSE)
