# T-042 — Diagnostics: warning channels and exception handling

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** The interpreter has no diagnostic channel: a younger rule silently shadows older ones (ADR 0093), and errors only abort; decide warning channels (shadowing their first user, others alongside) and how a program handles exceptions, then cut the build tickets
- **Category:** decision
- **Importance:** medium
- **Effort:** XL
- **Depends on:** `T-053`

## Why

ADR 0093 keeps redefinition silent: strict rejection breaks re-running a definition (`_import`
twice, a macro that runs twice), and ProScript's `PLUS_M` shadows `+` deliberately. A silent
shadow can still be a mistake — a DSL that reuses a head without meaning to. Shadowing is only
one case: the interpreter has no way at all to report something short of an error, and error
handling stops at `_catch`/`_throw` (§6.3) — there is no designed surface for how a program
meets the errors the interpreter raises.

## What

To be shaped before it is pulled — the questions it settles:

- **Warning channels:** whether there is one or several (by kind or severity), where they go
  (stderr, never mixed into `_print` output), how a program or language silences or redirects
  them, and whether the corpus pins them.
- **Shadowing** as the first warning: how an intended redefinition is marked (`_unrule` first,
  a marker, a ruleset-level setting).
- **Further warnings** worth having (candidates to collect while shaping).
- **Exception handling:** whether interpreter errors become catchable values, how that meets
  `_catch`/`_throw`, and what a language like ProScript builds on it (`try`).

Split into S–L build tickets once settled.

## Links

ADR 0093 · `docs/behaviour/parsing.md` (Heads and groups) · `lib/build.ml` (`install_rule`) · `T-040`, `T-053` (rulesets), `T-094`
(what the new corpus pins).
