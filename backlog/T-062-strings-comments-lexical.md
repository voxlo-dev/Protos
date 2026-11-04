# T-062 — Strings and comments as lexical rules

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** ProScript's strings and comments are `_quote` rules at parse level with known quirks (`//` needs a space, `/* */` ends via tokens); with lexical rules crossing whitespace explicitly (ADR 0130) they could be regular rules — decide the move and what `_quote` is for afterwards
- **Category:** decision
- **Importance:** low
- **Effort:** M
- **Depends on:** `T-058`

## Why

String and comment literals are regular languages, but ProScript reads them through `_quote` on
tokens. That leaks token structure into them: `//` needs the space after it, and `/* */` ends at
the first `*/` token, not at the characters. ADR 0130 lets a lexical rule name whitespace, so
both could become lexical rules, but this sprint left them where they are.

## What

The direction is settled (ADR 0143, 0144):

- Lexical rules get a trivia mode, a match discarded like whitespace. ProScript's comments become
  trivia rules, and its string and char literals become lexical rules with actions.
- `_quote` leaves the kernel. ProScript offers a raw-text quote as an ordinary rule, and
  `ebnf.prs`'s quote-slot notation follows.

For the spec: whether trivia separates for `_glued` (`a/**/b`), how a match across `\n` meets the
unit boundary (ADR 0079) and line numbers, and the fallback for an unterminated string or comment.
The existing string/comment corpus cases stay green, and `//note` becomes a comment.

## Links

ADR 0129, 0130, `T-058`, konzept §3.4a, `examples/proscript.prs`.
