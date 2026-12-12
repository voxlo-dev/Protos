# Behaviour — Protos

The rulebook of the shipped language: what a Protos program means, layer by layer, in present-tense
rules. Rationale lives in `docs/decisions.md`, interpreter structure in `docs/architecture.md`. Template:
`~/.agents/project_TEMPLATE/docs/behaviour.md`.

## Layers

A program runs on a stack of layers; each is ordinary Protos code over the one below, and nothing in a
higher layer is known to a lower one.

| Layer | Source | Loaded | Rules |
| --- | --- | --- | --- |
| Kernel machine | the interpreter | always | [machine](behaviour/machine.md), [parsing](behaviour/parsing.md) |
| Prelude | `kernel/prelude.prs` | before every program | [prelude](behaviour/prelude.md) |
| coreutils | `kernel/coreutils.prs` | on demand, `_coreutils` | [coreutils](behaviour/coreutils.md) |
| Notation modules | `kernel/ebnf.prs`, `kernel/regex.prs`, `kernel/numbers.prs` | on demand, `_import` | [notations](behaviour/notations.md) |
| Languages | `examples/proscript.prs`, a program's own | by the program | [ProScript](behaviour/proscript.md) |

- A layer imports only downward: a notation module needs coreutils, ProScript needs coreutils and the
  notations, the prelude and the kernel need nothing.
- No layer is a switch of the interpreter: a program loads coreutils, a module or a language itself.
- Every word a layer below a language defines starts with `_`, so a language keeps the plain words.

## Running

- `protos FILE` drives the prelude, then FILE, as the top level; relative paths in FILE resolve
  against its directory. What the program prints goes to stdout as it prints it. The run ends with
  exit code 0, or prints an uncaught error to stderr as `KIND: MESSAGE WHERE` and exits 1.
- `--bare` skips the prelude: only `__bootstrap__` parses. `--prelude PATH` drives PATH instead of
  `kernel/prelude.prs`.
- `--max-depth N` sets the frame depth limit (default 10000); exceeding it is a RunError.
- `--trace` prints the dict and the printed text after the run, `--parse-dump` every unit's parse
  tree; either replaces the streamed output.
- The REPL is the program `kernel/repl.prs`: each input runs by `_eval` against the persisting dict
  and grammar on the kernel alone (no surface grammar); its value is echoed unless it is the value
  `_print` printed last; an input whose ParseError waits for a closing terminal takes the next line
  and runs again from its start; a blank input is skipped; the end of stdin ends it.
- `kernel/test.prs` is a coreutils module for self-checking tests: `_test NAME M`, `_expect A E`,
  `_expect_error KIND M`, `_report NAME`, and `_output M`, the text M prints, collected through `_SINK`
  instead of streamed (captures nest; a caught error from M is thrown on); a passing test prints nothing, `_report` prints
  `NAME: P/T passed` and ends a red file with exit 1.
