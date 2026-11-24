# Spec — Typed slots and dispatch by slot sort

Date: 2026-11-24 · Status: active · Tickets: `T-080`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

A slot's sort is one axis inside (`slot.sort` holds a `ttag`, `coerce` is generic), but the surface
spells it as four words, int and float have no tag, and a sort only *checks*. ProScript's `+` and
`==` are one rule each whose macro branches on `_typeof`, so a numeric `a + b` costs 88
activations (`T-071`). Parsing cannot pick an overload, since operand values exist only at eval,
but binding can: every operand is evaluated before any slot binds, and parser-equal rules already
parse as one group. Decided in ADR 0176.

## Scope

- **In:** `_bindtype T X`; `TInt`/`TFloat`; `TSeq TNil` accepting any sequence; dispatch groups of
  parser-equal rules (grammar, parser, evaluator); ebnf sort words `int`/`float`/`string`/`seq`;
  ProScript `+`, `==`, `!=` as dispatch groups; bubblesort n=200 re-measured, both builds in one
  session.
- **Out:** the other ProScript operators as native bodies (`T-071`); user types (`T-061`, this
  only leaves the id space open); `_bindtype` as a native (`T-089` converts the slot words);
  `konzept.md` §3 rewrite beyond this delta (per-run docs only).

## Approach

**Type ids.** `ttag` gains `TInt` (id 5) and `TFloat` (id 6), so the tag space equals `_typeof`'s
value space minus native (9). `_bindtype T X` resolves T at eval to its tag; `_bind X` stays as the
word for id 0. `_bindplace`, `_bindmacro`, `_bindchar` go (ids 1, 2, 7). `_bindtype` is a
syntax-only prim like `_bindin` (no dict name, natives stay 44), so `T-089` can make it
`__BINDTYPE__` and spell `_bind` as `_fix __BINDTYPE__ 0 0`.

**Dispatch groups.** Two rules of one head and role form a group when they are parser-equal
(`same_shape`), agree in `prec` and `right`, and the younger does not **cover** the older: cover
means each of its slots accepts every value the older's slot at the same position accepts. A rule
that covers an older one shadows it, as `same_shape` does today. The parser's lockstep already
carries same-shape candidates to the pattern end together and picks the youngest; instead it
yields one node holding every surviving candidate, youngest first, each with its own
re-slotted bindings over the **same** operand nodes. At eval the operands are evaluated once
(§4.2 holds), then the first candidate whose sorts all accept the values binds them and runs; none
accepting is a RunError naming the value sorts and the candidates' sorts. A group of one is
today's `NRule`, so the hot path is unchanged.

**ProScript.** Dispatch is youngest first, so a group is written fallback first, overloads after:
`A "+" B` (`_add`), `int A "+" int B` and `float A "+" float B` (`__ADD__`, no activation), then at
today's `PLUS_M` site `seq A "+" B` (append) and `seq A "+" seq B` (concat). `==` the same:
scalar fallback, `seq A "==" B` and `A "==" seq B` (false), `seq A "==" seq B` (elementwise); `!=`
its negation. `PLUS_M` and `EQUAL_M` lose their `_typeof` branches.

## Behaviour delta

- **`_bindtype T X`** — T one nud atom evaluated to an int type id, X the slot name as in `_bind X`
  (a word, or `_get K`). Ids: 0 nil, 1 place, 2 macro, 3 pattern, 4 nt, 5 int, 6 float, 7 char, 8
  rule, 16 + e a sequence of element id e (16 any sequence, 23 string). Any other id, or a T that
  is no int, is a RunError `_bindtype: no type id N`. `_collect _bindtype _T_INT X` collects ints.
- **Type id keys in the prelude** — `kernel/prelude.prs` stores `_T_NIL` 0, `_T_PLACE` 1,
  `_T_MACRO` 2, `_T_PATTERN` 3, `_T_NT` 4, `_T_INT` 5, `_T_FLOAT` 6, `_T_CHAR` 7, `_T_RULE` 8,
  `_T_SEQ` 16, `_T_STRING` 23 beside the mode keys (they show in every out.dict). ProScript's
  `T_*` block goes; its readers (`proscript.prs`, `numbers.prs`, `brainfck.prs`, the corpus) use
  `_T_*`. ProScript's `T_BINDING` is `_T_NT`.
- **`_bindplace`, `_bindmacro`, `_bindchar`** are gone; `_bindtype 1/2/7` replaces them, same
  behaviour. `_bind`, `_bindraw`, `_binddefer`, `_bindbody`, `_bindin`, `_collect` are unchanged.
- **int and float slots** accept an int resp. a float only, a key deref'd first; no promotion, no
  char. `char` keeps accepting an int in scalar range, converting it. Dumps spell the slots
  `int@X`, `float@X`; every existing slot keeps its spelling (`nil@X` for `_bindraw` included).
- **`TSeq TNil` (id 16) accepts any sequence**, strings included, and binds it unchanged (its
  element tag kept). Every other sequence tag still compares exactly.
- **Cover** (slot a covers b): a is `Raw` or `Sort TNil` (they cover each other); or the same tag;
  or a is `TSeq TNil` and b any `TSeq _`. Modes and `collect` are equal within a group by shape.
- **Group membership** — a younger rule shadows an older one of the same shape when their `prec`
  or `right` differ or it covers it slot by slot; otherwise both stay active. Withdrawing a rule
  can revive what it shadowed, as today.
- **Static guard** — a literal that one candidate's sort rejects drops that candidate at parse
  time; a ParseError only when every candidate rejects it (the first candidate's message).
- **Dispatch** — candidates are tried youngest first; a candidate accepts when every bound value
  passes its slot's sort without raising (an undefined key fails a dereferencing sort and passes
  `place`/raw). No candidate → `RunError` `no rule "<operator>" for (<sort>, …): (<sorts>), …`,
  value sorts as `sort_name` names them, candidate sorts as dumps spell them.
- **ebnf** — sort words `int`, `float`, `string`, `seq` beside `place`, `raw`, `macro`, `char`,
  `defer`, `body`, `collect`; `place`, `macro`, `char` now spelled over `_bindtype`.
- **ProScript** — `+`, `==`, `!=` behave as before for every operand combination, `int + int` and
  `float + float` without an activation. A mixed `int + float` takes the fallback (one activation),
  as does `char + int`.

## Components

- `lib/types.ml` — `ttag` gains `TInt | TFloat`; `node` gains
  `NDispatch of (rule * binding list) list` (≥ 2 candidates, youngest first, bindings position-
  aligned, operand nodes physically shared).
- `lib/eval.ml`
  - `tag_ok`, `tag_id`, `ttag_str`, `coerce` cover `TInt`/`TFloat`; `TSeq TNil` accepts any `VSeq`.
  - `tag_of_id : int -> ttag option` — inverse of `tag_id` over the ids above.
  - `accepts : slotsort -> value -> bool` — whether `coerce_slot` would succeed, without raising.
  - `eval_node`'s `NDispatch` arm — evaluate the first candidate's operand nodes once, pick, then
    bind through the chosen candidate exactly as the `NRule` arm does (macro or native body).
- `lib/grammar.ml`
  - `covers : slot -> slot -> bool`, `shadows : rule -> rule -> bool` (younger, older: same shape
    and (prec/right differ or covers at every slot position)).
  - `active` and `active_after_add` use `shadows` where they use `same_shape` today; the
    `active_after_add` shortcut stays exact (fall back to the full walk where unsure).
- `lib/parse.ml` — `_bindtype` read like `_bindin` (T one nud atom, then `slot_literal`);
  `lockstep`'s end case yields `NDispatch` when several candidates survive the static guard;
  `guard`'s arms cover the new tags.
- `lib/build.ml` — `bind_kws` without the three words; `bind_kw_of` names a typed slot
  `_bindtype N`.
- `lib/native.ml` — `op_bindtype`, `op2 ~delta:false "_bindtype" (OValue, ORaw)`, re-sorting the
  NT slot; in `syntax`.
- `lib/oracle.ml` — the parse-dump arm for `NDispatch`.
- `kernel/prelude.prs` — the `_T_*` stores after the mode keys.
- `examples/ebnf.prs` — L4/L6/L7 over `_bindtype _T_*`, new lexrules for `int`/`float`/`string`/`seq`.
- `examples/numbers.prs`, `examples/brainfck.prs`, `corpus/` — `T_*` → `_T_*`.
- `examples/proscript.prs` — the `+`/`==`/`!=` groups; `PLUS_M`/`EQUAL_M` split by candidate.

## Strategy

- **Testing:** light-tdd · **e2e:** no
- **Test scope:** extend, never duplicate:
  - `test/test_eval.ml` — `_bindtype` per id incl. the RunError; int/float slots (accept, reject,
    no promotion); `TSeq TNil` takes a string; dispatch youngest first, a macro and a native
    candidate, no-match RunError text, operands evaluated once (§4.2 aliasing), `int + int` over a
    native candidate with no activation; old-model tests on `_bindplace`/`_bindmacro`/`_bindchar`
    rewritten to `_bindtype`, same assertions.
  - `test/test_groups.ml` — `covers`, `shadows`; `active` keeps a sort-differing pair, drops a
    covered one, drops on prec difference; removal revives; `active_after_add` agrees with
    `active` on these cases.
  - `test/test_parse.ml` — a same-shape pair parses to `NDispatch` with re-slotted bindings; the
    static guard drops one candidate (→ `NRule`) and errors when it drops all.
  - `test/test_build.ml` — the slot keyword table.
  - Corpus: every changed case reviewed case by case, blessed per package; `brainfck` unchanged.
- **Smoke script:** —
- **Delegation:** delegated

## Implement packages

1. **Contract & tests** — the Components' types, signatures and stubs (each stub `failwith
  "T-080: <name>"`; new `ttag` arms in existing matches may stub the same way), `_bindtype` parsed
  and stubbed, the tests above; old words still parsed so ebnf and the corpus keep working ·
  ticket: `T-080` · files: `lib/*.ml`, `test/test_eval.ml`, `test/test_groups.ml`,
  `test/test_parse.ml`, `test/test_build.ml`
   - [ ] `dune build` clean; `dune test` red, every failure traced to a T-080 stub (listed in the
     report), the corpus green
2. **Tags and `_bindtype`** — `TInt`/`TFloat` through coerce, ids and dumps; `TSeq TNil` any
  sequence; `tag_of_id`, `op_bindtype`; the `_T_*` prelude keys, ProScript's `T_*` block removed
  and its readers moved to `_T_*`; the three words removed; ebnf.prs migrated, new sort words;
  every `.prs`, corpus case, test and doc example on the old words migrated · ticket: `T-080` ·
  files: `lib/types.ml`, `lib/eval.ml`, `lib/native.ml`, `lib/parse.ml`, `lib/build.ml`,
  `kernel/prelude.prs`, `examples/*.prs`, `corpus/`, `test/`
   - [ ] the `_bindtype`/tag/slot-keyword tests green
   - [ ] no `_bindplace`/`_bindmacro`/`_bindchar` and no ProScript `T_*` key left outside
     `artefacts/` and `docs/decisions.md`
   - [ ] corpus green, every change reviewed and blessed
3. **Dispatch groups** — `covers`/`shadows`, `active`/`active_after_add`, `NDispatch` from the
  lockstep with static-guard filtering, `accepts` and the eval arm, the oracle arm · ticket:
  `T-080` · files: `lib/grammar.ml`, `lib/parse.ml`, `lib/eval.ml`, `lib/oracle.ml`
   - [ ] every test from package 1 green
   - [ ] corpus green (expected unchanged — a change is a finding to report, not to bless blind)
4. **ProScript over dispatch, and the measurement** — the `+`/`==`/`!=` groups, `PLUS_M`/`EQUAL_M`
  without `_typeof`; corpus reviewed and blessed; `python bench/bench.py -c bubblesort` (n=200) on
  the pre-T-080 commit (a worktree under `.temp/`) and on the result, same session, figures into
  this spec's Results · ticket: `T-080` · files: `examples/proscript.prs`, `corpus/`, this spec
   - [ ] `+`, `==`, `!=` give the same results on every operand combination the corpus covers
   - [ ] `int + int` runs no activation (a unit test over the loaded ProScript)
   - [ ] both bubblesort figures recorded with band, `dune test` green

## Acceptance criteria

- [ ] `_bindtype T X` with the ids above; the three words gone; `_bind` is id 0
- [ ] int and float are tags; `TSeq TNil` takes any sequence
- [ ] Parser-equal rules of equal prec differing in sorts dispatch youngest first at bind; no match
  is the named RunError; a covering rule shadows
- [ ] ProScript `+`/`==`/`!=` without the `_typeof` cascade; `int + int` reaches `__ADD__` without
  an activation
- [ ] Bubblesort n=200 re-measured, both builds in one session
- [ ] Unit tests and corpus green; every corpus change reviewed case by case

## Results

Measured 2026-11-24 on one machine in one session, back to back: base first, then the result, both
built fresh (`dune build`) and run with `python bench/bench.py -c bubblesort` (5 runs, seed 42). The
base is `117003c` (pre-T-080) in a worktree under `.temp/`, carrying only an uncommitted
`Frame.pushed` counter for the activation counts.

| build | n | median | min | max | band |
| --- | --- | --- | --- | --- | --- |
| base `117003c` | 200 | 1.291 s | 1.258 s | 1.389 s | 10.1% |
| result `fcae323` | 200 | 0.728 s | 0.717 s | 0.759 s | 5.8% |

n=200 is 1.77x faster (median), well outside both bands. The smaller sizes, which carry the load
time, agree in direction: n=50 0.367 s to 0.283 s, n=100 0.510 s to 0.378 s.

Activations (frames pushed) for one expression over keys, `A + B` etc., under loaded ProScript:

| expression | base | result |
| --- | --- | --- |
| `A + B` (int, int) | 19 | 0 |
| `A - B` | 1 | 1 |
| `A == B` (int, int) | 72 | 6 |
| `A < B` | 7 | 6 |
| `S1 + C1` (string, char) | 36 | 0 |

`T-071` measured 88 for `a + b`; the base here is 19 because `_if`/`_sign` and `_while` landed after
that measurement (`T-076`). `==` still pays 6 for its `0 + A - B` fallback; `<` is untouched.
