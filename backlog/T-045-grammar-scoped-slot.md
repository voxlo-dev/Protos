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

The direction is settled (ADR 0141, 0142):

- A grammar is a value. A slot `_bindin G X` parses its contents under exactly G, with no host
  rules, so nesting comes free. Host rules inside mean building G from a snapshot plus extension.
- `_parse L S` reads a runtime string under a rule or grammar value, declines like `_lexmatch`
  and replaces it.
- `ebnf … end` and `regex … end` move onto `_bindin`, and `toint`/`tofloat` onto `_parse`.

For the spec: how a program obtains a grammar value (snapshot, from rule values), whether it
carries lexical rules and re-chunks the slot's text, where the slot ends, what `_parse` returns
under a syntax grammar, and the relation to body captures (§3.2) and `_exec` on a string (ADR 0053).

## Links

`examples/ebnf.prs`, konzept §3.1, §5.1, §6.5. Related: `T-004`, `T-044`, `T-058`
(why `_parse` is not the tool for number literals).
