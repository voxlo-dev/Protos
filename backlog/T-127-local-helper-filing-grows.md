# T-127 — A local helper is filed again on every call

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** A `define` inside a function is filed in the current ruleset and in coreutils' `_CU_ORDER` on every call, so both lists grow with every call of the function and keep rules long withdrawn; decide what filing a rule activated in a scope means
- **Category:** bug
- **Importance:** low
- **Effort:** S
- **Depends on:** none

## Why

Since `T-117` a `define` installs through `_set`, which activates the rule and appends it to the
current ruleset's list and to `_CU_ORDER`. A local helper is withdrawn when its call ends, but its
entries stay: quicksort n=600 on nested `define`s files 1 201 rules, a long-running loop files one
per call. The lists only grow; `_unload` and an import's suspend walk them.

## What

- Decide whether a rule activated in a scope is filed at all, filed once per site, or unfiled when
  its scope closes (relates to `T-118`, which scope an installing form activates in).
- The lists no longer grow with the number of calls.
