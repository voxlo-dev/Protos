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

## 0132 — Two kinds of lexical rule: claiming and token-start

- **Ticket:** `T-058`, settled in its spec ([spec_lexical-rules.md](spec_lexical-rules.md))

ADR 0130's fallback, read literally as "a whitespace-split run", would chunk `abc+d` as one token,
because a run rule `[+…]+` does not match at `a`. The default run has to end where a rule takes a
character over. If it ended wherever *any* rule matches, though, `x3` would split at the number rule.
And a plain longest match over token groups would merge `++` under brainfck's younger
`_tokensingle`, which ADR 0116 (the youngest group wins) forbids.

Decided:

- `_lexsplit PAT MACRO` installs a **claiming** rule. A position where it matches belongs to it: no
  older rule's match may cover that position, and the default run ends there.
- `_lexrule PAT MACRO` installs a rule that competes **only at a token start**.
- At a token start, the longest match wins, and the youngest rule breaks a tie.
- The default chunk is the oldest candidate: a run of non-whitespace characters up to the first
  claimed position.
- Kernel classification stays as it is: a chunk is a `TNum` iff it is `digit+` and fits an int. The
  bootstrap needs integers before any rule exists.

Rejected:

- One kind of rule that always claims. `x3` would split, and the number rule would need lookbehind.
- A kernel character-class table kept beside lexical rules. That keeps two models, which ADR 0129
  rejects.

## 0133 — Captures, the action contract and `_lexmatch`

- **Ticket:** `T-058`, settled in its spec

Decided:

- **Captures.** `_cap X P` binds X to the text that its one lexical element P matched (several elements: `_pattern … _end`). X is a key, as `_store` names its target: a `_bind` would read as a slot, which a capture is not. The text may be
  empty. X is `Nil` when the capture lies in an `_opt` that was not taken or an `_alt` branch that
  was not taken. A capture inside `_rep` is a `BuildError`.
- **When the action runs.** At parse time, as `_lead`'s did (ADR 0124). It runs on a word token in
  nud position that has no nud of its own. It runs with one binding per capture, is pure, and is
  memoised per (rule, text).
- **Declining.** The action declines by returning `Nil` or the token's raw text, and the token
  stays a word. Any other string is a value, so that string literals (`T-062`) can yield strings.
- **Matching.** A position-set simulation without backtracking. Per end position the first path
  wins: `_opt` prefers taking, `_rep` is greedy, `_alt` prefers the first branch.
- **`_lexmatch R TEXT`.** Matches lexical rule R against the whole TEXT. It yields the action's
  value, or TEXT when there is no full match, when the action declines, or when R has no action.
  `toint`/`tofloat` read text through it, so no hand-written scanner is left.

Rejected: lex-time actions. They would evaluate during re-chunking, outside any located unit.

## 0134 — Token groups leave the kernel

- **Ticket:** `T-058`, settled in its spec

Decided: `_tokengroup`/`_tokensingle` are no longer kernel opcodes. ProScript declares its groups
with `_lexsplit`: a run of a class, and one character of a class. It offers `tokengroup S` and
`tokensingle S` as surface rules that yield the rule value for `_unrule`. `_notchars S` (any
non-whitespace character outside S) enters the kernel with `_chars S`.

Rejected: keeping the group ops in the kernel as sugar. Two spellings for one claiming rule would
leave only one of them needed in the core.

## 0135 — `define` splits its pattern under ProScript's own groups

- **Ticket:** `T-060`, settled in its minimal-workflow run

Decided: `WORDS_M` cuts a `define` pattern at whitespace, then splits each word with `_lexmatch`
over `TOKEN_SPLIT`: an operator run, one punctuation character, or a run of other characters.
`TOKEN_SPLIT` reads the same `OPERATOR_CHARS`/`PUNCTUATION_CHARS` keys as ProScript's two
`_lexsplit` declarations, so the classes are written once. It is created and `_unrule`d inside one
block, because once installed it would already chunk the source read after it. `define X plus(Y)`
yields `X`, `plus`, `(`, `Y`, `)`.

Limit: the split knows only ProScript's groups. A program's own `tokengroup`/`tokensingle` rules
and number literals such as `3.14` are not split as a call would chunk them.

Rejected: a kernel op handing the live chunker's tokens to a program. It would be exact, but it
puts a new opcode in the kernel for one surface rule.

## 0136 — One pattern value, split at installation

- **Ticket:** `T-063`, settled in its spec ([spec_one-pattern-algebra.md](spec_one-pattern-algebra.md))

`T-058` gave lexical patterns their own value (`Lex`). `_pattern`/`_opt`/`_rep`/`_alt` chose the
kind from their content and ran the parser's checks eagerly, so one notation built two values that
did not meet. A `regex.prs` or `ebnf.prs` fragment was usable in one layer only, and a list of
`_chars` patterns could not be spliced at all.

Decided: there is one pattern value. It holds a layer-neutral element tree (strings, `_chars`,
`_notchars`, `_notword`, slots, `_opt`/`_rep`/`_alt`, `_cap`, `_quote`) plus the `_unit` mark.
`_rule` translates it into parser elements and `_lexrule`/`_lexsplit` into lexical ones. Each
rejects what its layer has no meaning for, and the layer checks (FOLLOW, gates, rep, alt) run
there. The two internal element types stay apart, so exhaustive matching holds. Only
layer-neutral checks stay at the builder. `_typeof` id 9 is gone.

The cost is that a shape error surfaces at `_rule`/`_lexrule`, not at `_pattern`.

Rejected: keeping two values and adding conversions between them. That keeps two models for one
notation, and every builder keeps guessing the kind from its content.

## 0137 — `_notword` and token sets

- **Ticket:** `T-063`, settled in its spec

The kernel had a negative atom for characters (`_notchars`) but none for tokens. So "everything up
to C" was expressible only through `_quote`'s fixed scan, which keeps `_quote` in the kernel.

Decided: `_notword W` matches one token that matches no terminal in W. W is a string or a list.
The token may be a number, or a newline unless `EOL` ∈ W. It never skips a newline. Every set of
"terminals that may come next" (leads, FOLLOW, slot anchors, lockstep branches) becomes
`Only W | Except W`, with set union and disjointness. A `_notword` lead is `Except W`.

Positions are unrestricted, under the LL(1) rules that follow from the sets:

- a gate needs FOLLOW ⊆ W;
- in an `_alt`, every terminal lead must lie in W, and at most one branch may be `_notword`- or
  slot-led;
- behind a slot it is a closed anchor `Except W`, which a matching newline also ends.

A terminal lead is still seen across newlines. A `_notword` lead is decided on the very next
token, because a newline is a token it may match.

Rejected: restricting `_notword` to sequences and `_opt`/`_rep` leads. It would avoid complement
sets in the anchor machinery, but it would leave the algebra asymmetric at exactly the positions
(`_alt` branches, slot ends) that a grammar notation produces.

## 0138 — `_cap` in parse rules

- **Ticket:** `T-063`, settled in its spec

Decided: `_cap X P` works in parse rules as in lexical ones. X binds the exact source text of the
tokens P matched. The text runs from the first token's `raw` to the last token's, with the inner
`sep`s; it has no edge whitespace, and a newline is `"\n"`. X binds `""` for an empty span and
`Nil` in an untaken `_opt`/`_alt` branch. A `_cap` inside `_rep` is a `BuildError`, as in
lexical rules. The cap binding comes before the slots inside it. A nud head may lie inside a
`_cap`, but a led rule's leading slot may not.

Rejected: binding `_quote`'s pre-trim content, which includes the `sep` before the first token and
before the closer. It would make `_quote` exactly reproducible. But a cap in mid-pattern would
then carry whitespace no one wrote into it, and a lexical cap has no edges either.

## 0139 — Sugar candidates for `T-036`

- **Ticket:** `T-063`, settled in its spec (a recommendation; the cut is `T-036`'s)

Recommended:

- **`_chars`/`_notchars` stay kernel.** `_notchars` cannot be built as an `_alt`, and a class is
  one test per position, where an `_alt` of single characters is one branch per character.
  Character sets such as `[a-z0-9_]` are `regex.prs` notation over `_chars`, not an `_alt`.
- **`_quote` stays kernel until `T-062`.** `O _cap X _rep _notword C _end _end C` reads the same
  span, but `_quote`'s edge trimming has no counterpart. Once strings and comments are lexical rules
  (`T-062`), a lexical `_cap` yields the exact text between the delimiters, and the trimming has no
  user left. `_quote`'s remaining users (`ebnf.prs`'s `quote`) need no trimming, so `T-036` can then
  drop it or define it as ProScript sugar.
- **`_opt P` = `_alt P ε` only once their checks agree.** In the lexical layer the two are
  identical by the match preferences (ADR 0133). The spec's probe built every `_opt` as `_alt P ε`
  in both layers. Every corpus trace stayed identical, and only the `out.dict` dumps changed. But
  four unit tests lost a `BuildError`, because `_opt`'s gate and FOLLOW checks are stricter than an
  `_alt` with an empty branch: terminal-led gating, and no `_opt` directly before a slot. Parsing
  is equivalent for well-formed patterns, and the checks are not. `T-036` can make `_opt` sugar
  once it either applies `_opt`'s checks to an `_alt` with an empty branch or accepts the looser
  ones.
- **`_bindraw` stays.** It is a binding mode, not text.

## 0140 — `regex.prs` parses its notation with its own lexical and parse rules

- **Ticket:** `T-059`, settled in its spec ([spec_regex-prs.md](spec_regex-prs.md))

A regex is character-level, and the live chunker (ProScript's groups, the number rule) cuts
`[0-9_]+` into tokens that have nothing to do with regex structure. Its digits even arrive as
number tokens. A library notation needs a reading that does not depend on the host grammar.

Decided:

- `regex … end` cuts out its text as `ebnf … end` does. For one call it installs two `_lexsplit`
  rules: every character is a token, and `\` plus one character is one token. It also installs nud
  rules for its metacharacters, plus one literal nud per remaining ASCII punctuation character,
  which shadows the host's nuds. It runs `( text )` with `_exec` and `_unrule`s all of them.
- Quantifiers and `|` are nud rules that yield macro values. An unseparated `_rep` element parses
  as one atom, so no led rule can fold inside a group. A fold macro applies each macro to the
  pending element and dispatches every element by `_typeof`.
- A class reads its raw text with a parse `_cap`. A character loop expands ranges and escapes into
  one `_chars`/`_notchars`.
- Whitespace is insignificant, as in `x` mode, so an expression may span lines.
- `{NAME}` splices a stored pattern (Flex notation), so `numbers.prs` names its digit runs once.

Rejected:

- A hand-written character-level recursive-descent parser in core instructions. It needs an
  explicit stack and is several times longer.
- Quantifiers as led rules. A `_rep` element never folds a led rule, and ProScript's infix `+`
  `*` `|` share the head anyway.
- Counted repetition `{n,m}`. It collides with `{NAME}` and no current user needs it.
