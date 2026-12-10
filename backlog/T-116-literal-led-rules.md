# T-116 — A rule led by a typed literal

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A rule must start with a terminal (nud) or a slot and a terminal (led), so a token whose lexical action yields a value can never become a statement; let a rule be led by a literal of a given sort, so a mixed-in language line runs at run time without a keyword
- **Category:** feature
- **Importance:** medium
- **Effort:** L
- **Depends on:** `T-061`

## Why

`examples/brainfck-mixed.prs` mixes Brainf*ck lines into ProScript without `bf … end`. It works only
through a workaround: a split rule cuts the first char of a column-0 line, and one rule per possible
first char (`+ < > . ,`) captures the line's text with `_cap … _rep _notword EOL`. So a Brainf*ck line
cannot be indented (no BOL there), cannot start with `-` or `[` (those heads are ProScript's prefix minus
and list literal), and a ProScript line in column 0 cannot start with those five chars (`++X`).

The direct approach, a lexical rule over the whole line whose action runs the program, is wrong by
design: an action runs at parse time and its result is remembered per rule and text, so a repeated line
runs once and a line in a function body runs when the body is parsed, not when it is called. The action
may yield the parsed program as a value (pure, cache-safe); what is missing is a rule that turns that
literal into a statement.

## What

- A pattern may start with a slot of a sort that only a literal can fill (e.g. a user type from
  `T-061`, so ordinary lists are not caught); the kernel decides it as a nud on that literal.
- `examples/brainfck-mixed.prs` drops the per-char rules: one lexical rule yields a Brainf*ck program
  value, one rule led by it runs it; indented lines and lines starting with `-`/`[` work.

## Links

Depends on `T-061` for a dedicated sort; the mixing example is a social-media hook, so its limits matter.
