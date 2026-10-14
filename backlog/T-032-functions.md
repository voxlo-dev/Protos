# T-032 — Functions: parameters and locality

- **Summary:** The last missing ProScript feature — the return half stands since ADR 0073; parameters and locality are missing, and both fall out of the scope decision
- **Category:** feature
- **Importance:** high
- **Effort:** L
- **Depends on:** `T-030`

## Why

A macro is almost a function already: it is a value, it is activated, it gets a frame, and **it
yields a value** — ADR 0073/0087 settled the return half. Exactly two things are missing:

- **Parameters.** A call passes arguments through fixed global keys today — the same collision
  `T-030` describes, only at the call site.
- **Locality.** Without it no function can call itself, and two calls of the same function in
  one expression interfere.

So this is not a standalone language feature but the harvest of `T-030`: once an activation has
a namespace, a function is a macro plus parameter names plus the result value that already
exists. A multi-line definition is no obstacle — `{ … }` reads a body of units (ADR 0085).

## What

Functions as ProScript surface: definition with named parameters, call with arguments, local
names in the body, result = value of the last unit that has one (ADR 0073/0087, unchanged).

Open, and part of the work:

- Whether parameter binding is a special case of slot binding or a mechanism of its own — a rule
  already binds its slots "like parameters", only globally. If `T-030` gives only *rule*
  activations a namespace, a function may simply be a rule: its call syntax is its pattern, its
  parameters are its slots.
- Whether a function is a value like a macro (then passing and returning functions comes free)
  and what that means for `_typeof`.
- Recursion as the acceptance criterion: a recursive function that terminates **without** shared
  global state, the test `corpus/recursion` deliberately does not pose today. The measured
  baseline: a recursive factorial macro with a scratch key returns 16 for 5!.

**Not in scope:** closures and lexical resolution, unless `T-030` decides for them.

## User story

As a ProScript user, I want to write a function with parameters and call it recursively, without
inventing global helper keys and `TEMP` rescues.

## Links

ADR 0073/0087 (return value), ADR 0074/0076 (the meta layer is the expression layer), ADR 0085.
Related: `T-030` (prerequisite), `T-031` (surface).
