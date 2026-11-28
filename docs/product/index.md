# Protos — Product Docs

<!-- template: ~/.agents/project_TEMPLATE/docs/product/index.md -->

Protos is a self-extending rewriting language: a tiny kernel of natives, grown at runtime into a surface
language of your own through rules. These pages are for people writing Protos programs.

## Running a program

```text
protos FILE                  drive the prelude, then FILE
protos --bare FILE           drive FILE on the kernel alone
protos --prelude PATH FILE   drive PATH instead of the prelude
protos --max-depth N FILE    set the frame depth limit (default 10000)
```

From a checkout, `protos` is `dune exec bin/main.exe --`. A run prints what the program prints and
exits 0; an uncaught error prints `KIND: MESSAGE WHERE` on stderr and exits 1. The REPL is a program:
`dune exec bin/main.exe -- kernel/repl.prs`.

## Layers

A program runs on a stack of layers, each ordinary Protos code over the one below. A program loads what
it needs itself:

| Layer | Source | What loading it takes | Reference |
| --- | --- | --- | --- |
| Kernel natives | the interpreter | nothing — under `--bare` it is all there is | [0 — kernel natives](reference/0-kernel-natives.md) |
| Prelude | `kernel/prelude.prs` | nothing — driven before every program | [1 — prelude](reference/1-prelude.md) |
| coreutils | `kernel/coreutils.prs` | `_coreutils` | [2 — coreutils](reference/2-coreutils.md) |
| Notation modules | `kernel/ebnf.prs`, `kernel/regex.prs`, `kernel/numbers.prs` | `_coreutils`, then `_import _word PATH` | [3 — notation modules](reference/3-modules.md) |
| ProScript | `examples/proscript.prs` | `_coreutils`, then `_import _word PATH` | [4 — ProScript](reference/4-proscript.md) |

A ProScript program starts with:

```text
_coreutils
_import _word ../examples/proscript.prs
print "Hello, world"
```

The path is relative to the program file — here a program in a folder next to `examples/`.

## Pages

- **[Tutorial — Build a ProScript](tutorials/proscript.md)** — start here: a small ProScript built
  step by step in the REPL, from one rule to functions, ending as `examples/proscript-demo.prs`.
- **Reference** — every word of every layer: its form, operands, result and an example that runs.
  Start at the layer you write in; each page links to the natives the words stand on.
