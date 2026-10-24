# T-045 — A slot parsed under another grammar

- **Summary:** A sub-language (EBNF, a DSL) can only be scoped today by capturing raw text with `_quote` and driving it through `_exec` while its rules shadow the host's — decide whether a slot can name the grammar its contents parse under (`_bindin G X`)
- **Category:** decision
- **Importance:** medium
- **Effort:** L
- **Depends on:** none

## Why

`examples/ebnf.prs` scopes its rules with what exists: `_quote` captures the source text, the
scope macro installs the EBNF rules on top of the host grammar (the younger shadows, ADR 0093),
drives the text through `_exec` (live parse, §6.5) and `_unrule`s them again. It works, and it
shows the limits:

- `_quote` does not nest and ends at the first closing delimiter — `ebnf < … < X > … >` is
  impossible, and the delimiter may not occur inside.
- The host's rules stay active underneath: a host led operator can still fold inside the scope,
  which is why `<`/`>` (ProScript comparisons) cannot be the delimiters.
- The text is re-lexed and re-parsed at runtime, and parse errors point into a synthesised
  `_exec` stream.

Grammar versions are already persistent snapshots (§3.1, O(1)) and a macro already carries one
(`cap`), so a grammar as a value is close at hand.

## What

Decide whether a slot can carry the grammar its contents are parsed under — parse stays pure,
the inner grammar is exactly the sub-language (no host rules, no conflicts), nesting comes free.
Open: how a program gets hold of a grammar value (snapshot the current one, build one from rule
values), whether the inner grammar may extend the host's or replaces it, and how this relates to
`T-004` (live macro bodies) and `_exec` on a string, which parses under the current grammar (ADR 0053).

A runtime sibling of the same idea: `_parse <grammar> <string>` parses a text explicitly under a
named ruleset. It would replace `ebnf.prs`'s `_quote` + `_exec` + `_unrule` drive, and inside a
literal rule a parse error could simply decline. Needs the same grammar values, plus token groups
that belong to the ruleset rather than being global.

## Links

`examples/ebnf.prs`, konzept §3.1, §5.1, §6.5. Related: `T-004`, `T-044`, `T-058`
(why `_parse` is not the tool for number literals).
