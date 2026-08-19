# Spec — Slot sorts become first-class

Date: 2026-08-19 · Status: draft · Tickets: `T-011`, `T-018`

Feature spec for `dynamic-workflow` — the *Pflichtenheft*, written by `spec-design`.
**A throwaway artifact:** its durable truth graduates at the docs step — behaviour →
`docs/konzept.md`, structure → `docs/architecture.md`, decisions → `docs/decisions.md`.

## Goal / problem

A slot's **sort** is today declared globally per key (`_type <key> <sort>`, ADR 0040) and is
invisible at runtime. Both halves are wrong, and they are the same mistake seen from two sides.

- **Statically**, the sort is a property of *the rule*, not of the key — it works only because
  every ProScript slot key happens to have exactly one role. `_binddefer` is already spelled at
  the use site; `_type` is the outlier (`T-011`).
- **At runtime**, a program cannot ask what it is holding. `_whilenot0` on `Nil` raises rather
  than answering, `_len` says `1` for a scalar *and* for `Nil`, and the only testable sort is
  *macro* via `_exec`-on-`Nil` being a no-op (`T-018`).

ADR 0065 makes the sort spellable **in the pattern**; ADR 0067 makes it observable **at
runtime**. They share one sort set and one id space, which is why they are one spec.

## Scope

- **In:** the five binding keywords, `_collect`, the removal of `_type` and its registry, the
  `TValue`/`TNil` merge, the `_typeof` core op with its id table, the migration of
  `examples/proscript.prs` and the nine affected `corpus/*/in.src`, and the `T_*` id aliases.
- **Out:** ADR 0066's `_opt` FOLLOW gate (`T-016`, `T-010`) — a different mechanism on
  overlapping code, deliberately sequenced after. The `+` overload (`T-019`). `char` as a real
  value subtype (`T-020`) — id 7 is *reserved*, not implemented. Rank ≥ 2 *legality*
  (`T-009`) — `_typeof` merely names nested sequences correctly. A `_rep` at the end of a
  pattern (`T-021`). Making `examples/brainfck.prs` actually run.

## Approach

**The keyword carries the sort — always, with no escape hatch.** There is no sort *word* anywhere
in the pattern language: the five binding keywords *are* the sort set, and a second spelling
would only reintroduce the redundancy `_type` had.

| Form | `slot.typ` | `defer` | Note |
| --- | --- | --- | --- |
| `_bind X` | `TNil` | no | one deref, the default |
| `_bindkey X` | `TKey` | no | no deref |
| `_bindmacro X` | `TMacro` | no | deref plus a tag check |
| `_bindchar X` | `TChar` | no | value-like; `coerce` narrows to an int codepoint |
| `_binddefer X` | `TMacro` | yes | exists; only loses its declaration |

`_bind`'s default is **`TNil`, not today's `TValue`** — `coerce TValue` rejects sequences, which
is exactly why `ITSEQ`/`PVAR`/`SVAL`/`PRINT`/`VAL`/`STMT` are all declared `nil` today. A `value`
default would rebuild that bug, so `TValue` and `TNil` merge and the constructor disappears.
What is lost ("must be a scalar") the core ops check anyway.

**Arity is an orthogonal prefix.** `_collect <bindkw> X` replaces `_bindcollect X` and composes
with all five keywords — collecting a variable number of keys, of chars, or of deferred bodies
is not expressible today at all.

The element sort is therefore still **spelled, never inferred**, which is what
`corpus/string-as-chars` demands: it collects codepoints into a *string*, and its deciding case is
`chars[ ]` — empty, so there is no element to infer from, and an empty string must stay
distinguishable from an empty list (same reason ADR 0037 puts the tag on the value). Under the
five keywords that case is simply `_collect _bindchar CHARS`, and `string` stops being a concept
in the pattern language at all.

**`read_type` falls without replacement** (amendment to ADR 0065). An optional `<sort>` word after
`_collect` would have duplicated `nil`/`key`/`macro` — the keywords that already say them — leaving
the word to carry exactly one real case. Keeping a word grammar with `listof` recursion alive for
that, while `_type` is deleted for the same redundancy, is the wrong trade.

**`_collect` nests instead**, which is where the `listof` recursion actually belongs:
`_collect _collect _bind OUT` gives the element sort `listof nil`. Only the *outermost* `_collect`
marks the slot as a rep-collect slot; every further one adds a `TSeq` level to `typ`. This is not
a nicety — `_type OUT listof listof value` plus `_bindcollect OUT` **worked** and was covered by
`t_nested_sequence`, so without nesting the keyword set would be a real loss of expressiveness.
(`T-009`'s open question is a different one: a sequence literal nested *directly* in another,
`[ 1 [ 2 3 ] ]`, which fails at the element slot. Composing two rules was always fine.)

**`_collect _binddefer` costs the parser nothing.** `defer_wrap` sits in `walk`'s `PSlot` branch
([parse.ml:103](../../lib/parse.ml#L103)), which `walk_rep` calls once per iteration — each
iteration is already wrapped into an inline `_macro … _end` and gathered by `BCollect`. The only
thing blocking it is the build-layer guard at [build.ml:196](../../lib/build.ml#L196).

**`_typeof` follows `_store`'s shape, not `_add`'s.** `_typeof <dst> <any>`, **arity 2**: the
first operand is a target, the second the value inspected. The ticket left this open on purpose,
because the arity-1 family writes into its first operand's target — `_typeof ACC` would destroy
`ACC` before any dispatch could use it, and every call site would pay a TEMP copy plus the ACC/OP
aliasing rule. `_store K V` is already exactly the dst-first shape, so this is a precedent
followed, not a convention broken. Implementation is one line over existing machinery:
`store (arg_target a) (Val (Int (type_id (arg_value b))))`. Standard operand resolution derefs
once, which is precisely right — a key bound by `_bindkey` still reads back as `Key`.

## Behaviour delta

**Static (ADR 0065)**

1. `_type <key> <sort>` is no longer a meta head. The `types` registry, `declared`,
   `declare_type`, `read_type` and the declare-once BuildError are gone — and with `read_type`,
   the sort-word grammar (`nil`/`key`/`value`/`listof …`) disappears from the language entirely.
2. A slot's sort comes from its binding keyword alone (table above). The same key may carry
   different sorts in different rules.
3. `_bindcollect X` is gone. Its replacement is `_collect <bindkw> X` for any of the five
   keywords. The existing `_rep` constraints are unchanged: `_collect` only inside `_rep`,
   `_rep` needs ≥ 1 collect slot and a following stop terminal.
4. A sequence-typed slot is spelled by its element keyword: `_collect _bindchar X` is a string,
   `_collect _bind X` a `listof nil`. `_collect` nests — `_collect _collect _bind X` is a
   `listof listof nil` — with only the outermost one marking the slot as a rep-collect slot.
5. `_quote`'s slot no longer requires a declaration — it is structurally `TSeq TChar`, and the
   check was pure ceremony ([build.ml:167-172](../../lib/build.ml#L167)).
6. All five `_bind*` keywords are standalone build values (`X = _bindmacro K` builds an `NT`),
   matching what `_bind` alone can already do.

**Runtime (ADR 0067)**

7. `_typeof <dst> <any>` writes a small int id into `<dst>` and returns it. The inspected operand
   is untouched.
8. One id space serves value forms and element tags, sequences composed as `16 + <elem-id>`:

   | id | as a value | as an element tag |
   | --- | --- | --- |
   | 0 | `Nil` | `nil` |
   | 1 | `Key` | `key` |
   | 2 | `Macro` | `macro` |
   | 3 | `Pat` | `pattern` |
   | 4 | `NT` | `nt` |
   | 5 | `Val (Int _)` | — |
   | 6 | `Val (Flt _)` | — |
   | 7 | *reserved — `T-020`* | `char` |
   | `16 + t` | `VSeq (tag, _)` | — |

   So `string` = 23, `listof nil` = 16, `listof key` = 17, `listof macro` = 18. "Is it a
   sequence" is `t >= 16`; the element sort is `t - 16`.
9. **Nesting needs no special case.** `16 + t` composes recursively and stays injective, because
   the leaf ids are 0–7: `listof listof nil` = 32, `listof string` = 39. It is base-16 positional
   — rank is `t / 16`, leaf is `t mod 16`. Whether such a value can be *built* stays `T-009`'s
   question; `_typeof` only has to name it, and does so totally.
10. `proscript.prs` gains SHOUTY id aliases — `T_NIL` `T_KEY` `T_MACRO` `T_PATTERN` `T_NT`
    `T_INT` `T_FLOAT` `T_CHAR`, the stride `T_SEQ = 16`, and `T_STRING = 23` / `T_LIST = 16`.
    SHOUTY because `proscript.prs` spells its constants that way (`NEGONE`), and because a bare
    `nil`/`key`/`macro` would read like a sort even though the pattern language no longer has
    sort words at all.

## Components

- **`lib/types.ml`** — drop the `TValue` constructor from `ttag`; add `Typeof` to `opcode`. The
  `slot` record is unchanged (`typ`/`dst`/`collect`/`defer` already carry everything).
- **`lib/build.ml`** — the bulk. Delete `types`/`declared`/`declare_type`/`read_type` and the
  `_type` head in `eval_build`; drop the registry from `reset`. Rewrite `read_pelems`' keyword
  dispatch and `collect_slot` — one shared reader maps a keyword to `(typ, defer)` and both the
  scalar and the `_collect` path go through it, so the two can never drift. Strip `read_quote`'s
  declaration check. Add the four new heads to `build` and `eval_build`.
- **`lib/lex.ml`** — `is_operand_kw` gains `_bindkey`/`_bindmacro`/`_bindchar`/`_binddefer`;
  `core_arity` gains `_typeof` → 2. `_collect` is *not* an operand keyword — it is followed by a
  keyword, which then takes the operand token.
- **`lib/eval.ml`** — `coerce`/`tag_ok` lose their `TValue` branch; add `type_id : value -> int`
  and the `Typeof` dispatch.
- **`lib/parse.ml`** — `opcode_of` gains `_typeof`; the `guard` matches lose `TValue`. No
  behavioural change to `walk`/`walk_rep`/`defer_wrap`.
- **`lib/oracle.ml`** — `ttag_str` loses `"value"`; slot dumps print `nil@ACC`.
- **`examples/proscript.prs`** — 24 `_type` lines deleted, their slots rewritten to the right
  keyword; `LIST`/`USEQ` become `_collect _bind`; the `T_*` aliases added.
- **`corpus/`** — nine `in.src` files carry `_type` and must migrate with the language; one new
  case for `_typeof`.

**Exhaustiveness is the safety net.** Removing a `ttag` constructor and adding an `opcode` both
make every incomplete match a compile error — that is the whole point of the ADT-heavy design
(`spec-interpreter1.md`). No wildcard `_` may be introduced to silence one.

## Strategy

- **Test:** core · **e2e:** no
- **Smoke script:** —
- **Modules to test:** `lib/build.ml` (every new keyword, and every newly rejected input:
  `_collect` outside `_rep`, `_collect` followed by anything but a `_bind*` keyword, a leftover
  sort word, `_type` gone),
  `lib/eval.ml` (`type_id` for every value form and for a nested sequence), plus the `corpus/`
  golden suite as the regression net — **blessed once per package, never once at the end**.
- **Implementation — technique:** direct
- **Implementation — execution:** subagent-driven: dynamic
- **e2e test case:** —

## Implement packages

- **P1 — `TValue` dissolves** · ticket `T-011` · `lib/types.ml`, `lib/eval.ml`, `lib/parse.ml`,
  `lib/oracle.ml`, `lib/build.ml`. Purely mechanical, compiler-driven: delete the constructor and
  follow the errors; `read_type`'s `"value"` maps to `TNil` for now so nothing else moves yet.
  Bless the slot dumps.
- **P2 — the pattern keywords** · ticket `T-011` · `lib/build.ml`, `lib/lex.ml`,
  `examples/proscript.prs`, `corpus/*/in.src`. The registry removal and the migration are **one
  commit** — deleting `_type` breaks every program that uses it, so they cannot separate. Bless.
- **P3 — symmetry and guards** · ticket `T-011` · `lib/build.ml`, `test/test_protos.ml`. The five
  `_bind*` forms as standalone build values, plus a unit test per newly rejected input.
- **P4 — the `_typeof` core op** · ticket `T-018` · `lib/types.ml`, `lib/lex.ml`, `lib/parse.ml`,
  `lib/eval.ml`, `test/test_protos.ml`. `type_id` covering every value form including the
  recursive sequence case.
- **P5 — ids in ProScript** · ticket `T-018` · `examples/proscript.prs`, new `corpus/typeof/`.
  The `T_*` aliases and one acceptance case exercising the table end to end. Bless.

## Acceptance criteria

- [ ] `_type` is a BuildError; `types`, `declared`, `declare_type` and `read_type` no longer exist,
      and no sort word (`nil`, `value`, `listof`, …) is accepted anywhere in a pattern.
- [ ] `TValue` no longer exists; `_bind X` binds with `TNil` and accepts a sequence.
- [ ] `_bindkey` / `_bindmacro` / `_bindchar` / `_binddefer` produce `TKey` / `TMacro` / `TChar` /
      `TMacro`+defer without any declaration, and the same key carries different sorts in two
      different rules.
- [ ] `_collect _bindchar CHARS` inside a `_rep` yields a **string**, and an empty match yields
      an empty string distinguishable from an empty list (`corpus/string-as-chars`).
- [ ] `_collect _binddefer X` builds, and each iteration binds a separately deferred macro.
- [ ] `_collect _collect _bind OUT` tags its result `seq(seq(nil))`, `tag_ok (TSeq (TSeq TNil))`
      holds and `tag_ok (TSeq TNil)` does not — i.e. `t_nested_sequence` asserts what it did
      before the keywords landed.
- [ ] `_collect` outside a `_rep`, and `_collect` followed by anything other than a `_bind*`
      keyword, are BuildErrors with a message naming the offending word.
- [ ] `_quote` works on a slot key that was never declared.
- [ ] `examples/proscript.prs` loads with zero `_type` lines and the full `corpus/` suite is green.
- [ ] `_typeof T X` writes the id into `T` and leaves `X` unchanged.
- [ ] `type_id` answers 0/1/2/3/4/5/6 for `Nil`/`Key`/`Macro`/`Pat`/`NT`/int/float, 23 for a
      string, 16 for a `listof nil`, and 39 for a `listof string`.
- [ ] `T_STRING` and friends resolve in ProScript and compare with `_sub`.
- [ ] `dune build` emits no incomplete-match warning and no `_` wildcard was added to a match on
      `ttag`, `value`, `opcode` or `pelem`.

## Open questions

None. Three points the ticket deferred are settled above: the result convention (§ Approach,
arity 2), nesting (delta 9), and alias naming (delta 10). Id 7 stays reserved for `T-020`.
