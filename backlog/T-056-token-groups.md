# T-056 — Token groups: chunking becomes grammar

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Chunking splits only at whitespace, so `f(x)`, `ARR[CUR]` or `+++[>+<-]` need spaces; `_tokengroup`/`_tokensingle` let a program declare character groups whose boundaries are token boundaries too
- **Category:** feature
- **Importance:** medium
- **Effort:** L
- **Depends on:** none

## Why

Chunking is the last hard layer of the reader (konzept §1.3): everything else a program reads is
grammar it installs, but where a token ends is fixed at whitespace. Conventional surface syntax
(`f(x)`, `a<=b`, `"text"`) and dense DSLs (brainfck) cannot be written without spaces, and
`//x` is a word rather than a comment.

## What

Settled in the sprint planning (ADR 0116–0119); the spec designs the details.

- **Two declarations.** `_tokengroup <chars>` — a run of the group's characters is one token;
  `_tokensingle <chars>` — each character is its own token (brackets, quotes, `.`: `((`, `""`,
  `++++` in brainfck must split).
- **A group is a rule value.** Both return a rule and create a grammar version *v+1*, global
  like every grammar change (ADR 0109/0112); `_unrule` withdraws one. A character in two groups
  belongs to the youngest (as ADR 0093); withdrawing it uncovers the older. `rule` gets a kind
  (syntax rule | char group) — exhaustive matching finds every site. ProScript registers its
  groups via `_register`, so `PROSCRIPT_RULES` / `UNLOAD_PROSCRIPT` need no new code.
- **Undeclared characters form the word group** (runs join) — with no declaration chunking is
  exactly today's; the bootstrap is untouched, and `_`, letters, digits, umlauts need no listing.
- **Numbers stay lexical** (`T-039` → keep). At a token starting with a digit the chunker takes
  the longest prefix matching the number form before groups apply; a word character right after
  it keeps the whole run a word (`1O`, `2nd`). `1e-5` stays a number, `3-1` and `1..10` split.
  No adjacency pattern element (`_glued`) is needed.
- **Re-chunking covers unread text only.** After a unit whose grammar change involves a group,
  the remainder of every source stream on the stack (file, `_exec` string, next REPL input) is
  re-chunked from `sep ^ raw` — including the outer file that `_exec`'d ProScript. Tokens
  already read are fixed: a captured body keeps its chunking (brainfck's bodies, read under
  ProScript groups, must not re-chunk under its single-char groups). Unlike `_unrule` on a syntax
  rule, withdrawing a group never affects a running body.
- **`_quote` trims only a needed separator.** At each end at most one whitespace character is
  dropped, and only if the delimiter's edge character and the content's would otherwise share a
  joining group. `"Hallo Welt"` is verbatim; a word-like delimiter (`begin … end`) still trims.
  Migrates every `" x "` string in ProScript, `ebnf.prs` and the corpus — measure the blast
  radius by running it.
- **Declaration order matters:** a declaration's argument is chunked under the groups in force,
  so ProScript declares its groups at the very top in a documented order.
- **ProScript's groups:** `_tokengroup` `+-*/=%&|<>!`; `_tokensingle` `"'.()[]{},;:`.

## Links

- `T-039` — settled as keep by this ticket
- `lib/lex.ml` (`tokenize`, `num_of_chunk`), `lib/parse.ml` (`quote_literal`, `trim_one`)
- konzept §1.2, §1.3, §3.1; `examples/brainfck.prs` as the takeover test case
