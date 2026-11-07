# Decisions — sprint grammar-values

<!-- Template: ~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md -->

## 0141 — Grammars are values, and a slot can parse under one

- **Ticket:** `T-045`, settled in the sprint planning (direction; details in its spec)

`ebnf.prs` and `regex.prs` scope their notation with what exists. `_quote` captures the source
text, the scope macro installs its rules on top of the host grammar, drives the text through
`_exec` and `_unrule`s them again. This cannot nest, because `_quote` ends at the first closing
delimiter. Host leds still fold inside the scope, which is why `<`/`>` cannot be delimiters. Parse
errors also point into a synthesised stream. Grammar versions are already persistent O(1)
snapshots (§3.1), and a macro already carries one, so the value is close at hand.

Decided: a grammar is a value a program can hold. A slot sort `_bindin G X` parses the slot's
contents under exactly G: no host rules, so no host conflicts, and nesting comes free. A program
that wants host rules inside builds G from a snapshot plus its extension. Parsing stays pure and
positions stay real source positions.

Rejected: G layered over the host grammar, as `ebnf.prs` does today. It keeps the folding leak
that motivated the ticket. Also rejected: `_parse` alone (raw text cut by a lexical rule, then
parsed at runtime). It cannot nest and loses source positions.

Left to the spec: how a grammar value is obtained (snapshot of the current grammar, built from
rule values, or both), whether it carries lexical rules and so re-chunks the slot's text, where
the slot ends (which tokens the outer grammar keeps for itself), and how it relates to body
captures (§3.2) and `_exec` on a string (ADR 0053).

## 0142 — `_parse` reads a string under a rule or grammar, and replaces `_lexmatch`

- **Ticket:** `T-045`, settled in the sprint planning (direction; details in its spec)

`_bindin` covers source text. A string that exists only at runtime (a `toint` on read input, a
generated snippet) still needs the runtime sibling. `_lexmatch R S` already answers the same
question for one lexical rule: is all of S a word of R, and what is its value? If not, it returns
S.

Decided: one op `_parse L S`, where L is a rule or a grammar value. A single rule is the
degenerate one-rule grammar. On failure it declines the way `_lexmatch` does today, so a parse
inside a literal action can simply decline. `_lexmatch` goes, and its callers move to `_parse`.

Rejected: keeping `_lexmatch` beside `_parse`. That would be two ops for one question, against
`T-036`'s minimal kernel. Also rejected: an error channel for a failed parse. That belongs to
`T-017`.

Left to the spec: what `_parse` under a syntax grammar returns (the value of the last unit,
or a parse only), and the exact decline value.

## 0143 — `_quote` leaves the kernel

- **Ticket:** `T-062`, settled in the sprint planning

`_quote` has three users: comments, string literals (`ebnf.prs`), and sub-language raw text
(`ebnf … end`, `regex … end`). `T-062` moves the first two to lexical rules, and `_bindin`
(ADR 0141) replaces the third. After that, nothing in the kernel needs a raw-text slot.

Decided: `_quote` leaves the kernel. Where a program wants the source text between two
delimiters, ProScript offers it as an ordinary rule built from a lexical rule with `_cap`.

Rejected: keeping `_quote` as a raw-text slot "just in case". It would be a kernel element
without a user, and ADR 0139 already listed it as a sugar candidate pending `T-062`.

## 0144 — Trivia lexical rules; strings and comments move to the lexer

- **Ticket:** `T-062`, settled in the sprint planning (direction; details in its spec)

A comment is a parse rule today, so its text is chunked before the parser sees `//`. That is why
`//note` is not a comment and `/* */` ends at the first `*/` token. ADR 0130 lets a lexical rule
name whitespace, so a comment can be matched on characters. But a lexical rule always yields a
token, and a comment token after `x = 1` would stand where no rule expects one.

Decided: lexical rules get a trivia mode, a match the lexer discards like whitespace. ProScript's
comments become trivia rules, and its string and char literals become lexical rules with actions.

Rejected: comments staying parse rules while only strings move. That keeps both quirks and keeps
`_quote` alive for them.

Left to the spec: whether trivia counts as a separator for `_glued` (`a/**/b`), how a multi-line
trivia match or string meets the unit boundary (ADR 0079) and line numbers, and what an
unterminated string or comment falls back to so that the tokenizer still cannot fail.

## 0145 — `_glued` is a zero-width assertion before a terminal or a slot

- **Ticket:** `T-057`, settled in its spec (`spec_glued.md`), filling in what ADR 0131 left open

ADR 0131 left two things open: whether `_glued` may stand before a slot, and how it reads a slot's
first token.

Decided: `_glued` is an element of its own that consumes nothing and checks the next token
against the one before it. Both must be on the same line, and the next token's `sep` must be
empty. It may stand before a terminal, a `_quote`, a `_notword` or a slot. Before a slot, it reads
the next token, whatever rule then parses it, so `-x` and `- x` can be told apart. A rule without
`_glued` means spacing does not matter, so a divergence tries the glued branches first on a glued
token. A led group that glues its head throughout does not fold on a spaced head. The operand
ends there, as if the head had no led rule.

Rejected: a flag on the terminal or slot it guards. That would put the same question into every
match on `PTerm`/`PSlot` instead of one element the anchor helpers read through. Also rejected:
`_glued` leading an `_opt`/`_rep`/`_alt`, deferred until a program needs it. A left-associative
led like `X _glued "." Y` already chains `a.b.c`. Also rejected: a ParseError for a glued-only led
head that is spaced. It would stop `x ++` from meaning something else under another rule.

## 0146 — `_bindin` is a body slot under G plus its own rule, and a grammar is a list of rules

- **Ticket:** `T-045`, settled in its spec (`spec_bindin.md`), filling in what ADR 0141/0142 left open

ADR 0141 left open how a grammar value is obtained, whether it re-chunks, where the slot ends and
how it relates to body captures; ADR 0142 what `_parse` returns under a syntax grammar.

Decided: `_bindin G X` and `_bindbody X` are one slot mode, `Body of grammar option`. Both end by
token balance over the host tokens, so the extent never depends on parsing the contents.
`_bindin` re-chunks its slice under G's lexical rules only and parses it under G plus the rule
that holds the slot, the counterpart of a rule body seeing its own rule (ADR 0113). That is what
lets a sub-language nest inside itself, since G cannot hold the rule whose pattern holds G. Plain,
the slot binds a macro (lazy). With `_collect`, for either member, the contents parse eagerly as
a sequence of expressions and the slot binds the list of their values, evaluated without the
deref. A grammar is a rule value or a flat list of rule values, built into a grammar map by the
op that takes it. `_parse` under a lexical rule keeps `_lexmatch`'s answer; under a syntax rule
or a list it yields the same list a `_collect _bindin` slot would, and S on a ParseError.

Rejected: an extent driven by parsing under G, then requiring the closer. It ties the slot's end
to its contents and needs a second re-chunk on the way out. Also rejected: a grammar value type
with a `_grammar … _end` constructor. A grammar is a set of rules, and a list of rule values says
that with the ops that exist. Also rejected: `_bindin` binding only the list, apart from
`_bindbody`. The two slots differ only in their grammar. Also rejected: exactly G inside, without
the own rule. Self-nesting would then be impossible. A snapshot of the live grammar as a value is
deferred until a program needs host rules inside a `_bindin` slot.

## 0147 — A slot-led `_rep` a terminal must follow continues across a line end

- **Ticket:** `T-064`

A slot-led (adjacent) `_rep` stopped at every newline, because a value's FIRST is any token and
the next line could be the next unit (konzept §1.3a). Inside `( _rep _collect _bind X _end )` that
made a multi-line group a ParseError, though `)` must still follow, and `regex.prs` folded `(`/`)`
by hand with a frame stack instead of a group rule.

Decided: when the anchor behind the `_rep` is closed (a terminal must follow it, the same
`Grammar.slot_anchor` closedness that holds a unit open for a slot, ADR 0085), its iteration gate
looks across the newline like a terminal-led one: the next token is either the stop or another
element, since the unit cannot end before the terminal. Behind an open anchor (the pattern's end,
a terminal-led `_opt`) the newline still ends the repetition. `regex.prs` groups are a rule again;
their elements are evaluated before the group's macro, so inner groups need no stack.

Rejected: leaving the gate alone and having grammars fold delimiters by hand. That shifts a parser
property into every notation with groups. Also rejected: crossing the newline for every adjacent
`_rep`. One at a pattern's end would swallow the next line.

## 0148 — `_till P` and line anchors in lexical patterns

- **Ticket:** `T-062`

A comment, string or raw quote ends at the first closer. Lexical rules take the longest match, and
a negated class never holds whitespace (ADR 0130), so `/* any* */` swallows `/* a */ x /* b */`
whole, and a hand-written complement (`/\*([^*]|\*+[^*/])*\*+/`) is unreadable and cannot be built
for an arbitrary closer. A lazy quantifier does not help: under longest match it picks a path,
not the end.

Decided: a lexical element `_till P`, the shortest run of arbitrary characters (whitespace and
newline included) up to the first position where P matches, P not consumed. It is deterministic
and fits the position-set matcher. `EOL` (the `"\n"` string) in a lexical pattern is a zero-width
line-end anchor (before `\n` or at the end of the text), `BOL` is its twin, a dict default holding a
reserved code point no source contains: a zero-width line-start anchor, as if a BOL character
stood after every `\n`. Nothing is inserted into the text. A `_cap` inside P is a BuildError, and
`_till` and `BOL` are BuildErrors in a parse rule. `regex.prs` writes
them `(?~P)`, `$` and `^`.

Rejected: a kernel `_lexskip O C` with two delimiters. That form is only for comments, and
strings would still need the first-closer element. The two-place form is ProScript sugar
(`comment O C`, `quote O C`). Also rejected: a real BOL character inserted into the text. It would shift positions and leak
into `raw`, `sep` and `_cap`. Also rejected: a `_bol` op beside the `EOL` default. Also rejected:
complement patterns in `.prs`, and a shortest-match
rule mode, which would make longest match a per-rule choice.

## 0149 — Trivia rules are tried first, live in `sep`, and never fail the tokenizer

- **Ticket:** `T-062`

ADR 0144 left open whether trivia separates for `_glued`, how a multi-line match meets the unit
boundary, and the fallback for an unterminated comment.

Decided: `_lexskip PAT` installs a trivia rule, a kind of its own, since `_lexrule PAT NIL`
already means a token rule without a value (chunking only). At a token start the trivia rules are tried before
every token rule (longest, youngest on a tie), and no claim cuts them, so a later token group
cannot break comments. A trivia start ends a default run like a claimed position, but it cuts no
rule match, so `"a // b"` stays one string. The trivia text goes into the next token's `sep`. It
therefore separates for `_glued`, and re-chunking reproduces it. A trivia match emits no `TNL`.
A newline inside it does not end the unit, but it is counted for line numbers. A rule that ends at
`EOL` leaves the newline in place. An unterminated comment does not match, and its characters
chunk as without the rule, so the parser reports the error. ProScript string and char literals
are the exact text between their delimiters, with no trimming. EBNF's `quote` element goes with
`_quote`.

Rejected: dropping trivia text entirely. `rechunk` would lose it, and `a/**/b` would be glued.
Also rejected: a `TNL` per newline inside a comment, which would split a unit at a comment.
Also rejected: keeping `_quote`'s one-space trim. It was a workaround for token-level quoting.

## 0150 — No unit role: a section in another language is a `_bindin` slot

- **Ticket:** `T-043`

ADR 0094 deferred a third rule role, tried at the start of every unit, until a program needs it.
The case it was meant for is switching a program section into another language. `_bindin` (ADR
0146) already does that, and does it better. The section has a head and a closing terminal, it
parses under its own grammar only, it nests, and no global mode has to be left again. `_collect
_bindin` gives the rule the whole sequence of expressions as a list to count, reorder or
compile. A probe ran `examples/brainfck.prs` as `bf … end` this way, with the host unchanged
before and after the block.

Decided: no unit role. A section in another language is a `_bindin` slot. `brainfck.prs` moves
onto it and compiles each command to a macro.

Rejected: the unit role. It still has no consumer. A line without any marker, read as a list,
is the one thing `_bindin` cannot give, and no program asks for it. Leaving the mode,
arbitration between unit rules and their relation to body level would all need answers for that
one case. Also rejected: an end-of-file close for `_bindin`. One closing token is cheap.

## 0151 — `_unit` leaves the kernel

- **Ticket:** `T-043`

`_unit` (ADR 0082/0086) marked a rule as a statement. Another unit could follow it on the same
line, and it never folded into a led. Its consumers were comment rules, which are trivia since
ADR 0149, and brainfck's per-token rules, which move into a `_bindin` section (ADR 0150).
There, `_collect` reads a dense sequence of expressions with no statement mark.

Decided: `_unit` goes from the kernel and the ProScript `unit` prefix goes with it. A unit holds
one expression. A leftover token on the line is a trailing-token ParseError unless it is the
body's own stop terminal. The head-terminal BuildError (ADR 0094) names `_bindbody`/`_bindin`.

Rejected: keeping `_unit` as ProScript. It is a contract with the parser about where a unit
ends, and a rule cannot express it. Also rejected: keeping it for `T-036` to cut. With no
consumer left, it would only carry dead parser state into the kernel cut.

## 0152 — Rule constructors build values; `_activate` and `_deactivate` install and withdraw

- **Ticket:** `T-065`

A grammar value (ADR 0146) is a list of rules, but every constructor installed its rule at once.
Building one meant creating each rule and `_unrule`ing it on the next line, and the rule was live
in the host in between. In brainfck a live `[` took over the list literal, and a forgotten
`tokensingle` broke the host after the `bf` block.

Decided: `_rule`, `_ruleright`, `_lexrule`, `_lexsplit` and `_lexskip` build an inactive value.
`_activate R` installs a rule or a list and yields it, and activating an active rule is a
RunError. `_deactivate R` replaces `_unrule`. Identity (`rv`/`lv`) is stamped at construction from
one clock that also numbers grammar versions. Live age is activation order, a grammar value's age
is creation order. ProScript's `rule` and `define` activate, and `comment`/`quote`/`tokengroup`/
`tokensingle` activate without registering.

Rejected: a separate non-installing constructor beside `_rule`. That gives two ways to make a
rule, and install-by-default would keep the leak as the easy path. Also rejected: a ProScript
`grammar { … }` block over `rule`. Registration in `PROSCRIPT_RULES` would leave stale entries,
and rule values have no equality to remove them by (the ADR 0114 problem). Also rejected:
ProScript `activate`/`deactivate` words. The four lexical sugars keep activating on their own.
