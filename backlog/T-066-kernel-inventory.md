# T-066 — Kernel review: inventory, purpose and refactoring potential

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Review every core op and hard-coded parser keyword: irreducible, mechanism or policy, whether its purpose is single and clear, and where refactoring shrinks or clarifies the kernel; bring `T-036` up to date with sprints 1–3 and `T-017`
- **Category:** chore
- **Importance:** medium
- **Effort:** L
- **Depends on:** `T-017`

## Why

`T-036` was written before `pattern-elements`, `lexical-rules` and `grammar-values`. Since then
grammars are values, rules are inactive until `_activate`d (ADR 0152), `_quote` and `_unit` left
the kernel (ADR 0151), comments are `_lexskip` trivia (ADR 0149) and the number grammar moved
into `numbers.prs`. Parts of the ticket now argue about a kernel that no longer exists (its
comment and lexer-number bullets), and its "~35 keywords" is a count nobody has redone.

The kernel is no longer judged by size alone (ADR 0153). Minimality is weighed against usability
and understandability, and each op must have a single clear purpose. Splitting `_rule` from
`_activate` was such a call, and it made the kernel larger. A review that only asks "can this
move up?" misses the other direction.

## What

A review of the kernel as it is today, run by **Fable 5.2**. That is a deliberate exception: the
frontier class is otherwise never dispatched. The review delivers:

- **Inventory:** every core op and parser-known keyword, each marked **irreducible** (the parser
  needs it while reading), **mechanism** (computes, could be a dict-bound primitive) or
  **policy** (could be Protos code), with what blocks the move where something does.
- **Purpose check:** ops that carry more than one meaning (e.g. `_exec`'s macro/string split,
  §6.5; the loop ops as loop, branch and `break`, see `T-017`), and ops that overlap. Each
  finding comes with a proposed split or merge and its cost to the op count.
- **Refactoring potential:** places in `lib/` where duplication, special cases or module seams
  could be unified. That includes refactorings that shrink the kernel independently of the layer
  model. Each is rated by gain and risk.
- **`T-036` rewritten** to the present state: stale bullets dropped or restated, `T-017`'s
  outcome folded into its error row, the review's findings as input, open questions listed.

The result lands in `artefacts/minimal-kernel/` as working material for `T-036`, not as a
durable doc. Refactorings it proposes become tickets, not edits in this sprint.

## Links

`T-036`, `T-037`, `T-038`, `docs/architecture.md` (module map), konzept §1.4, §6, §10,
ADR 0143–0153.
