# Decisions — sprint lexical-rules

<!-- Template: ~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md -->

## 0129 — Lexical rules replace the fixed chunker

- **Ticket:** `T-058`, settled in the sprint planning (direction; details in its spec)

`T-039` moved number literals out of the kernel only halfway. The structure of a literal is a
hand-written scanner in `numbers.prs`, and its extent is kernel knowledge in `Lex.literal_end`.
The parsing layer cannot help, because a literal is one token and a Pratt head is a terminal, not
a character class. Token groups are already a degenerate lexical grammar: a group is a run of a
class, and a single is one character of a class.

Decided: Protos gets lexical rules, a regular grammar over characters. Their elements are a
character class, a literal character sequence, and the sub-patterns `_opt`/`_rep`/`_alt` reused.
Captures bind parts of a match, so an action receives structure instead of raw text. Chunking is
a longest match over the live lexical rules. A lexical rule is a rule (a grammar version that
`_unrule` takes back, re-chunking per ADR 0118), and its action keeps ADR 0124's contract: pure,
memoised per text, able to decline. `literal_end` and `_lead` leave the kernel.
`_tokengroup`/`_tokensingle` stay as spellings but are sugar over lexical rules.

Rejected: matching only inside an already chunked word. It would replace `_lead`, but the extent
would stay kernel knowledge, which is half of the problem. Also rejected: keeping token groups as
primitives beside lexical rules, which would leave two models for one question.

Left to the spec: tie-breaking between equally long matches (youngest wins is the default
candidate), when an action runs (lex time or parse time), the capture shape, whether `digit+` → int
stays a kernel default, and the matching strategy.

## 0130 — Whitespace is crossed only explicitly

- **Ticket:** `T-058`, settled in the sprint planning

Konzept §1.3 holds whitespace as the one boundary no program can take back. Lexical rules could
make strings and comments regular rules too, which would remove the `//`-needs-a-space and
`/* */` quirks. But a token across `\n` touches the unit boundary (ADR 0079) and line counting,
and an unterminated `"abc` needs a defined fallback so that the tokenizer cannot fail.

Decided: no character class holds whitespace implicitly. A lexical rule may name space, tab or
newline explicitly. Where no rule matches, the chunk falls back to the default (a whitespace-split
run), so the tokenizer still has no failure case. Whitespace stays the default boundary and stops
being an absolute one.

Rejected: never crossing whitespace (simplest scanner, but it closes the door on strings and
comments for good), and moving strings and comments in this sprint (more churn in a sprint that is
already large). That move is `T-062`.

## 0131 — A pattern element `_glued`

- **Ticket:** `T-057`, settled in the sprint planning (direction; details in its spec)

Lexical rules decide the inside of a token. They cannot tell `a.b` from `a . b` once groups have
split it, and member access, call syntax and postfix operators need exactly that. Every token
already carries its `sep`, and no pattern element reads it.

Decided: a pattern element `_glued` that matches only when the next token's `sep` is empty. Rules
that differ only in `_glued` form one rule group, and the lockstep walk branches on `sep` instead
of reporting a conflict. Left to the spec: whether it may stand before a slot as well as a
terminal, and how it reads a slot's first token.

Rejected: no `_glued`, with lexical rules covering adjacency. That would glue `a.b` into one token,
which then collides with the host grammar's operators. The token-groups sprint already rejected
that path for numbers (ADR 0124).
