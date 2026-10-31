# T-063 — One pattern algebra for both layers

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Lexical and parse patterns are two value kinds with two sets of build-time checks; decide whether one pattern value, split only by `_rule`/`_lexrule`, carries a symmetric kernel of atoms and combinators, with `_opt`, `_quote` and character sets as grammar-level sugar
- **Category:** decision
- **Importance:** medium
- **Effort:** M
- **Depends on:** `T-058`

## Why

`T-058` gave lexical patterns their own value (`Lex`) beside `Pat`. `_pattern`/`_opt`/`_rep`/`_alt`
pick the kind from their content, and the syntactic checks run eagerly at `_pattern`. So the same
notation builds two values that do not meet. A `regex.prs` (`T-059`) and `ebnf.prs` would produce
values usable in one layer only, and the kernel keeps ops that a grammar could define. That count
is what `T-036` cuts, so this belongs before it. It should be settled before `T-059`, which would
otherwise build on the split values.

## What

The question to settle, with the shape worked out in the `lexical-rules` sprint:

- **One pattern value.** The checks move to installation: `_rule` translates the value into parser
  elements, `_lexrule`/`_lexsplit` into lexical ones, and each rejects what its layer has no meaning
  for. The two internal element types stay apart, so exhaustive matching holds. The cost is that a
  shape error surfaces at install time, not at `_pattern`.
- **A symmetric kernel:**

  | Level | positive | negative |
  | --- | --- | --- |
  | character (lexer) | `_chars S` | `_notchars S` |
  | token (parser) | a string / `_word w` | `_notword W` (any token outside a set) |

  - The combinators are sequence (`_pattern`), `_alt`, `_rep` and `_cap`. `_alt` is the union of
    sequences, so it cannot be built from atoms.
  - Slots (`_bind*`, `_bindraw` included) stay parser-only. A slot among characters would call the
    parser from inside chunking.
- **Candidates for grammar-level sugar:**
  - `_opt P` = `_alt` of P and an empty branch.
  - `_quote O X C` = `O _cap X _rep _notword C _end C`. This needs `_cap` in parse rules, binding
    Σ (sep ^ raw) of its span. `_notword` also has to cross newlines. It is open what becomes of
    `_quote`'s edge trimming.
  - Character sets as an `_alt` of single characters, which needs splicing a list of lexical
    elements, today a `BuildError`.
  - `_bindraw` stays: it is a binding mode, not text.
- **Interplay:** `T-062` turns strings and comments into lexical rules, which leaves `_quote` with
  few users. Decide which of the candidates `T-036` treats as kernel and which as grammar.

## Links

ADR 0129–0134, `T-036`, `T-059`, `T-062`, `T-045`.
