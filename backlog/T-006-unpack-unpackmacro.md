# T-006 — `_unpack` / `_unpackmacro` (token splicing)

- **Summary:** `_unpackmacro <key>` turns a token sequence into a macro value (nearly free); `_unpack <key>` feeds one back into the parser at runtime (risky, own ADR)
- **Category:** feature
- **Importance:** medium
- **Effort:** S (`_unpackmacro`) · L (`_unpack`)
- **Depends on:** none for `_unpackmacro`; `_unpack` needs an ADR of its own

## Why

Together with `_quote` these close the loop between the sequence type and `macro` — a program
could compute its own syntax, the self-extension thesis taken to its end. That is precisely the
observability §7.2 (Wand) and the triviality result are about.

**`_pack` is gone — do not resurrect it.** The original sketch had three parts, the first being
`_pack … _end` to collect quoted tokens into a string sequence. That is exactly what the `_quote`
pattern element does (sprint `sequences-types`, AD-8), and it does it *better*: `_quote` takes its
delimiters from the grammar, whereas `_pack` would have been a core head — one more pre-assigned
mechanism in a language whose thesis is that none should be. `_unword` fell with it: it only
existed to rebuild the number/word classification a tokenising collector would have thrown away.
What remains of it is string→number, which `_read` needs anyway and which is not a meta feature.

**Not a replacement for `_binddefer`:** `_binddefer` works at *parse* time on a
**precedence-delimited** slice — exactly what a raw token scan cannot do (konzept §3.4b:
`a and b or c`). `_unpackmacro` works at run time on a finished sequence. Different problems.

## What

Two halves with very different costs; **they must not be taken as one item**.

- `_unpackmacro` is now **nearly free**: strings and the `_word` unification both exist, and a
  macro already *is* a `tok list` — so this is a conversion, not a mechanism. One opcode.
  Nothing blocks it any more except deciding to spend the sprint.
- `_unpack` re-enters the **parser** at runtime and is the risky half: which grammar version
  applies, and §1.2 forbids a unit from influencing its own parse. Own ADR, not a feature.

## Links

Old `docs/backlog.md` item 6 ("BACKLOG 6"). ADR 0056/0059/0060 (`_word`), ADR 0041/0044
(`_quote`), konzept §1.2, §3.4b, §7.2. Related: `T-007`.
