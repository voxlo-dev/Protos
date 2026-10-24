# T-058 — Lexical rules: a regular grammar level below the token

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Rules cannot look inside a token, so `numbers.prs` scans a literal's text by hand; lexical rules — sequences, options and runs over character classes, longest match — would define a token's extent *and* structure as grammar, unifying token groups, the literal extent and `_lead`
- **Category:** decision
- **Importance:** medium
- **Effort:** L
- **Depends on:** none

## Why

`T-039` moved number literals out of the kernel, but only halfway:

- The **structure** of a literal is a hand-written imperative scanner in `examples/numbers.prs`
  (character loops, digit values, separator state) — about 150 lines for what is a regular
  language.
- The **extent** is still kernel knowledge: `Lex.literal_end` knows that `.digit` and `e±digit`
  continue a digit-led chunk.
- The parsing layer cannot help: a literal is one token, and a Pratt rule's head is a terminal,
  not a character class (`0x1F`: after `0x`, letters are digits; `e` is an exponent or a hex digit).

Token groups (`T-056`) are already a degenerate lexical grammar — `_tokengroup` is "a run of a
class", `_tokensingle` "one character of a class". Numbers, strings and comments are regular
languages; the natural tool is a regular grammar over characters, not the token-level parser.
The same gap makes `numbers.prs` hard to move into core instructions (`T-053`, `T-036`): an
imperative scanner written in raw `_` ops roughly doubles, a declarative rule stays short in any
surface.

## What

Decide whether Protos gets lexical rules, and their shape:

- Elements over characters: a class, a run of a class, a literal character sequence, `_opt` /
  `_rep` reused; longest match (maximal munch) decides the token's extent.
- Captures bind parts of the match (integer part, fraction, exponent), so a literal rule's action
  receives structure instead of raw text — `numbers.prs` shrinks to the actions (a small fold
  stays for hex/binary digit values).
- What they replace: `literal_end` leaves the kernel; `_tokengroup` / `_tokensingle` and `_lead`
  either become special cases or stay as sugar over them.
- Decided together with `T-057`: whether `_lead` stays at all, and whether lexical rules make
  `_glued` unnecessary for the adjacency cases (`a.b`, `x++`).
- Open: how they interact with `T-056`'s re-chunking of unread text, the youngest-wins rule for
  overlapping character sets, and parse-time folding/memo (ADR 0124).

Alternatives weighed in the token-groups sprint and rejected for numbers: sub-chunking a
digit-led token into the host grammar (`_leadtokengroup` — tokens collide with host operators,
needs `_glued`, loses the fold) and `_parse <ruleset> <string>` (right tool for sub-languages, see
`T-045`, but a Pratt parser over single-character tokens for a regular language).

## Links

`T-039` (numbers as grammar), `T-056` (token groups), `T-045` (`_parse` variant), `T-053` /
`T-036` (numbers in core instructions), `T-059` (`regex.prs`), `lib/lex.ml` (`literal_end`),
`examples/numbers.prs`.
