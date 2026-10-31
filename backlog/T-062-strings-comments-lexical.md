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

- Decide whether ProScript's string, char and comment literals move to lexical rules.
- If so, what `_quote` remains for (macro bodies, raw-text slots) or whether it shrinks.
- How a token that crosses `\n` interacts with the unit boundary (ADR 0079) and line numbers.
- The existing string/comment corpus cases stay green.

## Links

ADR 0129, 0130, `T-058`, konzept §3.4a, `examples/proscript.prs`.
