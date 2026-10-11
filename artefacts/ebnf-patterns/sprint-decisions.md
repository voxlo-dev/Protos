# Decisions — sprint ebnf-patterns

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0095 — A list or a key value is a pattern element; `_bindraw` keeps a bare word as its key

- **Ticket:** none — settled in `spec_ebnf-patterns`

ADR 0077 lets an element's value decide its `pelem`: string → terminal, `NT` → slot, `Pat` →
splice. A rule that collects its elements (`_rep _collect _bind E`) holds them as a list, and a
list was a RunError — so a pattern could not be built back from what a rule had gathered. And a
bare word inside an EBNF scope should be a slot, but every value slot derefs a key, so the word
never reached the rule as a name.

Decided: a non-string sequence splices its elements in order (recursively, empty contributes
nothing), and a `Key` *value* is the plain slot it names. A bare key *node* in a pattern block
still derefs once first, so `_pattern L R _end` keeps splicing what `L` holds — the change is
additive, every former case was an error. The deref is skipped by a new read mode, `Raw`
(`_bindraw`, sort nil), beside Plain/Defer/Body: a mode, not a sort, because what differs is
how the operand is read, and a sort would have leaked a new element tag into collected lists.

A key returned from a rule is still dereffed in value position (the result register is
permissive), so keys travel inside lists or raw slots, not as bare results.

## 0096 — `_bind* _get X` names a slot at eval time

- **Ticket:** none — settled in `spec_ebnf-patterns`

A bind keyword takes its name literally from the next token, deliberately: an expression there
would let an installed nud rule shadow a slot name. An EBNF modifier (`defer X`) has the name
only as a captured key, so it could not build the slot.

Decided: `_get` behind any bind keyword (also behind a `_collect` chain) makes the name an
operand, evaluated to a key (`Mkslot`); anything else is a RunError. `_get` is built in ahead of
the grammar, so no rule can shadow it, and it mirrors `_store _get VAR` — the existing spelling
for "the key this holds". A general expression in name position stays refused.

## 0097 — A `_rep` body may be terminals only; a terminal-led body gates on its lead

- **Ticket:** none — settled in `spec_ebnf-patterns`

`_rep` demanded a collect slot so that every iteration makes progress. A terminal consumes a token
just as well, and EBNF's `{ " ! " }` needs exactly that. Allowing it exposed a second defect: a
terminal-led `_rep` ending a pattern iterated on any next token, across the newline, and failed
on the following line.

Decided: the body needs a slot or a terminal (an empty body stays a BuildError), and a
terminal-led body iterates only when its lead terminal comes next — the positive gate `_opt`
already uses. Error cases move from "expected `,`" to "expected the stop terminal"; no accepted
input changes.

## 0098 — The EBNF scope lives in Protos, not in the core

- **Ticket:** none — settled in `spec_ebnf-patterns`; the core alternative is `T-045`

EBNF needs `( )`, `[ ]`, `{ }`, `"` — all ProScript heads with indistinguishable shapes, so a
global import would shadow ProScript's grouping, lists and blocks.

Decided: `examples/ebnf.prs` scopes them with what exists. `ebnf … end` captures the source text
(`_quote`), installs the EBNF rules on top (the younger shadows, ADR 0093), drives the wrapped
text through `_exec` (live parse, §6.5) and `_unrule`s them again. No core mechanism for grammar
scoping, so the library stays a program; the price is a one-line, non-nesting scope whose
closing word cannot occur inside. A slot parsed under a grammar value would lift all three
limits and is `T-045`; alternation is `T-044`.

## 0099 — A relative path resolves against the running file

- **Ticket:** none — settled in a run on `ebnf-patterns` after ProScript started loading `ebnf.prs`

ADR 0051 resolved paths against the cwd: `_read` is a pure data op. That held while ProScript was
the only file anyone loaded. Once ProScript itself loads `ebnf.prs`, one relative path cannot be
right for every caller — a program run from the repo root, a corpus case run chdir'ed into its
dir, the unit tests in `_build/default/test` — and the whole corpus failed on `No such file`.

Decided: a relative `_read`/`_write` path resolves against the directory of the file whose stream
is being driven: the source file given to the interpreter, or — for `_exec` on a text `_read` from
a file — that file (the origin ADR 0061 already tracks). No file behind the stream (REPL, a plain
string) → the cwd. The base follows the *stream*, not the macro: ProScript's `import` body runs in
the importing program's stream, so `import " x.prs "` resolves next to the program. The
alternative, keeping the cwd and teaching each runner a working directory, fixes the runners and
leaves the next library with the same bug. Price: programs in `examples/` write `proscript.prs`
instead of `examples/proscript.prs`.

## 0100 — A corpus case loads ProScript itself; the runner knows no prelude

- **Ticket:** `T-013` — settled in `spec_test-setup`

The corpus runner prepended `examples/proscript.prs` to every case carrying a `+proscript`
marker, through a path constant in `bin/main.ml` — the last place the interpreter privileged one
program after ADR 0058 removed `--prelude`. The long-term goal is a Protos that is built and tested
without any reference to ProScript.

Decided: a case that speaks ProScript loads it in its own `in.src`, with
`_read PRS _word ../../examples/proscript.prs` · `_exec PRS` · `_del PRS`. ADR 0099 resolves the
path against the case, so the same text works from the repo root and from dune's `_build`. The
`_del` keeps ProScript's source out of `out.dict`, which leaves every expected file byte-identical
(tried on two cases before deciding). The alternatives were a per-case runner config, which keeps
the runner aware of preludes, and the two-line form `corpus/word-selfload` uses, which embeds
~16 KB of source in 48 dicts and re-blesses them on every ProScript edit. Price: three lines of
boilerplate per case, and the case's line numbers shift by three.
