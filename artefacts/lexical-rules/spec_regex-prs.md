# Spec — `regex.prs`

Date: 2026-10-31 · Status: approved · Tickets: `T-059`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

Lexical rules (`T-058`, `T-063`) are written as raw pattern elements. `numbers.prs` spells
`[0-9]+(_[0-9]+)*` as `_chars "0123456789" _rep _chars "0123456789" _end _rep …`. Regular
expressions are the notation everybody knows for regular languages. Protos' thesis is that such a
notation is a library, not kernel syntax. `examples/regex.prs` provides it the way `ebnf.prs`
provides EBNF: core instructions only, yielding pattern values, and loading with or without
ProScript. `numbers.prs` is rewritten on it as the acceptance case.

## Scope

- **In:**
  - `examples/regex.prs` with the `regex … end` notation:
    - literals and character classes `[a-z_]` / `[^…]`, plus `.`;
    - `?` `*` `+`, groups `( )`, alternation `|` with empty branches;
    - escapes `\x`, plus `\n` `\t` `\r` `\d` `\w` `\s`;
    - named captures `(?<NAME> …)`;
    - `{NAME}`, which splices a stored pattern (as in Flex);
  - `proscript.prs` loading it beside `ebnf.prs`;
  - `numbers.prs` rewritten on it;
  - corpus cases;
  - a reading section in `docs/proscript.md`.
- **Out:**
  - backtracking features (backreferences, lookaround), lazy quantifiers, counted repetition
    `{n,m}`, anchors `^` `$`;
  - any kernel change.

## Approach

**The notation parses itself with the language's own means** (ADR 0140). `regex` is a `_quote`
rule up to the word `end`, as `ebnf` is. Its macro brackets the cut-out text as `( … )`, with
newlines turned into spaces. It then installs, for this one call:

- two `_lexsplit` rules: every non-whitespace character is a token, and `\` plus one character
  (a space included) is one token;
- nud rules for `(`, `[`, `{`, `.`, `?`, `*`, `+` and `|`;
- one literal nud per remaining ASCII punctuation character. These shadow the live grammar's nuds
  on the same characters (ProScript's `-`, `"`, `!` …).

It runs the text with `_exec`, then `_unrule`s every rule it installed, youngest first. Because the
splits are the youngest claiming rules, they win every position. The re-chunks on install and on
`_unrule` (ADR 0118) restore the driving sources.

**Values per token.** An unseparated `_rep` element parses as one atom (`Grammar.tightest`), so no
led rule ever folds inside a group. Each atom evaluates to a value, and a fold macro reads the
values by type:

| Value | Comes from | Fold |
| --- | --- | --- |
| pattern (3) | a letter (the char split's action), `.`, `[…]`, `( … )`, `{NAME}` | becomes the pending element |
| string (23) | an escape (its action), a literal punctuation nud | one character → `_pattern S _end`, several (`\d`) → `_chars S` |
| int (5) | a digit (kernel `TNum`) | the digit character |
| macro (2) | `?` `*` `+` `\|` | runs: `?` → `_opt`, `*` → `_rep`, `+` → `X _rep X _end` on the pending element; `\|` closes the branch |

The group rule `( _opt ? < NAME > _end <elements> )` folds its elements into a sequence, or into
an `_alt` of its branches in source order, and wraps the result in `_cap NAME` when it is named. A
class `[…]` captures its raw text with a parse `_cap` (ADR 0138). A character loop then skips
unescaped whitespace, reads `^` at the start as negation, expands `a-z` ranges and resolves
escapes, and yields `_chars S` or `_notchars S`.

## Behaviour delta

- **§9 `regex <expression> end`** (from `examples/regex.prs`, which `proscript.prs` loads after
  `ebnf.prs`, before its token groups) yields a pattern value usable by `_lexrule`/`_lexsplit`,
  and by `_rule` where no character element occurs.
  - Whitespace, newlines included, is insignificant. A space is written `\ ` or `\s`.
  - `c` is the character itself; a digit is too. `\c` is `c`, except `\n` `\t` `\r` (the control
    character) and `\d` `\w` `\s` (`[0-9]`, `[A-Za-z0-9_]`, space/tab/newline/return).
  - `[…]` is `_chars` and `[^…]` is `_notchars`:
    - members are characters, `a-z` ranges and escapes;
    - `-` at either end is literal, and so is `^` anywhere but first;
    - `]` is written `\]`.
  - `.` is any non-whitespace character (`_notchars " "`).
  - `X?` `X*` `X+` are `_opt X`, `_rep X` and `X _rep X _end`, applied to the preceding element.
    A quantifier with no element before it is a `RunError`.
  - `( … )` groups. `A|B|…` is an `_alt` in source order, and an empty branch is the empty pattern.
  - `(?<NAME> …)` is `_cap NAME …`. Under `*`/`+` it is the `_cap`-inside-`_rep` `BuildError`,
    raised at install.
  - `{NAME}` splices the pattern stored under NAME at the time `regex` runs.
  - Limits, as for `ebnf … end`:
    - the word `end` cannot occur inside;
    - `regex.prs` itself must be read before any token group exists;
    - a malformed expression aborts the run with the rules still installed.
- **§9 `numbers.prs`** is lexical rules plus their actions, written in `regex … end`. Every
  number form it reads today reads the same.

## Components

- **`examples/regex.prs`** (new). Core instructions only, `RX_`-prefixed scratch keys, and a `;`
  comment rule that it removes again with `_unrule`, as `ebnf.prs` does.
  - **Constants:** `RX_SP`, `RX_BS`, `RX_DIGITS`, `RX_WORDC`, `RX_SPACES` and `RX_PUNCT`, plus the
    escape table `RX_ESC_K` (`ntrdws`) and `RX_ESC_V` (a list of strings).
  - **`RX_LOOK_M`:** escape character `RX_LC` → character set `RX_LV`.
  - **Tokenizer:** `RX_CHAR_P`/`RX_CHAR_M` (the action yields `_pattern C _end`, never the raw text,
    which would decline) and `RX_ESC_P`/`RX_ESC_M`.
  - **Fold:**
    - `RX_ON`, a dispatch list by `_typeof`;
    - `RX_FLUSH_M`;
    - the quantifier and bar macros `RX_Q_OPT`/`RX_Q_REP`/`RX_Q_ONE`/`RX_Q_BAR`;
    - `RX_SEQ_M` (element list `RX_L` → pattern).
  - **Rules:** `RX_GRP_P`/`M` (one `(` rule with `_opt ? < … >`, since two rules on one head shadow
    each other), `RX_CLS_P`/`RX_CLS_M` (the class loop), `RX_REF_P`/`M` and `RX_ANY_P`/`M`.
  - **Entry:** `RX_M` and `_rule 95 _quote _word regex _bind RX_SRC _word end _end RX_M`.
- **`examples/proscript.prs`:** `_read REGEX _word regex.prs` / `_exec REGEX` directly after the
  EBNF import.
- **`examples/numbers.prs`:**
  - `NUM_DECS`/`NUM_HEXS`/`NUM_BINS` and `NUMBER_RULE` written as `regex … end`;
  - the actions and `NUMBER_PARSE_M` unchanged;
  - the banner says it is built on `regex.prs`.
- **`dune` (root):** `examples/regex.prs` joins the corpus rule's `deps` beside `ebnf.prs`.
- **`corpus/`:** the new cases from package 1.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** the corpus is the suite. No OCaml changes, so there are no unit tests.
  - `regex-notation` (core-only):
    - every construct dumped as a pattern;
    - a regex installed with `_lexrule` and run through `_lexmatch` on matching and non-matching
      texts, captures included.
  - `regex-proscript`, under ProScript:
    - literal punctuation that ProScript has nuds for;
    - `{NAME}`;
    - a multi-line expression;
    - ProScript chunking and parsing normally after a `regex` call.
  - The existing number cases are the acceptance net for package 2 and stay unchanged in
    `out.trace`.
- **Smoke script:** —
- **Delegation:** inline
- **e2e test case:** —

## Implement packages

1. **`regex.prs`** — move the scratch prototype into `examples/regex.prs`. Add the class loop,
   newline → space, and the quantifier-without-operand error. Wire the root `dune` and add the two
   corpus cases. · ticket: `T-059` · files: `examples/regex.prs`, `dune`,
   `corpus/regex-notation/`, `corpus/regex-proscript/`
   - [ ] Every construct of the Behaviour delta yields the stated pattern (`regex-notation` dumps).
   - [ ] It loads and works core-only and under ProScript, and ProScript parses normally after a
     call (`regex-proscript`).
   - [ ] `dune test --force` is green. The bless adds exactly the two new case directories.
2. **`numbers.prs` on `regex.prs`** — load `regex.prs` in `proscript.prs` and rewrite the
   patterns of `numbers.prs` in the notation. · ticket: `T-059` · files: `examples/proscript.prs`,
   `examples/numbers.prs`
   - [ ] `NUMBER_RULE` and its three digit-run patterns are `regex … end` expressions.
   - [ ] After a bless, `git diff --name-only corpus/ | grep -v out.dict` is empty, and
     `git status --short corpus/ | grep -v '^ M'` shows nothing new or deleted.
   - [ ] Every example runs as before.

## Acceptance criteria

- [ ] `examples/regex.prs` uses core instructions only and loads with and without ProScript.
- [ ] Classes, ranges, negation, `.`, `?` `*` `+`, groups, alternation, escapes, named captures
  and `{NAME}` build the patterns the Behaviour delta states.
- [ ] Installing a `regex` pattern with `_lexrule` matches exactly the texts the expression
  denotes (`_lexmatch` probes).
- [ ] `numbers.prs` is lexical rules plus actions in `regex … end`, and every number form reads
  as before (no `out.trace` change in the corpus).
- [ ] `docs/proscript.md` reads `regex.prs` section by section.
- [ ] `dune test --force`: all unit tests and the whole corpus green.
