# T-039 — Numbers as grammar: the tokenizer stops classifying

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** The tokenizer still decides what a number is; it could emit only words, with a nud rule in `core.prs` recognising numbers — then even the number grammar is written in Protos
- **Category:** decision
- **Importance:** low
- **Effort:** M
- **Depends on:** `T-036`

## Why

After `T-036` the reader is the last place where the interpreter holds a piece of *surface*
grammar: `Lex.classify_chunk` matches the number form (decimal, float, exponent, hex) and turns a
chunk into `TNum`. Everything else a program reads — strings, comments, operators, blocks — is
grammar a program installs. Moving numbers out too would make the reader purely lexical
(whitespace chunking only) and let a program define its own literal forms (`1_000`, binary,
units).

It is deliberately separate from `T-036` because the costs are of a different kind:

- **Bootstrap order.** `core.prs` needs numbers before it can define anything — rule precedences
  are numbers. Either the kernel keeps a minimal number form for the bootstrap, or precedences
  get another spelling.
- **Hot path.** Every numeric literal would go through a rule activation instead of being a token
  kind; the reader is the hottest code there is.
- **Conversion stays native.** Text → number is a δ-rule either way; only the *recognition*
  moves.

## What

Decide whether number recognition leaves the tokenizer:

- **Keep it** in the kernel and record why (bootstrap, speed) — the honest default.
- **Move it** to a `core.prs` nud over words, with a kernel-side conversion primitive and an
  answer to the bootstrap-order problem.
- **Split:** the kernel recognises a minimal form (decimal integers), `core.prs` adds the rest.

## Links

Settled as **split** (ADR 0123–0125, superseding 0117's keep): the kernel reads `digit+`, and
`numbers.prs` builds the rest through `_lead` literal rules. Spec:
`artefacts/token-groups/spec_numbers.md`.

`T-036`, `T-037`/`T-038`. `lib/lex.ml` (`num_of_chunk`), konzept §1.3, T-012's number grammar.
