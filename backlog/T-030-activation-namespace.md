# T-030 — Activation namespaces in the core

- **Summary:** Build ADR 0101 in the core — a rule activation holds its slots in its own namespace, `_scope … _end` + `_local` declare, reads and writes resolve innermost-out to the dict, and code bound through a slot runs at its call site
- **Category:** feature
- **Importance:** high
- **Effort:** L
- **Depends on:** none

## Why

Every key a body writes lives in the one global dict, so an inner activation clobbers the outer
one. Measured on `main` `7c5709b` with ProScript loaded: nested `while` silently runs its outer
loop once, nested `for` dies with `sequence index 3 out of range`, and a recursive factorial
keeping `N` in a scratch key returns 16 for 5!. ADR 0101 settles the model. The reasoning and
the rejected alternatives are in `artefacts/activation-scope/sprint-decisions.md`.

## What

The core mechanism only. ProScript uses it in `T-031`, and the core must not know ProScript.

- **Activation namespace:** every rule activation binds its slots into a namespace of its own,
  pushed before the bind step writes and popped with the activation. It has no syntax, and
  nothing but slots is written there.
- **`_scope … _end`:** runs its units inside a new scope. **`_local K v`** declares `K` in the
  innermost *scope* (activation namespaces are skipped) and yields `v`. A target from `_get`
  works as it does for `_store` (ADR 0096).
- **Resolution:** a read and a `_store` search innermost-out over scopes and activation
  namespaces, then the dict. A write lands where the key already lives, else in the dict. The
  other dict ops (`_del`, the `_while*` keys, `_setnth`'s write-back, …) follow the same rule.
- **Call-site code:** a macro bound through a `macro`/`defer`/`body` slot remembers the
  namespace current at the bind step, and `_exec`/`run` of it runs there. A rule's own body
  always runs in its activation, even when the macro reached `_rule` carrying a remembered
  namespace (ProScript's `rule … run` hands every body over through a `macro` slot).
- **Docs:** konzept §1.1 (frames carry bindings), §4.2, §5.4 (hygiene status) and the
  `docs/architecture.md` frame section describe the new model.

**Acceptance:**

- The four probes are corpus cases with the right result: nested `while` (0 1 0 1), nested
  `for`, a `for` inside a rule body inside a `for`, and a recursive macro whose state lives in
  `_local`/slots instead of a global rescue key (5! = 120).
- A core-only case shows each rule: a slot invisible after its activation, `_local` shadowing
  and expiring with its scope, a write-through to an outer local, a slot-bound block writing its
  call site's local while another rule runs it.
- `corpus/recursion` is rewritten for the new semantics, not re-blessed. Every other `out.dict`
  that moves is reviewed (`out.trace` must not move) before the bless is committed.
- Unit tests for the namespace stack in `frame`/`eval`. `dune test --force` green.

**Not in scope:** ProScript changes (`T-031`), functions (`T-032`), places (`T-014`).

## Links

ADR 0101, `lib/frame.ml`, `lib/eval.ml`, konzept §1.1, §4.2, §5.4, `corpus/recursion`. Related:
`T-031`, `T-032`, `T-014`, `T-036`.
