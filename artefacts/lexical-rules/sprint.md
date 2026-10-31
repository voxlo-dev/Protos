# Sprint — lexical-rules

Date: 2026-10-30 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**The level below the token becomes grammar.** Where a token ends and what it is made of are
still kernel knowledge plus a hand-written scanner. `Lex.literal_end` knows that `.digit` and
`e±digit` continue a number. `_lead` hands a literal rule raw text. `numbers.prs` spends about
150 lines scanning characters by hand for what is a regular language. Lexical rules (`T-058`)
fix this. Chunking becomes a longest match over regular rules on characters, with captures, and
token groups, the literal extent and `_lead` all fold into that one model. `_glued` (`T-057`)
covers the adjacency the lexer cannot see (`a.b`, `x++`). `regex.prs` (`T-059`) gives lexical
rules a notation, as `ebnf.prs` does for patterns. `define` then splits a pattern as a
call is chunked under ProScript's groups (`T-060`). This is roadmap sprint 2 because the kernel that `T-036` cuts must
know whether chunking is one fixed rule or grammar.

**Acceptance signal:**
- `literal_end` and `_lead` are gone from the kernel. `_tokengroup`/`_tokensingle` are sugar
  over lexical rules, and every token group in ProScript and `brainfck.prs` behaves as before.
- `numbers.prs` is lexical rules plus their actions, written in `regex.prs` notation, and reads
  every number form it reads today.
- A pattern can require two tokens to touch (`_glued`), so `f(x)` and `f (x)` are told apart.
- `define a<b = …` and `define X plus(Y) = …` are callable.
- The whole corpus and every example are green.

## Non-goals

- **Strings and comments as lexical rules.** The model allows them (ADR 0130), but they stay
  `_quote` rules this sprint. Moving them is `T-062`.
- **Backtracking regex features** (backreferences, lookaround). Lexical rules are regular.
- **Grammar-scoped slots, `_parse`, a unit role** (`T-045`, `T-043`). That is sprint 3.
- **The kernel cut** (`T-036`). Which layer owns the lexical machinery is its question.

## Behaviour context

No `behaviour.md`. `konzept.md` is the slice. What holds today:

- §1.3: four lexical layers, and only chunking is hard. Whitespace always splits. Without
  declarations every character is a word character.
- §1.3 / ADR 0116: `_tokengroup` (a run stays one token) and `_tokensingle` (each character is a
  token). Every character has one class, and the youngest group wins. A declaration is a rule (a
  grammar version), and `_unrule` takes it back.
- §1.3 / ADR 0123: the literal extent. A digit-led chunk takes `.digit` and `e±digit`
  continuations. Classification: a chunk is a number iff it is `digit+` and fits an int.
- §1.3: the tokenizer cannot fail. Every token carries `raw`, `sep` (whitespace only, relied on
  by `quote_literal`), line and source.
- §1.3 / ADR 0118: a unit that changes the groups re-chunks the unread rest of every driven
  source.
- §3.4d / ADR 0124: `_lead S X` is a literal rule. It runs at parse time on a nud word without
  its own nud, is pure and memoised per text, and declines by handing the text back or `Nil`.
- §3.4 / ADR 0093: rule groups are parsed in lockstep, and a token's `sep` is read by no pattern.
- §9: ProScript's groups, `numbers.prs` (`NUMBER_PARSE_M` under one `_lead` rule), and `define`
  splitting its pattern with `WORDS_M` at whitespace only.

What shall change:

- §1.3: chunking becomes a longest match over lexical rules (ADR 0129). Whitespace is the
  default boundary, and crossing it is explicit (ADR 0130). Groups are sugar, and the literal
  extent leaves the kernel.
- §3.4d: literal rules become lexical rules with captures, and `_lead` goes (ADR 0129).
- §3.4: a new pattern element `_glued` reads `sep` (ADR 0131).
- §9: `numbers.prs` on `regex.prs`, and `define` splits its pattern under ProScript's groups (ADR 0135).

## Decisions

- [0129](sprint-decisions.md#0129--lexical-rules-replace-the-fixed-chunker) Lexical rules (classes, sequences, `_opt`/`_rep`/`_alt`, captures, longest match) replace the fixed chunker; `literal_end` and `_lead` leave the kernel, token groups become sugar (`T-058`)
- [0130](sprint-decisions.md#0130--whitespace-is-crossed-only-explicitly) A lexical rule crosses whitespace only by naming it; no class holds it implicitly, and no match falls back to the default chunk (`T-058`)
- [0131](sprint-decisions.md#0131--a-pattern-element-_glued) Patterns get `_glued`, which matches only when the next token has an empty `sep`; rules differing only in it form one group (`T-057`)
- [0132](sprint-decisions.md#0132--two-kinds-of-lexical-rule-claiming-and-token-start) `_lexsplit` claims positions, `_lexrule` competes only at a token start; longest match, youngest breaks a tie; `digit+` → int stays kernel (`T-058`)
- [0133](sprint-decisions.md#0133--captures-the-action-contract-and-_lexmatch) `_cap` captures, parse-time actions, decline by `Nil` or raw text, position-set matching, `_lexmatch` (`T-058`)
- [0134](sprint-decisions.md#0134--token-groups-leave-the-kernel) `_tokengroup`/`_tokensingle` leave the kernel for ProScript rules over `_lexsplit`; `_notchars` joins `_chars` (`T-058`)
- [0135](sprint-decisions.md#0135--define-splits-its-pattern-under-proscripts-own-groups) `define` splits its pattern with `_lexmatch` under ProScript's own groups, not the live chunker (`T-060`)
- [0136](sprint-decisions.md#0136--one-pattern-value-split-at-installation) One pattern value, translated and checked at `_rule`/`_lexrule`/`_lexsplit`; `Lex` goes (`T-063`)
- [0137](sprint-decisions.md#0137--_notword-and-token-sets) `_notword W` and token sets `Only W | Except W`, positions unrestricted (`T-063`)
- [0138](sprint-decisions.md#0138--_cap-in-parse-rules) `_cap` in parse rules binds the exact span text (`T-063`)
- [0139](sprint-decisions.md#0139--sugar-candidates-for-t-036) Sugar candidates for `T-036` (`T-063`)
- [0140](sprint-decisions.md#0140--regexprs-parses-its-notation-with-its-own-lexical-and-parse-rules) `regex … end` reads its notation under its own per-call lexical and nud rules; quantifiers are macro values folded by type, `{NAME}` splices (`T-059`)

---

## Board

### Tickets

- [`T-058`](../../backlog/T-058-lexical-rules.md) Lexical rules: a regular grammar level below the token — Chunking becomes a longest match over regular rules on characters with captures; `literal_end` and `_lead` leave the kernel, token groups become sugar over lexical rules · [spec](spec_lexical-rules.md) · to test
- [`T-057`](../../backlog/T-057-glued-pattern-element.md) An adjacency pattern element (`_glued`) — A pattern cannot ask whether two tokens touch; `_glued` matches only when the next token has no whitespace before it, so `a.b`, `f(x)` vs `f (x)` or `x++` vs `x ++` become distinguishable · open
- [`T-060`](../../backlog/T-060-define-pattern-split.md) `define` splits its pattern at whitespace only — `WORDS_M` cuts a `define` pattern at whitespace, but a call is chunked under the token groups, so `define a<b = …` installs a terminal no call can spell · to test
- [`T-063`](../../backlog/T-063-one-pattern-algebra.md) One pattern algebra for both layers — Lexical and parse patterns are two value kinds with two sets of build-time checks; decide whether one pattern value, split only by `_rule`/`_lexrule`, carries a symmetric kernel of atoms and combinators, with `_opt`, `_quote` and character sets as grammar-level sugar · [spec](spec_one-pattern-algebra.md) · to test
- [`T-059`](../../backlog/T-059-regex-prs.md) `regex.prs`: regex notation for lexical rules — Once lexical rules exist (`T-058`), a `regex.prs` gives them a familiar notation — `[0-9_]+ ( \. [0-9]+ )?` — the way `ebnf.prs` gives syntax patterns EBNF notation · [spec](spec_regex-prs.md) · to test
