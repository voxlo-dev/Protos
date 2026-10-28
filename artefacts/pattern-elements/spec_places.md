# Spec — Places: one writer per operator, any accessor as its target

Date: 2026-10-28 · Status: done · Tickets: `T-014`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

Every writer binds a bare key (`_bindkey`), and `a[i]` parses to a getter rule node, which is a
value. So each writer × accessor pair needs its own overload (`a[i] = v` is one; `a[i] += v`,
`a[i]++` would be more), and `m[i][j] = v` cannot be written at all. ADR 0128 fixes the direction:
a slot binds a **place**, which is a key plus an index path. This spec settles its open points. An
accessor yields a place as a value form. The guard judges a place slot like the key slot it
replaces. The key sort folds into the place sort, so `_bindkey` becomes `_bindplace`.

## Scope

- **In:**
  - the place value form and the `place` slot sort, which replace the key value and the key sort;
  - `_nth` extending a place;
  - the read-through in value position;
  - a write through a path (`_store`, `_setnth`);
  - the place lifetime rule;
  - `place`/`raw` in `ebnf.prs`, with the writers and the getter in `proscript.prs` rewritten;
  - the setter overload removed;
  - `_bindkey` → `_bindplace` renamed everywhere.
- **Out:**
  - places through any accessor other than `_nth` (no field or map access exists);
  - `local`/`delete` of an element;
  - which layer owns the write-through primitive (`T-036`).

## Approach

**A key is a place with an empty path.** The value form `Key of string` becomes
`Place of place`, with `place = { key : string; path : int list }`. The slot sort `TKey` becomes
`TPlace`, bound by `_bindplace`. Wherever a bare key used to flow, a place with `path = []` now
flows. The one-deref rule of today is reading a place.

**An accessor yields a place by extending one.** `_nth X I`, where `X`'s value is a place, yields
that place with `I` appended to its path, and it reads nothing. Where `X` is a sequence, `_nth`
yields the element as today. The ProScript getter binds its lead **raw** (`raw SEQ "[" INDEX "]"`),
so a bare `a` arrives as `Place a []`, a nested getter arrives as the place it yielded, and a list
literal or call result arrives as the value itself. `m[i][j]` therefore evaluates to
`Place m [i; j]` without touching `m`.

**Value position reads a place through.** `coerce` on any non-place sort reads a place: it derefs
the key once, then indexes along the path. So `print a[i]`, `a[i] + 1` and `x = a[i]` are
unchanged. Reading happens in phase 2 of a rule step, so the aliasing invariant of §4.2 holds
(`a[0] = a[1]` reads before it writes).

**Writing through a path.** `target_of` yields a place. `store_place` writes an empty path the way
`store` does today. A non-empty path updates the sequences functionally along the path and writes
the new outer sequence back to the key, which resolves innermost-out as any key does (ADR 0101).
This is ADR 0078's write-back carried down the path. `_setnth` stays and runs through the same
helper. Each level checks range and element sort as `_setnth` does.

**A place never outlives its key's namespace.** When a scope or a rule activation closes and its
result is a place with a non-empty path whose key lives in the closing namespace, the result is
read through first. So `{ local T = [1, 2]; T[1] }` yields `2`. A getter on an outer key returns
its place intact. A place with an empty path is a key value (first-class, ADR 0067) and is left
as it is today. A dict entry never holds a place with a path, because `_store` takes its value in
value position.

## Behaviour delta

- **§3.3:** the bind keywords are `_bind`, `_bindplace`, `_bindmacro`, `_bindchar`, `_binddefer`,
  `_bindbody` and `_bindraw`. `_bindkey` is gone. The sort `place` replaces `key`.
- **§4.4, place slot:** binds a place (a key plus an index path, a bare identifier being the empty
  path) without reading it. Anything else is a RunError, `expected a place`. The static guard
  (ADR 0064) judges it as it judged `key`: a literal or an inline build is a ParseError, and a rule
  node or core-op result is checked at runtime.
- **§4.4, value position:** a place reads through, deref of the key then index along the path.
- **`_nth X I`:** on a place, yields the place extended by `I`. On a sequence, yields the element.
- **`_store`/`_setnth` target:** a place. A non-empty path writes through every level and writes
  back to the key. Each level checks range and element sort.
- **`_del`, `_local`, a `_bind* _get` slot name, a loop condition key and `_exec _get`:** need an
  empty path. A path is a RunError, `expected a bare key`.
- **Lifetime:** the rule above, applied when a scope or rule activation closes.
- **`_typeof`:** id 1 is `place`. ProScript's alias `T_KEY` becomes `T_PLACE`.
- **Oracle:** a dict entry holding a place prints `place = X`, and one with a path prints
  `place = X[i][j]`.
- **§9 ProScript:**
  - `=`, the eight compound assignments, prefix and postfix `++`/`--`, `local` and `delete` bind
    their target with `place`;
  - the getter binds its lead with `raw`;
  - the setter overload `a [ i ] = v` is gone, because `=` writes through the getter's place. `=`
    binds at 10 where the setter bound at 45, so an assignment inside `print` needs parentheses:
    `print (d[0] = 5)`;
  - `for` binds its loop variable with `place` too, and a path there is `expected a bare key`;
  - `ebnf.prs` offers `place X` and `raw X`, and drops `key X`.

## Components

- `lib/types.ml`:
  - `value`: `Key of string` → `Place of place`;
  - `type place = { key : string; path : int list }`;
  - `ttag`: `TKey` → `TPlace`.
- `lib/build.ml`: `bind_kws` gets `("_bindplace", (TPlace, Plain))`, and `_bindkey` goes.
- `lib/eval.ml`:
  - `read_place : place -> value` reads a place (deref, then index along the path). It replaces the
    `Key k -> deref1 k` arms of `coerce`.
  - `store_place : place -> value -> unit` is the write-through, and `store` stays the empty-path
    case.
  - `bare_key : place -> string` raises `expected a bare key` on a path.
  - `coerce TPlace` accepts a `Place` and raises `expected a place` on anything else.
  - `target_of` returns a `place`, and `get_key` becomes `get_place` (a string spells an
    empty-path place, ADR 0113).
  - `seq_op Nth` extends a place. `seq_op Setnth` goes through `store_place`.
  - The namespace close (scope, rule activation) applies the lifetime rule.
- `lib/parse.ml` `guard`: the `TKey` arms become `TPlace`, with the same verdicts.
- `lib/oracle.ml`: place formatting, and the sort name `place`.
- `examples/ebnf.prs`:
  - `EB_KEY_P`/`_M` → `place X` / `_bindplace`;
  - a new `raw X` → `_bindraw`;
  - the header comment lists the sorts.
- `examples/proscript.prs`:
  - writers on `place`;
  - getter on `raw`;
  - setter removed;
  - `T_PLACE`.

## Strategy

- **Testing:** light-tdd · **e2e:** no
- **Test scope:**
  - `test/test_eval.ml`: coerce `TPlace`; read-through, nested included; `_nth` extending a place;
    `_store` through a 1- and 2-level path with write-back; range and sort errors per level; bare-key
    ops rejecting a path; the lifetime read-through.
  - `test/test_parse.ml`: the guard on a place slot.
  - `test/test_build.ml`: `_bindplace` in `bind_kws`, with `_bindkey` gone.
  - `test/test_oracle.ml`: place formatting.
  - Corpus: a new case `corpus/place-writers/`.
  - Existing tests that assert the old model are rewritten in package 1: `_nth` on a key erroring,
    the `TKey` coerce, and `Key` values in fixtures.
- **Smoke script:** —
- **Delegation:** delegated

## Implement packages

1. **Contract & tests** · ticket: `T-014` · files:
   - `lib/types.ml`, `lib/build.ml`;
   - `lib/eval.ml`, `lib/parse.ml`, `lib/oracle.ml`;
   - `test/*.ml`.

   Do the type renames (`Key`→`Place`, `TKey`→`TPlace`, `_bindkey`→`_bindplace` in `bind_kws`)
   with every match site adapted, so the tree compiles. An empty-path `Place` behaves exactly as
   `Key` did. Stub `read_place` for a non-empty path, `store_place` for a non-empty path, `_nth`
   on a place, `bare_key` and the lifetime rule, each raising `Failure "not implemented"`. Write
   the tests of **Test scope**. Rewrite the old-model tests.
   - [x] `dune build` is clean, with no wildcard arms added on `value`/`ttag`.
   - [x] `dune test` is red, and every failure is a new test reaching a stub or a renamed name the
     corpus still spells `_bindkey`. No compile or fixture errors. The failing-test list goes in
     the report.
2. **Core** · ticket: `T-014` · files:
   - `lib/eval.ml`;
   - `lib/parse.ml` (guard), `lib/oracle.ml`;
   - the frame close in `lib/frame.ml`/`eval.ml`.

   Implement the stubs per **Approach** and **Behaviour delta**. The tests are read-only.
   - [x] Every unit test from package 1 is green.
   - [x] `_setnth` runs through `store_place`, with no second write path.
3. **Surface** · ticket: `T-014` · files:
   - `examples/ebnf.prs`, `examples/proscript.prs`;
   - every `_bindkey` in `examples/`, `corpus/*/in.src`, `docs/proscript.md` code blocks;
   - new `corpus/place-writers/`.

   Rewrite per **Behaviour delta §9**. Remove the setter overload. `corpus/rule-group-setter` keeps
   its own setter, renamed to `_bindplace`, because it tests the rule group, not ProScript's setter.
   **Risk:** that case pairs a `_bindplace` lead with ProScript's now-`raw` getter lead in one
   group. If the lockstep parse rejects mixed lead sorts, report it (`blocked`) instead of bending
   the case. Bless the corpus in this package and check `git status corpus/` afterwards. Every
   changed `out.*` must be explainable by the rename (`key` → `place`) or by this spec.
   - [x] `corpus/place-writers` covers each of these: `a[i] = v`, `a[i] += v`, `a[i]++`, `--a[i]`,
     `m[i][j] = v`, `m[i][j] += 1`, `x = a[i] = 7`, and `{ local T = [1, 2]; T[1] }` yielding `2`.
   - [x] `examples/proscript.prs` has no setter rule. `grep -r _bindkey` over the repo finds only
     history (`artefacts/`, `docs/decisions.md`, the ticket), the test asserting its absence, and
     `docs/konzept.md`, which `close-sprint` rewrites.
   - [x] `dune test` is fully green, and every `examples/*.prs` runs without error.

## Acceptance criteria

- [x] `a[i] += v`, `a[i]++` and `m[i][j] = v` work through one place-taking writer each, and no
  per-pair setter overload exists.
- [x] `print a[i]`, `a[i] + 1` and `[1, 2][0]` read as before, so value position reads a place
  through.
- [x] A literal in a place slot is a ParseError, and a non-place rule result is a RunError
  `expected a place`.
- [x] `delete a[i]` and `local a[i]` are RunErrors `expected a bare key`.
- [x] A place to a block-local key does not leak out of its block.
- [x] The whole corpus and every example are green.
