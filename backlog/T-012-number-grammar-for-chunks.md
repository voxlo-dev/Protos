# T-012 — A digit-initial chunk should match a number *grammar*, not merely be attempted

- **Summary:** `Lex.classify_chunk` classifies on the first character alone, so `0044)` inside a comment is a fatal LexError; spell out the number form and match the chunk in full
- **Category:** feature
- **Importance:** medium
- **Effort:** S
- **Depends on:** none — but it needs a decision about what diagnosis is worth

## Why

`Lex.classify_chunk` classifies on the first character alone: digit ⇒ the chunk **must** parse as
a number, and anything else is a `LexError` with line:col. So `0044)` — a perfectly ordinary
thing to write inside a `/* … */` comment, whose text *is* tokenized (ADR 0047) — kills the load.
The rule is total and decidable at character one, which is why konzept §1.3 can state it in a
sentence.

Deferred because it buys ergonomics and costs diagnosis. Today `1O` (letter O), `1,5` and `0.5.2`
are an immediate lexical error *with a position*; afterwards they are key names, caught later as
`undefined key` without one — and under `_store` not caught at all, because a store creates the
key. Worth doing when the annoyance is real; the number form has to be written down in
`konzept.md` §1.3 either way, which is the actual work.

## What

Spell out the Protos number form and match the chunk against it in full. Matches ⇒ `TNum`,
otherwise `TWord`.

**No fallback-by-exception:** "try `int_of_string`, catch `Failure`" would define the number/word
boundary as *whatever the OCaml runtime happens to accept* — `int_of_string "1_000"` = 1000 —
which is neither ours nor specifiable. An explicit grammar is deterministic and closes that leak
too.

## Links

Old `docs/backlog.md` item 12 ("BACKLOG 12"). ADR 0047, konzept §1.3. Related: `T-008` — once
comments are grammar their text is tokenized *too*, so this stops being a comment-only irritation
and starts applying to every quoted span.
