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
