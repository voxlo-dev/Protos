# Spec — Bootstrap readers

Date: 2026-11-24 · Status: done · Tickets: `T-089`, `T-090`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

`parse.ml`'s `nud` still holds 18 reader words as match arms (`_macro`, the four pattern blocks,
`_word`, the slot words, `_bindin`, `_bindtype`, `_collect`, `__rule__`, `__ruleright__`,
`__activate__`), so a program can neither see nor extend how a macro, a pattern or a slot is read.
ADR 0173 replaces them by one interpreter word, `__bootstrap__ K N`, every reader form a native
carrying its own pattern, installed by the prelude's first lines; ADR 0174 puts `_bindbody` and
`_bindin` over one native. How that is built is decided in ADR 0177. `T-090` rides along: ebnf's
`run` slot cannot take a native, so ProScript spells its native overloads as
`_register _rule … __ADD__`.

## Scope

- **In:** `__bootstrap__`; a pattern on every native, `_fix` dropping the fixed operand's slot; the
  reader natives `__MACRO__`, `__PATTERN__`, `__WORD__`, `__SLOT__`, `__COLLECT__`; the body
  balance across every `_end` opener; reader diagnostics; the prelude rewritten onto
  `__bootstrap__`; the old parser arms, `__rule__`/`__ruleright__`/`__activate__` and the parser's
  prim table gone; ebnf `run` over any body value (`T-090`); bubblesort parse time before/after.
- **Out:** turning the op lines into `__bootstrap__` lines (ADR 0173: they stay
  `_activate _rule _OP_PREC …`); `_end` openers derived from the grammar (the opener set stays
  `Lex.is_end_opener`); a cursor-grammar value (`T-053`); `konzept.md`/`architecture.md`/
  `proscript.md` prose beyond the per-run docs step (close-sprint batch).

## Approach

A native's pattern is a `pel` list with exactly one slot per operand, in operand order — the
1:1 slot↔operand mapping native-bodied rules already rely on (ADR 0161). A native without a
pattern of its own gets the default: one `_bindraw` atom per operand. `_fix N I V` derives a native
whose pattern lacks slot I (counted left to right, through `_alt`/`_opt`/`_cap`), so one native
serves several surface words. `__bootstrap__ K N` reads K as a raw token and N as one tightest
atom, evaluates N to a native with a pattern, builds the rule `_word K` + pattern at
`Grammar.tightest` with N as body through `Build.build_rule`, and activates it. A native-bodied rule
already runs without an activation, so "reduced without a frame" holds unchanged.

Package 1 adds the mechanism beside the old arms, testable under fresh keywords
(`__bootstrap__ mymacro __MACRO__`); package 2 switches the prelude over and deletes the arms, so
the corpus runs against the new readers in one step; package 3 is `T-090`.

## Behaviour delta

- **`__bootstrap__ K N`** — the only word the parser knows. K one token taken raw (any word); N one
  tightest atom yielding a native (a `_fix` expression included). Installs and activates the nud
  rule `K` + N's pattern, prec `Grammar.tightest`, body N, and yields the rule value. N not a native
  → RunError naming `__bootstrap__`. Rules installed this way are ordinary rules: shadowable,
  deactivatable, visible in the dump.
- **Native patterns.** Every native has a pattern, one slot per operand; the default is a
  `_bindraw` atom each. `_fix N I V` drops slot I as it drops operand I.
- **Reader natives** (natives 44 → 49), the words the prelude installs:

  | Word | Line in the prelude | N's pattern (after K) |
  | --- | --- | --- |
  | `_macro … _end` | `__bootstrap__ _macro __MACRO__` | body slot, `_end`; yields the macro |
  | `_pattern`/`_opt`/`_rep`/`_alt … _end` | `__bootstrap__ _opt _fix __PATTERN__ 0 1` … | `__PATTERN__ KIND ELEMS`: KIND atom, then `_rep _collect _bind E _end` `_end`, each E one atom |
  | `_word T` | `__bootstrap__ _word __WORD__` | `_cap X _notword "\n"`; yields the token's text |
  | `_bind`, `_bindtype`, `_bindraw`, `_binddefer`, `_bindin`, `_bindbody` | `_fix` chains over `__SLOT__` | `__SLOT__ MODE A NAME KEY`: MODE and A atoms, then `_alt _cap NAME _notword "\n" "_get" | _word _get _bindraw KEY _end` |
  | `_collect S` | `__bootstrap__ _collect __COLLECT__` | default (one raw atom) |
  | `_rule`, `_ruleright`, `_activate`, `_fix` | `_fix __RULE__ 0 0` / `… 0 1`, `__ACTIVATE__`, `__FIX__` | default |

  `__PATTERN__` KIND: 0 `_pattern`, 1 `_opt`, 2 `_rep`, 3 `_alt`. `__SLOT__` MODE: 0 type (A the
  type id; `_bind` = A 0), 1 raw, 2 defer, 3 in (A the grammar; `_bindbody` = A nil) — `_bindbody`
  and `_bindin` are one native as ADR 0174 decided, under the family name `__SLOT__` (ADR 0177).
  The modes are stored as `_PAT_*` / `_SLOT_*` keys once `_store` exists; the bootstrap lines ahead
  of it spell them as ints.
- **Slot names are raw tokens** (ADR 0177): the token after a slot word is the name, never parsed,
  so no installed rule shadows it (ADR 0065 holds). `_bind _get X` names the slot by the key X
  holds, as today. A missing name (newline, end of input) is a ParseError naming the slot word; a
  number token is a RunError at eval (`a slot name must be a word, got the number 5`, by
  `Lex.num_of_chunk`).
- **Body balance.** A body slot whose stop terminal is `_end` balances every `Lex.is_end_opener`
  word, not only the terminal before it — for every rule, user rules included. A body slot opened
  by `_macro` never passes an inner whole `_macro … _end` through: `_macro _macro x _end _end`
  still yields a macro whose body is `_macro x _end`.
- **Diagnostics.** A ParseError raised while reading any native-bodied rule (readers and ops alike,
  `_print: unexpected end of expression unit`) names that rule's head, the innermost one once: `_macro: expected terminal "_end"`,
  `_bind: …` for a missing name. A stray `_end` in operand position keeps today's message (the
  `nud` check stays, as a diagnostic that builds nothing).
- **Static guards.** `_macro … _end` and `_word x` are rule applications, so the parser's static
  guard no longer judges them: a sort mismatch is a RunError at coerce, and a `_word` operand no
  longer drops dispatch candidates at parse time.
- **Sub-grammars lose the readers.** A body read under `_bindin G`/`_parse G` sees `_macro`,
  `_pattern`, `_bind`, … only if G holds them — as the ops since `T-038`. Measured by the corpus,
  not assumed.
- **`T-090`.** ebnf's `run` slot is a plain slot (`run BODY`, no `macro`): a brace or `_macro` body,
  a key naming a macro, or a native all pass; `_register` hands the value to `_rule`, which accepts
  a native as before. ProScript writes `rule ebnf int A "+" int B end prec 60 run __ADD__`.

## Components

- `lib/types.ml` — `prim` gains `pat : pel list` (never empty for an operand-taking native; the
  default is built by a constructor in `native.ml`).
- `lib/native.ml` — `mk`/`op*` fill the default pattern; `fix` drops slot I from `pat`; new prims
  `op_macro`, `op_pattern` (one family, replaces the four `block`s), `op_word`, `op_slot`
  (replaces `op_mkslot`/`op_bindin`/`op_bindtype`), `op_collect` (gains its dict name),
  `op_bootstrap` (syntax-only, name ""). `syntax` shrinks to `[op_bootstrap]` in package 2.
- `lib/parse.ml` — a `__bootstrap__` arm (raw K, tightest N → `NCore`); package 2 deletes
  `capture_build`, `parse_pattern_block`, `slot_literal`, `bindin_literal`, `bindtype_literal` and
  the `_macro`/`_word`/`_bind*`/`_collect`/`__rule__`/`__activate__` arms; `body_slice` balances
  every `_end` opener when its stop is `_end`; `wrap_body` skips the pass-through for a `_macro`
  opener; the reader-diagnostic prefix.
- `lib/build.ml` — `bind_kws`/`bind_kw_typ` go once the parser no longer reads slot words;
  `bind_kw_of` stays for dumps (`_bindtype N <tag>@X`, `nil@X` unchanged).
- `lib/defaults.ml` — preloads the five new natives.
- `kernel/prelude.prs` — the bootstrap block first, then the `_store` lines (`_SLOT_*`, `_PAT_*`
  beside the other mode keys), then the op lines in `_activate _rule …` spelling.
- `examples/ebnf.prs` (`run` slot), `examples/proscript.prs` (native overloads) — `T-090`.
- Tests: `test/test_parse.ml`, `test/test_native.ml`, `test/test_eval.ml` (uses `__rule__`),
  `test/helpers.ml`; corpus outs where a message or a dump line changes.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `__bootstrap__` (install, shadowing, non-native N); `fix` pattern dropping
  (default and custom patterns, a slot inside `_alt`); each reader native via a fresh keyword;
  `_end` balance with nested blocks in a user body rule; the `_macro _macro … _end _end` case;
  reader diagnostics (unterminated `_macro`/`_pattern`, slot word without a name, stray `_end`);
  T-090 via a corpus case or proscript test. Extend the existing suites, no new test file per
  module.
- **Smoke script:** —
- **Delegation:** delegated
- **e2e test case:** —

## Implement packages

1. **Native patterns and `__bootstrap__`** — the mechanism beside the old arms · ticket: `T-089` ·
   files: `lib/types.ml` (`prim`), `lib/native.ml` (`mk`, `fix`, new prims, `syntax`, `all`),
   `lib/defaults.ml`, `lib/parse.ml` (`nud`, `body_slice`, `wrap_body`, `apply_nud`), `lib/build.ml`
   (`build_rule` is reused, not changed)
   - [x] Every prim carries a pattern with one slot per operand; `fix` drops slot I; unit tests for
     both, a slot inside `_alt` included.
   - [x] `__bootstrap__ K N` installs and activates `K` + pattern at tightest with N as body; N not
     a native is a RunError; the rule is shadowable.
   - [x] `__MACRO__`, `__PATTERN__`, `__WORD__`, `__SLOT__`, `__COLLECT__` exist as dict natives
     with the patterns in the Behaviour delta, and installed under fresh keywords they build the
     same values as the old arms (unit tests compare against the old spelling).
   - [x] Body slots stopping on `_end` balance every `_end` opener; a `_macro`-opened body never
     passes a whole inner macro through.
   - [x] Reader ParseErrors carry the innermost reader head.
   - [x] `dune test` green (the old arms still serve the prelude; no corpus change expected).
2. **Prelude onto `__bootstrap__`, old arms gone** — ticket: `T-089` · files:
   `kernel/prelude.prs`, `lib/parse.ml`, `lib/native.ml`, `lib/build.ml`, `test/*.ml`, `corpus/`
   - [x] Bubblesort n=200 measured on `6877a7e` (the commit before this spec) and after this
     package, both builds in one session (load time and total, as
     `spec_typed-slots-dispatch.md`'s Results did), recorded in Results.
   - [x] The prelude begins with the bootstrap block; `__rule__`/`__ruleright__`/`__activate__`
     and every reader arm are gone from `parse.ml`; `__bootstrap__` is the only parser word
     (plus the stray-`_end` diagnostic).
   - [x] Unit tests and corpus green; every changed corpus `out.*` reviewed case by case and
     listed in the report with its reason (expected: messages only); blessed in this package and
     `git status corpus/` checked after.
   - [x] `brainfck.prs` and every `examples/*.prs` the corpus does not cover still run.
3. **ebnf `run` takes a native** — ticket: `T-090` · files: `examples/ebnf.prs`,
   `examples/proscript.prs`, corpus
   - [x] `run BODY` is a plain slot in both `rule` forms; brace, `_macro`, key and native bodies
     all work (a corpus case or test covers `run __ADD__`).
   - [x] Every `_register _rule … ebnf … __NAME__` line in `proscript.prs` reads
     `rule ebnf … end prec N run __NAME__`; unit tests and corpus green.

## Acceptance criteria

- [x] `parse.ml` knows `__bootstrap__` as its only word; every reader form is a prelude-installed
  rule over a native with a pattern; natives 49.
- [x] Slot names are never parsed; `_bind _get X` still names by the held key.
- [x] Nested `_end` blocks inside any `_end`-closed body slot balance.
- [x] Unit tests and corpus green; corpus changes are messages only, each reviewed.
- [x] Reader errors name the reader word (unterminated `_macro`/`_pattern`, missing slot name,
  stray `_end`).
- [x] Bubblesort n=200 before/after recorded in Results, same session.
- [x] ProScript's native overloads read `rule ebnf … run __NAME__`.

## Results

Measured 2026-11-24 on one machine in one session, back to back, two rounds alternating base and
result, both built fresh (`dune build`) and run with `python bench/bench.py -c load -c bubblesort -r 7`
(7 runs per size, seed 42). The base is `6877a7e` (the commit before this spec) in a temporary
worktree; the result is `16499e8`. Medians (min to max), round 1 / round 2:

| case | n | base `6877a7e` | result `16499e8` |
| --- | --- | --- | --- |
| load (ProScript alone) | 0 | 0.235 s (0.232-0.248) / 0.235 s (0.230-0.235) | 0.251 s (0.235-0.261) / 0.245 s (0.234-0.260) |
| bubblesort | 50 | 0.268 s / 0.270 s | 0.271 s / 0.284 s |
| bubblesort | 100 | 0.364 s / 0.368 s | 0.368 s / 0.369 s |
| bubblesort | 200 | 0.732 s (0.728-0.744, 2.1%) / 0.726 s (0.709-0.733, 3.3%) | 0.722 s (0.718-0.742, 3.2%) / 0.724 s (0.719-0.747, 3.8%) |

Total at n=200 does not move (0.726-0.732 s against 0.722-0.724 s, inside the 2-4% bands). Load time
grows by about 0.01 s (0.235 s to 0.245-0.251 s, roughly 4-7%, the bands 2-11%): the prelude installs
13 more rules (the reader words) and the readers are rules applied per use instead of parser arms, which only the load
(every `_macro`/`_pattern`/slot word of ProScript) sees; the sort body is parsed once, so its
steady-state cost is unchanged.
