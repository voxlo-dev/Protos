# T-112 — Open a ruleset and write rules into it without activating them

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Let a program open a ruleset, write rules into it with the normal `rule` (and `T-111`'s lexical) forms without activating them, nest and reopen such sets, and use the result as a grammar for `_bindin` — in coreutils or ProScript, whichever layer it fits
- **Category:** feature
- **Importance:** medium
- **Effort:** L
- **Depends on:** `T-111` (for lexical rules in the set; the syntax half stands alone)

## Why

coreutils' ruleset manager files every rule it is given, and `_set` always activates it in the
host. A sub-language read through `_bindin` needs the opposite: rules that exist only as a list
and that the host never sees. Today a program builds that list by hand from core constructors
(`_rule 2 ebnf … end { … }`, `BF_G = [ … ]` in `examples/brainfck.prs`), so ProScript's `rule`
cannot be used for a sub-language at all, and there is no word that hands out a ruleset's rules
as a grammar.

## What

- A way to open a named ruleset for writing, during which ProScript's `rule` (and the lexical
  forms) build their rule and file it there instead of activating it; closing it brings back
  normal `rule`.
- **Recursive:** a set may be opened while another is open, a rule lands in the innermost, and a
  set may hold a nested set's rules (a sub-language inside a sub-language).
- **Additive:** reopening an existing set adds to it rather than replacing it; several files or
  sections may contribute to one set.
- The set's rules are reachable as a grammar value, so `_bindin SET X` (and a ProScript form over
  it) reads a slot under exactly that set; activating a set on demand stays possible.
- Decide where it lives: a coreutils word beside `_ruleset`/`_unload` that every language can use,
  or a ProScript form on top of it — recorded as a decision.
- `examples/brainfck.prs` writes its grammar with ProScript `rule` inside such a set; covered in
  `test/protos/coreutils.prs` or `proscript-fn.prs`.
