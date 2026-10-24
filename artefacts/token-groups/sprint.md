# Sprint — token-groups

Date: 2026-10-22 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**Chunking becomes grammar.** Today a token ends only at whitespace, so `f(x)`, `ARR[CUR]`,
`a<=b` or brainfck's `+++[>+<-]` need spaces. Comments and strings need them too: `//x` is a word,
and `" rule "` is how the string `rule` is written. The sprint lets a program declare character
groups (`T-056`). A group boundary splits tokens, and each group is a rule value that `_unrule`
withdraws. ProScript declares its groups, and every string in ProScript, `ebnf.prs` and the corpus
migrates to the verbatim quote rule. `T-039` follows as "split": the kernel keeps only `digit+`, and
`numbers.prs` builds every other literal through a literal rule (`_lead`). A warm-up fix
comes first (`T-054`), and `T-055` is an optional tail.

**Acceptance signal:**
- ProScript code reads without spaces at group boundaries: `f(x)`, `ARR[CUR] = 1`, `"Hallo Welt"`
  verbatim, `//comment`.
- `brainfck.prs` runs `+++[>+<-]` once it declares its own single-char group after
  `UNLOAD_PROSCRIPT`, and a group withdrawn with `_unrule` gives its characters back.
- `3.14`, `1e-5` and `1..10` chunk as before; a program without declarations chunks exactly as
  today.
- The whole corpus and every example are green after the migration.
- With ProScript loaded, `3.14`, `1e-5`, `0xFF`, `1_000` and `0b1010` read as numbers, built by
  `numbers.prs`. The kernel reads only `digit+`.

## Non-goals

- **An adjacency pattern element** (`_glued`, `T-057`). Literals go through `_lead` instead
  (ADR 0124).
- **Longest-match against the terminal set.** Groups are declared, so the tokenizer stays
  independent of the grammar.
- **The base layer** (`T-053`) and the minimal kernel (`T-036`). Whether groups belong to a layer
  below ProScript is their question.
- **Slot-end parser work** (`T-048`). It touches the same bug surface and waits until after this
  sprint.

## Behaviour context

No `behaviour.md`; `konzept.md` is the slice. What holds today:

- §1.2: the whole source is tokenized up front, independent of the grammar. Then each unit is
  parsed under the current grammar and evaluated.
- §1.3: chunking at whitespace is the one hard layer and cannot fail. The number form is matched
  over the whole chunk. Every token carries `raw` and `sep`, which is what `_quote` needs.
- §3.1: a rule is a value, and `_rule`/`_unrule` create a new global grammar version, effective
  from the next unit. A younger rule shadows an older one (ADR 0093).
- §3.4a: a `_quote`'s content is the source between its delimiters, minus at most one whitespace
  character at each end (`" "` is the empty string).
- §9 / `docs/proscript.md`: `FOR_M` declares its loop variable a local of the caller's innermost scope (T-054, done in this sprint); on top level it still lands in the dict.

What shall change:

- §1.3: chunking also splits at the boundaries of declared groups. Undeclared characters form the
  word group, and the number form is munched before groups apply.
- §1.2: a grammar change involving a group re-chunks the unread rest of every source stream on the
  stack. Tokens already read, captured bodies among them, keep their chunking.
- §3.1: a rule is a syntax rule or a char group.
- §3.4a: only a separator that chunking needed is trimmed.
- §1.4 / §9: core `_lshift`/`_rshift` (int only, `_rshift` arithmetic, count 0..62); ProScript `<<` `>>` at prec 73, one above `&` (`docs/proscript.md` still lacks them).
- §1.3 / §1.4 / §3 / §9: the tokenizer reads only `digit+` as a number. A digit-led chunk keeps
  its literal extent, `_lead` literal rules fold such words at parse time, `_float M E` builds
  M·10^E (`_float X 0` is the old cast), and `_int`/`_float`/`_char` read no text. ProScript imports `numbers.prs` (`T-039`,
  `spec_numbers.md`).
- §9: ProScript declares its groups at the top, and its strings and terminals are written without
  padding.

## Decisions

- [0116](sprint-decisions.md) Token groups are grammar: `_tokengroup` (runs join) and `_tokensingle` (one char per token) return rule values, global and withdrawn by `_unrule`; undeclared characters form the word group
- [0117](sprint-decisions.md) Numbers stay lexical: the chunker munches the number form before groups apply (`T-039`) · superseded by 0123
- [0118](sprint-decisions.md) Only unread text re-chunks; tokens already read, captured bodies included, keep their chunking
- [0119](sprint-decisions.md) `_quote` trims a whitespace character only where chunking needed it as a separator (revises the §3.4a content rule)
- [0120](sprint-decisions.md) `for` declares its loop variable in the caller's innermost scope; a true loop scope would need a kernel extension (`T-054`)
- [0121](sprint-decisions.md) ProScript declares its token groups after loading `ebnf.prs`; brainfck shadows them with a younger single group instead of unloading (`T-056`)
- [0122](sprint-decisions.md) Token-group changes reach only the live grammar, never body grammars (`T-056`)
- [0123](sprint-decisions.md) Numbers split: the kernel lexes only `digit+`, a digit-led chunk keeps its literal extent (`T-039`)
- [0124](sprint-decisions.md) Literal rules: `_lead` matches a word by its first character, folded at parse time and memoised, handing the text back declines (`T-039`)
- [0125](sprint-decisions.md) `_int`/`_float`/`_char` are type builders without text; `_float M E` builds M·10^E; text → number is `numbers.prs` (`T-039`)

---

## Board

### Tickets

- [`T-054`](../../backlog/T-054-for-leaks-loop-variable.md) `for` leaks its loop variable — `for X in … do` writes `X` into whatever frame holds it, the global dict when nothing declared it, so the loop variable outlives the loop unless the caller declares it `local` first · done
- [`T-039`](../../backlog/T-039-numbers-as-grammar.md) Numbers as grammar — The tokenizer still decides what a number is; it could emit only words, with a nud rule in `core.prs` recognising numbers — then even the number grammar is written in Protos · done · [spec](spec_numbers.md)
- [`T-056`](../../backlog/T-056-token-groups.md) Token groups: chunking becomes grammar — `_tokengroup`/`_tokensingle` declare character groups whose boundaries split tokens, as rule values withdrawn by `_unrule` · done · [spec](spec_token-groups.md)
