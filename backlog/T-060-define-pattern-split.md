# T-060 — `define` splits its pattern at whitespace only

- **Summary:** `WORDS_M` cuts a `define` pattern at whitespace, but a call is chunked under the token groups — `define a<b = …` installs the one terminal `a<b`, which a call reading `a`, `<`, `b` never matches
- **Category:** bug
- **Importance:** medium
- **Effort:** S
- **Depends on:** none

## Why

Since ProScript declares token groups (ADR 0116/0121), the call site and the definition disagree
on where a token ends. Observed: `define X plus(Y) = { … }` and `define a<b = …` produce terminals
(`plus(Y)`, `a<b`) that no call can ever spell, so the function is unreachable without an error at
the `define`. Expected: the pattern splits exactly as the call will be chunked.

## What

- A `define` pattern splits into words by the same chunking a call gets — whitespace plus the
  live token groups.
- A parameter glued to punctuation (`plus(Y)`) becomes terminal + slot + terminal.
- The existing `define` corpus cases stay green; a new case pins a glued pattern.

## Links

`examples/proscript.prs` — `WORDS_M`, `CALL_PATTERN_M`, `DEFINE_M`. ADR 0106, ADR 0116, ADR 0121.
