# T-116 — A rule led by a typed literal

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A rule must start with a terminal (nud) or a slot and a terminal (led), so a token whose lexical action yields a value can never become a statement; let a rule be led by a literal of a given sort, so a line of another notation runs at run time without a keyword
- **Category:** feature
- **Importance:** medium
- **Effort:** L
- **Depends on:** `T-061`

## Why

A lexical rule can turn a whole line of another notation into one token whose action yields a value —
e.g. a Brainf*ck line into its parsed program. Running that program needs a rule, and a rule must start
with a terminal (nud) or a slot and a terminal (led); a literal can never lead one. Running it in the
action instead is wrong by design: an action runs at parse time and its result is remembered per rule
and text, so a repeated line runs once and a line in a function body runs when the body is parsed, not
when it is called. A workaround that splits off a line's first char as a head terminal only works in
column 0 and for heads no other rule uses.

## What

- A pattern may start with a slot of a sort that only a literal can fill (e.g. a user type from
  `T-061`, so ordinary lists are not caught); the kernel decides it as a nud on that literal.
- A notation line lexed into one value-yielding token runs as a statement, indented or not.

## Links

Depends on `T-061` for a dedicated sort. Found while mixing ProScript and Brainf*ck (sprint `lambdas-types`).
