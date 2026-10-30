# T-058 — Lexical rules: a regular grammar level below the token

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Chunking becomes a longest match over regular rules on characters with captures; `literal_end` and `_lead` leave the kernel, token groups become sugar over lexical rules
- **Category:** feature
- **Importance:** medium
- **Effort:** L
- **Depends on:** none

## Why

`T-039` moved number literals out of the kernel, but only halfway:

- The **structure** of a literal is a hand-written imperative scanner in `examples/numbers.prs`
  (character loops, digit values, separator state). That is about 150 lines for what is a regular
  language.
- The **extent** is still kernel knowledge: `Lex.literal_end` knows that `.digit` and `e±digit`
  continue a digit-led chunk.
- The parsing layer cannot help. A literal is one token, and a Pratt rule's head is a terminal,
  not a character class (`0x1F`: after `0x`, letters are digits; `e` is an exponent or a hex digit).

Token groups (`T-056`) are already a degenerate lexical grammar. The same gap makes `numbers.prs`
hard to move into core instructions (`T-053`, `T-036`): an imperative scanner in raw `_` ops
roughly doubles, while a declarative rule stays short in any surface.

## What

The shape is settled (ADR 0129, 0130). Build it:

- Lexical rules over characters: a class, a literal character sequence, `_opt`/`_rep`/`_alt`
  reused. Chunking is the longest match over the live lexical rules.
- Captures bind parts of a match (integer part, fraction, exponent), so the action receives
  structure. The action keeps ADR 0124's contract: pure, memoised, able to decline.
- A lexical rule is a rule: a grammar version, taken back by `_unrule`, re-chunking unread text as
  ADR 0118 does.
- Whitespace is matched only where a rule names it. With no match, the chunk falls back to the
  default, so the tokenizer still cannot fail.
- `literal_end` and `_lead` leave the kernel. `_tokengroup`/`_tokensingle` become sugar, and
  every existing group behaves as before (ProScript, `brainfck.prs`).
- `numbers.prs` moves onto lexical rules in raw elements (`T-059` later rewrites it in regex
  notation), and it reads every number form it reads today.

## Links

ADR 0129, 0130, `T-039`, `T-056`, `T-057`, `T-059`, `T-062`, `lib/lex.ml`, `examples/numbers.prs`.
