# Decisions — sprint token-groups

<!-- Template: ~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md -->

## 0116 — Token groups are grammar

- **Ticket:** `T-056`, settled in the sprint planning

Chunking at whitespace was the last hard layer of the reader (konzept §1.3). Without a way to split
anything else, conventional syntax (`f(x)`, `"text"`) and dense DSLs (brainfck) need spaces. A
single "group" notion is not enough: if same-group characters always join, then `((`, `""` and
brainfck's `++++` cannot split.

There are two declarations. `_tokengroup <chars>` makes a run of those characters one token.
`_tokensingle <chars>` makes each character its own token. Characters never declared form the word
group, whose runs join. With no declaration, chunking is therefore exactly today's, and the
bootstrap is untouched.

Both declarations return a **rule value** and create a grammar version, global like every grammar
change (ADR 0109/0112). `_unrule` withdraws one. A character in two groups belongs to the youngest,
as with ADR 0093, and withdrawing that group uncovers the older one. ProScript registers its groups
like its rules, so `PROSCRIPT_RULES` / `UNLOAD_PROSCRIPT` need no new code.

Rejected: longest-match of operator runs against the terminal set. It is elegant, but it makes the
tokenizer depend on every rule change, and that would need a tokenizer that reads only on demand.
Also rejected: single characters only, with multi-char terminals assembled from adjacent tokens,
which costs a multi-token match on the hottest path.

Consequence: `rule` gets a kind (syntax rule | char group), and exhaustive matching marks every
site. A declaration's argument is chunked under the groups in force, so ProScript declares its
groups at the top in a documented order.

## 0117 — Numbers stay lexical

- **Ticket:** `T-039`, settled in the sprint planning

With `.` and `-` as groups, `3.14` and `1e-5` would fall apart unless something reassembles them.
Moving numbers into grammar (`T-039` "move") would need a pattern element for "no whitespace in
between" and a rule activation per literal on the hottest path, plus an answer to the bootstrap
order problem (precedences are numbers).

So numbers stay in the kernel. At a token that starts with a digit, the chunker takes the longest
prefix matching the number form before groups apply. A word character right after that prefix keeps
the whole run a word (`1O`, `2nd`, as today). So `1e-5` stays a number, while `3-1` and `1..10`
split.

Consequence for `T-036`: the kernel now knows numbers more deeply than before, since they also
decide chunk extent. A minimal kernel that wants numbers out has to supersede this.

## 0118 — Only unread text re-chunks

- **Ticket:** `T-056`, settled in the sprint planning

The source is tokenized up front (konzept §1.2), but a group declared at run time has to reach the
text after it. Bodies are captured as tokens and run later, maybe under other groups. Brainfck's
rule bodies are read under ProScript's groups and run after its single-char groups are in force.

After a unit whose grammar change involves a group, the unread rest of every source stream on the
stack (file, `_exec` string, the next REPL input) is re-chunked from `sep ^ raw`, which
reconstructs the source exactly. That includes the outer file that `_exec`'d ProScript. Tokens
already read are fixed, and a captured body keeps its chunking.

Consequence: unlike `_unrule` on a syntax rule, withdrawing a group never affects a running body.
Chunking happens when text is read, and parsing when it runs.

## 0119 — `_quote` trims only a needed separator

- **Ticket:** `T-056`, settled in the sprint planning

Today a `_quote` drops at most one whitespace character at each end (konzept §3.4a), because that
space is what makes the delimiters separate tokens. Once `"` is a single-char group, the space is
no longer needed, and keeping the rule would make `"rule"` and `" rule "` mean the same thing.

At each end at most one whitespace character is dropped, and only if the delimiter's edge character
and the content's edge character would otherwise share a joining group. `"Hallo Welt"` is verbatim,
while a word-like delimiter (`begin … end`) still trims.

Consequence: every padded string and EBNF terminal in ProScript, `ebnf.prs` and the corpus migrates.
The failure is loud, because a terminal `" + "` then matches nothing, so a run inventories the blast
radius.

## 0120 — `for` declares its loop variable in the caller's scope

- **Ticket:** `T-054`

`for` wrote its loop variable through to the nearest binding, the global dict when nothing declared
it, so callers declared it `local` by hand (`PLUS_M`). A local inside `FOR_M` cannot fix that: the
loop body is bound through a macro slot and runs at its call site (ADR 0104), so it never sees
`FOR_M`'s scope.

`FOR_M` is a raw body, like the `local` rule, whose `_local` declares the variable in the caller's
innermost scope; the loop itself is the block `FOR_LOOP_M`. Inside a function or block the variable
stays local there and an outer key of the same name is untouched; on top level, where no scope
exists, it lands in the dict like any top-level assignment. Rejected: a true loop scope, which
needs a kernel way to run a call-site body under an extra scope.

Consequence: the variable outlives the loop until its scope ends, and an empty loop still declares
it (`nil`).

## 0121 — ProScript declares its groups after loading EBNF, brainfck shadows them

- **Ticket:** `T-056`, settled in the implementation

A declaration's argument and everything after it are chunked under the groups in force. Under
ProScript's single group `.`, `_word ebnf.prs` reads `ebnf`, and core code has no other way to
spell a file name before the string rule exists. So ProScript loads `ebnf.prs` first and then
declares its groups: the joining group `+-*/=%&|<>!^~` and the single group `"'.()[]{},;:`. `^` and
`~` are added to the planned set, because `^=` would otherwise split. Under ProScript, a path is
written as a string (`import "x.prs"`).

Brainfck cannot run `UNLOAD_PROSCRIPT`: `rule` registers brainfck's own rules into
`PROSCRIPT_RULES`, so the unload would remove them too. Brainfck declares
`_tokensingle "+-<>.,[]"` instead, and the younger group wins for those characters. The argument is
a string, because under ProScript `_word +-<>.,[]` would deliver only `+-<>`.

Rejected: a core way to spell a path without `.`. That would cost a new literal form just for the
bootstrap.

## 0122 — Group changes stay out of body grammars

- **Ticket:** `T-056`, settled in the spec

A group steers chunking, never a parse. `_tokengroup`/`_tokensingle`/`_unrule` on a group change
`Grammar.current` only, and `Frame.propagate` skips them. The body caches of running frames,
which depend on an empty delta (ADR 0112), therefore stay valid. A frame-0 stream re-chunks lazily:
after each unit it compares its chunking `groups` list physically against the live one, so every
stream on the stack is covered without walking the stack. `_quote` classifies its trim against the
live groups at parse time.

Rejected: recording on each token which groups it was chunked under. That is exact for a body
parsed later under other groups, but it costs a field on the hottest type for a case no program
has.

## 0123 — Numbers split: the kernel reads only `digit+`

- **Ticket:** `T-039`, settled in the spec · supersedes 0117

`T-039` reopens as "split". The tokenizer recognises `digit+` as a number and nothing else, and
`numbers.prs` builds every other form. Integers stay a token kind because `_rule 95 …` needs
numbers before any rule exists, and every core-only test and case writes them. Moving them out
too ("move") would cost a bootstrap trick, a corpus-wide migration and a handler run per integer,
and the kernel would still have to know the literal extent.

The extent stays lexical. Under ProScript's groups `3.14` and `1e-5` would fall apart, so a
digit-led chunk keeps `.digit` and `e±digit` while it is decimal so far. `0x1e-5` and `3-1`
still split. This is the one piece of number knowledge left in the kernel.

## 0124 — Literal rules: `_lead`, folded at parse time

- **Ticket:** `T-039`, settled in the spec

`_lead S X` is a pattern element that matches a word whose first character is in `S` and binds
its text. A pattern holding it is a literal rule: tried for a word with no nud rule of its own,
evaluated by the parser through a hook `eval.ml` sets, memoised per `(rv, text)`. The rule
declines by handing its text back unchanged (or `Nil`), and the word stays a word. The rule must
be pure, so the parser stays side-effect-free by contract rather than by construction.

The text is the decline signal because `Nil` alone cannot carry it. A macro yields its last unit
that has a value (ADR 0073), so a ProScript body of more than one unit never yields `Nil`, and a
key value derefs on the way out. Handing the text back means "nothing to convert", and a rule
that produces a different string stays possible.

Evaluating at parse time rather than on first reach is what lets a declined literal stay a key.
With the parse cache it also makes a literal in a loop cost one conversion.

Rejected: `_glued`, an adjacency element, with numbers written as led rules over `3` `.` `14`.
Leading zeros of the fraction are lost in `TNum`, `0xFF` cannot split (`xFF` is one word),
`1e-5` needs a led rule on `e`, a malformed `2nd` becomes a trailing token, and every evaluation
rebuilds the number. `_glued` stays useful for `a.b` or `f(x)` and is `T-057`.

## 0125 — Type builders, `_float M E`

- **Ticket:** `T-039`, settled in the spec

`_int`/`_float` read text with the lexer's number grammar today. All three become type builders
over numbers and chars, and text → number (sign included) is `NUMBER_PARSE_M` in `numbers.prs`,
which `toint`/`tofloat` call for strings. `_float` takes a second operand: `_float M E` is the
float nearest M·10^E, so the plain cast is `_float X 0`. Correct rounding of M·10^E needs big-int
arithmetic beyond the 10^±22 fast path, and a 63-bit int cannot hold a double's bits, so this one
piece stays in the kernel.

Core ops have a fixed arity (ADR 0075), so every cast site writes the `0`: `_div _float A 0 2`.
That costs readability in core code, where `_float` appears at a handful of sites. The surface
`tofloat` hides it, and the kernel keeps one op fewer than a separate builder would cost. Cast
transparency (ADR 0042/0071) stays on M.

Rejected:
- A separate `_decfloat M E` beside a one-operand cast. That is two ops for one concept.
- Building a float from its integer part plus its fraction. That loses the fraction's leading
  zeros and does not cover exponents.
