# T-079 — `__bootstrap__` as the interpreter's only grammar

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Replace the ~18 interpreter syntax words of ADR 0161 by one, `__bootstrap__ KEYWORD NATIVE`, which activates the rule "KEYWORD + the native's own pattern" at the tightest precedence; the reader forms become native macros that carry their signature as a pattern value
- **Category:** decision
- **Importance:** low
- **Effort:** S
- **Depends on:** `T-038`

## Why

After ADR 0161 the interpreter still knows the reader forms as syntax (`__macro__ … __end__`,
`__word__`, the pattern blocks, the slot builders, `__rule__`, `__activate__`). Their reading
rules differ only in their slots: one raw token (`_bind N`, `_word T`), a body up to the balancing
`_end` (`_macro`), an element sequence up to `_end` (`_pattern`), values (`_rule`, `_activate`).
Each of those is a pattern. If a native macro carries its pattern, one word installs any of them,
and the interpreter's grammar is a single rule.

The first form considered, `__bootstrap__ KEYWORD KEY MACRO` with arity 1, does not reach `_rule`
(three operands) and cannot express the different slot modes; the native's own pattern solves
both. A slot name is not needed: a native body gets its slot values in order (ADR 0157, 0161).

## What

Decide whether to adopt it, then:

- `__bootstrap__ K N` reads `K` as a raw token and `N` as a key, and activates `K` + `N`'s pattern
  at the tightest precedence with `N` as body, reduced without a frame.
- The reader forms become native macros with a pre-built pattern: `__WORD__`, `__BIND__` (and its
  sorts), `__COLLECT__`, `__BINDIN__`, `__PATTERN__`/`__OPT__`/`__REP__`/`__ALT__`
  (`_rep _collect _bind E _end`, then `_end`), `__MACRO__`, `__RULE__`, `__RULERIGHT__`,
  `__ACTIVATE__`.
- `core.prs` opens with ~18 `__bootstrap__` lines for the meta words. The ~45 ops stay ordinary
  `_activate _rule TIGHT …` lines, so their pattern and precedence remain Protos code.
  `__bootstrap__ _add __ADD__` would work but moves the op's signature back into OCaml.

Retrofit after `T-038`: `core.prs`'s first lines and the reader's special-form table change,
nothing above it does. The slot modes stay interpreter knowledge, held in a table of values
rather than in the grammar.

**Open:** whether the pattern blocks and `_macro` read correctly as rules depends on the same
spike `T-038` runs for `_macro` (a macro literal built once per site with its parse cache).

## Links

ADR 0157, 0161. `T-038`. `artefacts/minimal-kernel/kernel-review.md` §2 (special forms).
