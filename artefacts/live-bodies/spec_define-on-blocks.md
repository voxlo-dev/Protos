# Spec — `define` on blocks, local functions

Date: 2026-10-21 · Status: done · Tickets: `T-051`, `T-052`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`.

## Goal / problem

`define` takes its body as raw text through the nesting `_quote` (ADR 0107). It builds the call
rule and `FN_… = { … }` as source text and runs them, with a trampoline rule that `_exec`s the
`FN_…` key. Since bodies parse live (`T-004`), the ordinary block machinery can carry the body.
One problem remains, which is a cycle: a rule holds its body as a value snapshot (§3.2), and the
body's `cap` must already contain that rule for a self-call to parse. A plain recapture copy
(ADR 0111 as written) does not break that cycle. This spec breaks it in the core: **every rule's
body sees the rule itself** (ADR 0113). `define` moves onto that without source text, `declare`
goes (ADR 0115), `_quote` is flat again, and local helper functions work (`T-052`).

## Scope

- **In:**
  - Core: self-sight at every rule install; `_get` on a string; `_quote` stops at the first close.
  - ProScript: `define` on a `body` slot, with the pattern built as a value; `define` yields its
    rule and installs with `_rule`, not `_register`; `declare` removed; `PLUS_M`'s numeric
    fallback through `_add`.
  - Corpus: cases for local helpers and for mutual recursion through stored blocks. Re-bless the
    cases that move (`FN_…`/`DECLARE_M` leave the dicts, trampoline frames leave the traces,
    `/* */` stops nesting).
- **Out:**
  - A grammar scope or automatic cleanup (ADR 0109).
  - Lambdas (`T-050`).
  - `for` scoping its loop variable.
  - `examples/base.prs` failing on line 23 (pre-existing, unticketed).
  - The docs are this run's docs step: konzept §3.1, §3.2, §3.4a, §5.1, §9; `docs/proscript.md`,
    including the local-function idiom and the mutual-recursion workaround; architecture; the
    decision index, with 0107 and 0111 `superseded by`.

## Approach

**Self-sight at install (ADR 0113).** `_rule`/`_ruleright` give every installed rule a private
copy of its macro: the source's `id` (as a `_scope` copy keeps it), a fresh `cache` table, and `cap` = the macro's `cap` plus the rule
itself, added at the rule's `rv`. It is **not** `Grammar.current`: rules installed elsewhere after
the macro's snapshot stay invisible, as ADR 0108 says. The rule and its body grammar reference
each other. Internally the copy's `cap` is set once, after the rule record exists, through a
mutable field written only by `Build.install_rule`. No language operation can change it
afterwards. A non-macro operand stays the BuildError it is today.

Consequences the run accepts:

- A rule body can no longer delegate to an older rule of its own head through surface syntax.
  That logic goes through a core op, or through a macro defined before the install, whose `cap`
  lacks the new rule. `PLUS_M` is the one place this applies (`A + B` → `_add A B`), and it was
  measured by running the corpus with self-sight on everywhere: 2 of 109 cases failed, both
  through `PLUS_M`.
- A body that uses its own head by accident now recurses into the stack depth limit instead of
  failing to parse.

**Names from strings.** `_get S`, where `S` holds a string, yields the key of that name. With
that, `_bind _get NAME` builds a slot from a word of the pattern text. `_get` on a key is
unchanged.

**Flat `_quote`.** `quote_literal` stops at the first closing delimiter for every delimiter pair.
ADR 0107's nesting goes, and with it the nesting of `/* */`.

**`define` (ProScript).** The rule is
`rule ebnf quote " define " PATTERN " = " " { " body BODY " } " end prec 100 run DEFINE_M`.

`DEFINE_M` builds the call rule in three steps:

1. Split `PATTERN` into words (`WORDS_M`) and build the element list from them. An upper-case
   word becomes `_bind _get WORD`; any other word becomes the word as a terminal string. A
   pattern with no terminal is rejected, as today.
2. Install `_rule 95 _pattern ELEMS _end _scope BODY`.
3. Yield that rule.

There is no `FN_…` key, no trampoline and no source text. `CALL_RULE_M`, `RULE_SOURCE`,
`BODY_SOURCE`, `DECLARE_M` and the `declare` rule go. The body is the `_bindbody` macro: its
`cap` is the grammar the `define` line parsed under, plus (through self-sight) the new rule. So a
local helper's body sees the enclosing body's grammar and can recurse.

**Mutual recursion (ADR 0115).** Functions installed with `define` cannot call each other
cyclically: the earlier one's snapshot lacks the later one. The idiom for that case is stored
blocks: `ISEVEN_M = { … run ISODD_M … }`. `run KEY` reads the key at call time.

**Bookkeeping (ADR 0114).** `define` installs with `_rule`, not `_register`. `PROSCRIPT_RULES`
holds only ProScript's own syntax. `UNLOAD_PROSCRIPT` leaves user functions installed, and their
bodies keep running on their `cap`. A helper removed with `_unrule` therefore never becomes a
stale entry in that list.

**Local function idiom.** Inside a body:
`local H = define helper X = { … }` · `… run helper 3 …` · `_unrule H`.

## Behaviour delta

- Every rule's body sees the rule itself: it runs a private copy whose grammar is the macro's
  `cap` plus that rule. A body parses calls to its own rule at any depth. It sees no other rule
  installed after the macro's snapshot.
- A rule body cannot reach an older rule of its own head through surface syntax.
- `_get` on a string yields the key of that name.
- `_quote` ends at the first closing delimiter, for every delimiter pair. `/* /* */ */` ends at
  the first `*/`.
- `define P = { … }`:
  - It installs the call rule directly on the body block and yields the rule.
  - It creates no dict key.
  - The body sees the grammar of the `define` line plus its own rule.
- `declare` does not exist. Mutual recursion goes through stored blocks and `run KEY`.
- A `define` inside a body installs a helper that the body's following units can call:
  - The helper may recurse.
  - `_unrule` on the yielded rule removes it, and after that the body's later units no longer
    parse a call to it.
  - Removal is manual. A RunError before the `_unrule` leaves the rule installed (ADR 0109).
- A recursive outer function shadows its helper per level. Each level's `_unrule` removes only
  its own rule, so the level above sees its own helper again.
- `UNLOAD_PROSCRIPT` removes only ProScript's own rules. Functions from `define` stay installed.

## Components

- **`lib/types.ml`**: `macro.cap` becomes `mutable`. Its comment states that only
  `Build.install_rule` writes it, once, to tie the self-sight cycle.
- **`lib/build.ml`**: `install_rule` makes the private copy (same id, fresh
  `Hashtbl.create` cache) before building the rule record, and sets
  `cap <- Grammar.add_at m.cap stamped ~v:stamped.rv` after stamping. The grammar receives the
  same record as the rule's macro. Prototype: about 6 lines, measured green on all 276 unit tests.
- **`lib/eval.ml`**: `Get` accepts a char sequence and yields `Key` of its text. `Mkslot`
  accepts the same, either through `_get` or directly if it evaluates its name node without
  `Get`. The error message for a non-key/non-string operand keeps its shape.
- **`lib/parse.ml`**: `quote_literal` drops the depth counter and stops at the first closer.
  Its comment loses the ADR 0107 sentence.
- **`examples/proscript.prs`**:
  - `define` per Approach; `declare`, its helper and its comment go.
  - `PLUS_M`'s numeric branch becomes `_add A B`, and its section comment says why.
  - The section head of the function block is updated (terse comments, per memory).
- **Tests (extend existing files):**
  - `test/test_eval.ml`:
    - a rule body parses a call to its own rule;
    - a rule installed after the macro's snapshot stays invisible inside it;
    - the private copy keeps the source's id but not its cache;
    - installing one macro in two rules gives each rule its own self-sight;
    - `_get` on a string, and `_bind _get S` with a string name.
  - `test/test_quote.ml`: flat quote with differing delimiters; nested `/* */` ends at the first
    close. The existing nesting tests are rewritten to the flat rule.
  - Any unit test that asserts "a self-call in a rule body is a ParseError" is rewritten to the
    new rule (memory: contract tests miss old-model tests).
- **Corpus (`corpus/`):**
  - New `fn-local-helper`: a body defines a helper, calls it, `_unrule`s it, and a later call in
    the same body is a ParseError.
  - New `fn-local-recursive`: a recursive helper.
  - New `fn-recursive-outer-helper`: a recursive outer function with its own helper; each level
    sees its own after the inner one is removed.
  - New `fn-unload-keeps-functions`: define, unload, then call in core syntax.
  - `fn-declare` becomes `fn-mutual-blocks`: the even/odd pair through stored blocks.
  - New `fn-local-helper-gone`: the call after `_unrule` is a ParseError (split out of
    `fn-local-helper`, because an error case records no trace).
  - `quote-nested-comment` becomes `quote-flat-comment`.
  - Re-blessed and reviewed with `git diff corpus/`: the `fn-*` cases, `quote-nested-comment`,
    `writer-hygiene`, `arith-precedence`, `proscript-*`, and every `out.dict` that listed
    `DECLARE_M`.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** self-sight install and `_get` on strings (eval); flat quote (quote); ProScript
  `define`, helpers and the `PLUS_M` fallback end to end through the corpus.
- **Smoke script:** —
- **Delegation:** inline
- **e2e test case:** —

## Implement packages

1. **Core: self-sight, `_get` on strings, flat `_quote`** · ticket: `T-051` · files:
   `lib/types.ml`, `lib/build.ml`, `lib/eval.ml`, `lib/parse.ml`, `test/test_eval.ml`,
   `test/test_quote.ml`, plus `examples/proscript.prs` for the one-line `PLUS_M` fix, so the
   corpus does not overflow the stack
   - [x] `_rule 10 _pattern _word f _bind N _end _macro … f … _end` installs a rule whose body
     parses and runs a call to `f`
   - [x] a rule installed after the macro's snapshot is invisible inside its body
   - [x] `_get` on a string yields the key; `_bind _get S` with a string name builds the slot
   - [x] `_quote` with differing delimiters stops at the first close; the nesting tests are
     rewritten, not silently deleted
   - [x] new unit tests green; `dune build` without warnings; the corpus moves only where flat
     comments and self-sight are expected to show
2. **ProScript `define` without source text, `declare` removed** · ticket: `T-051` · files:
   `examples/proscript.prs`, `corpus/`
   - [x] `define` builds no source text and creates no key; `declare` and `CALL_RULE_M` are gone
   - [x] `fn-factorial`, `fn-fibonacci`, `fn-mixfix`, `fn-no-terminal`, `fn-two-calls`,
     `fn-getter` and `fn-local` keep their printed output. The dict and trace diffs are only the
     expected ones.
   - [x] `fn-declare` is replaced by `fn-mutual-blocks` with the same printed results
   - [x] `define` no longer `_register`s
   - [x] the corpus is re-blessed and reviewed, with `git status corpus/` checked after the bless
3. **Local functions** · ticket: `T-052` · files: `corpus/`, `examples/proscript.prs` only if
   needed
   - [x] the four new corpus cases exist with hand-approved outputs
   - [x] a helper is callable on the next unit, recurses, and is gone after `_unrule`
   - [x] a recursive outer function's levels each remove only their own helper
   - [x] `UNLOAD_PROSCRIPT` after defining functions and local helpers is no RunError

## Acceptance criteria

- [x] a function body defines a helper, calls it on the next line and removes it with `_unrule`;
  the helper recurses; all of it is in green corpus cases
- [x] every rule sees itself from its own body; foreign later rules stay invisible
- [x] `define` builds no source text, `declare` is gone, and no dict key outlives a function
- [x] `_quote` stops at the first close
- [x] `examples/brainfck.prs` and the other examples that ran before still run
- [x] `dune test` green
