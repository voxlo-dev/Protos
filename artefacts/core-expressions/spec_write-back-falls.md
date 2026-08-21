# Spec — The write-back falls, and the prelude follows

Date: 2026-08-21 · Status: implemented · Tickets: `T-027`, `T-028`

Feature spec for `dynamic-workflow` — the *Pflichtenheft*, written by `spec-design`.
**A throwaway artifact:** its durable truth graduates at the docs step — semantics →
`docs/konzept.md`, structure → `docs/architecture.md`, decisions → `docs/decisions.md`.

## Goal / problem

konzept §6.1 requires every core op to write its result into the target of its first operand.
That was never a design choice — it was a necessity: a unit yields nothing onward, so the result
had to land somewhere. ADR 0071 gave a core op a place for its result, and the necessity expired.

What remains is the price, documented in `T-015`: `_len s` **replaces `s` with its length**
([eval.ml:256](../../lib/eval.ml#L256)). The prelude never notices, because `lengthof` and `[ ]`
copy into a TEMP first — the destruction is invisible from the surface and hits only whoever
writes the core by hand. That is the worst kind of bug: invisible to the test surface that
exists, and certain for the one that does not.

The prelude is the only real Protos program there is, so it is also the only real proof. And the
break is **silent, not loud**: `ACC - OP` in `EQ_M` keeps computing correctly, the result just
lands nowhere, and the following `_exec ISZERO_M` reads a stale `ACC`. No error, a wrong answer.
That is why `T-028` stands on the board in its own right, and why it shares this spec.

This spec implements ADR 0072 and ADR 0073, and settles the two questions they left open as
**ADR 0078**.

## Scope

- **In:** the implicit write-back is removed from the calculators; the result register becomes
  "the value of the last unit"; `_typeof` and `_input` lose their now-meaningless target operand;
  the effect ops start yielding a value. `examples/proscript2.prs` becomes the prelude, the four
  example programs follow, and `docs/proscript.md` is rewritten against the new file.
- **Out:** the rest of `T-015` — a sequence initialiser and `_append` as concatenation are their
  own language decisions. `_char`/stringify and character literals (`T-020`): characters stay
  ints, Brainfuck `.` still prints the number. Segmentation (`T-001`/`T-002`/`T-008`) — `lex.ml`
  is not touched. Live-parsed macro bodies (`T-004`/`T-005`). Operator overloading (`T-019`) and
  the list setter's permanent form (`T-014`) — the temporary `a ( i ) = v` rule survives.

## Approach

The core edit is four sites and perhaps 40 lines. The work is everything downstream of it, so
the packages are cut by **what can be green at once**, not by what is conceptually separate.

**1. Three "calculators" carry a target operand that becomes meaningless.** `_typeof T V`,
`_input T` and `_read T P` take a destination as their *first* operand. Once nothing is written
back, that operand is not merely redundant, it has no referent. So the arity shrinks with the
write-back — this is a consequence the ticket does not state, and it must not be discovered
during implementation.

**2. `_read` is the exception, and ADR 0061 is why.** `_read` records in `Build.origin`, **keyed
on the destination key**, which file the text came from ([eval.ml:507](../../lib/eval.ml#L507)).
`_exec PRS` reads that table to name the stream after the *file* instead of after the key
([eval.ml:562](../../lib/eval.ml#L562)) — it is the entire error-message quality story for
imported streams. Without a destination key the entry cannot be filed. `_read` therefore joins
the effect ops: it names its destination explicitly, exactly like `_store`. Line 1 of every
program — which runs with an **empty grammar** — stays `_read PRS _word examples/proscript.prs`
unchanged, and the prelude's import rule *regains* origin naming, which the hand-written draft
had lost.

**3. `_setnth` and `_append` split.** The ticket files both under "effect ops". They are not the
same shape: `_setnth` writes one slot of a named list, `_append` produces a longer list. The line
is drawn at **surface semantics** — `_setnth` mutates the list it is given, `_append` constructs a
new one — and *not* at the implementation, which builds a fresh `IntMap` in both cases under
ADR 0037. `_setnth` keeps the write-back; `_append` loses it and its callers assign explicitly.

The resulting classification, which the implementation must match exactly:

| Class | Ops | Write-back | Yields |
| --- | --- | --- | --- |
| Calculators | `_add` `_sub` `_mul` `_div` `_mod` `_and` `_or` `_xor` `_len` `_nth` `_typeof` `_input` `_append` | none | the result |
| Effect ops | `_store` `_del` `_setnth` `_write` `_print` `_read` | their named destination | a value (see delta 4) |

**4. Package order is forced by the corpus.** 41 of the 59 corpus cases load the prelude, so no
package that drops the write-back and leaves the old prelude standing can be green. Patching the
old prelude minimally would be `T-028`'s work done twice. The write-back and the prelude swap
therefore ship in **one** package, and only the mechanical arity change can be split off ahead of
it.

**5. The inventory of prelude breaks comes from the run, not from this spec.** Four are known and
listed in the delta below. They are a starting set, not a complete one — the first failing run
after P2's core edit *is* the complete inventory, and it arrives grouped by cause. P2 must
measure before it rewrites.

## Behaviour delta

1. **No calculator writes back.** `_add`…`_xor`, `_len`, `_nth`, `_typeof`, `_input` and `_append`
   yield their result and change nothing else. `_len s` leaves `s` intact. Concretely:
   `store (target_of a) (Val r)` goes from `arith` ([eval.ml:280](../../lib/eval.ml#L280)), and the
   `let result a v = store (target_of a) v; v` helper goes from `seq_op`
   ([eval.ml:253](../../lib/eval.ml#L253)) for `Len`, `Nth` and `Append` — but not `Setnth`.
2. **Arity changes.** `_typeof <value>` (was 2 operands), `_input` (was 1, now 0). `_read <target>
   <path>` is unchanged. `lex.ml` is untouched: since `T-003` a core op's operand count is the
   `core_arity` table in [parse.ml:48](../../lib/parse.ml#L48), so this is one table edit plus the
   matching `eval_core` arms.
3. **`_read` and `_setnth` keep their write-back** and their operand shape. `_read` keeps filing
   `Build.origin` under its destination key (ADR 0061 stands).
4. **Effect ops yield a value.** `_store` yields the stored value; `_del` and `_setnth` yield the
   **old** value they displaced; `_read` and `_input` yield the text; `_write` yields the content
   written; `_print` yields the value printed. None yields `Nil` any more.
5. **A body yields the value of its last unit**, with no nil special case:
   `if not (is_nil v) then f.result <- v` in `run` ([eval.ml:308](../../lib/eval.ml#L308)) becomes an
   unconditional assignment. Consequence: every prelude macro needs a **deliberate** last line,
   and the "bare `VAL` = result" convention in `ASSIGN_M` becomes unnecessary.
6. **The REPL decides what to echo; the language does not.** Delta 4 makes `_print` echo twice
   (once as its output, once as `=>`) and lets `_write`/`_store` dump their content. That is a
   *display* problem, and it already exists: `_read` dumps the whole file today, because it has
   always returned its text. Fix it in `show` ([bin/main.ml](../../bin/main.ml)) — suppress the
   `=>` line when the result is the value just printed (physical equality suffices: `_print`
   returns the very object it pushed onto `Eval.printed`), and truncate a long value in the `=>`
   line. No op is exempted from yielding; the uniform rule is affordable precisely because
   presentation is the REPL's job.
7. **`examples/proscript2.prs` becomes `examples/proscript.prs`**, replacing it in place (`git mv`
   over the old file, so the history of both is legible and every `_read … examples/proscript.prs`
   in the corpus and the examples keeps resolving). `proscript2.prs` ceases to exist.

**Known breaks in the draft prelude** — a starting set for P2, deliberately not a complete one:

- **`++` / `--`** (proscript2.prs:57–60). `{ _get VAR + 1 }` yields a value and stores nothing; it
  works today only through `_add`'s write-back. After delta 1, `++ CUR` is inert — and `FOR_M`
  stops decrementing `ITREM`, so **every `for` loops forever**. The fix needs an explicit store:
  `{ _store _get VAR ( _get VAR + 1 ) }`. The parentheses are required — an operand is one nud
  atom (ADR 0075), so `_store _get VAR _get VAR + 1` would bind only `_get VAR`.
- **`not`** (proscript2.prs:101). `{ if ACC then { false } else { true } }` uses `if` as an
  *expression*, but `IF_ELSE_M`'s last unit is a `_whilenot0`, which yields `Nil` — so under
  delta 5 `not` yields `Nil`, and with it `==`, `!=`, `>=` and `>`, which all route through it.
  The old prelude sidestepped this by not routing `not` through `if` at all (`NOT_M = ISZERO_M`).
  The clean form is the same shape as the draft's own `ISNEG_M`: a default, a `_whilenot0` used as
  a break, and a result line last.
- **`UNTIL_M` and `FOR_M`** end on a loop under delta 5 and need a deliberate result line.
- **The `TEMP =` rescue** in the `<=` and `>` rules (proscript2.prs:110–111) guards against a slot
  key appearing as a bare operand in the expression that binds it. Re-check whether it is still
  needed once nothing writes back; keep it if it is, and say so in a comment either way.

## Components

- **`lib/eval.ml`** — the whole core edit: `arith`, `seq_op`, `run`, and the `eval_core` arms for
  `Store`, `Delete`, `Typeof`, `Input`, `Read`, `Write`, `Print`. Watch for `target_of` becoming
  unused by `arith`/`seq_op` — it stays, the effect ops still need it.
- **`lib/parse.ml`** — `core_arity` (:48), the operand-count table, for `Typeof` and `Input`.
- **`examples/proscript.prs`** — replaced by `proscript2.prs`. **`examples/brainfck.prs`,
  `bubblesort.prs`, `ps_fakultaet.prs`, `helloworld.prs`** — follow.
- **`bin/main.ml`** — `show` in the REPL: the echo-suppression and truncation rule of delta 6.
- **`docs/proscript.md`** — a guided reading of the prelude in source order; it drifts the moment
  the file changes, so it belongs to P3 and not to the workflow's docs step.
- **`docs/konzept.md` §6.1** — the toppled passage. **`docs/decisions.md`** +
  `artefacts/core-expressions/sprint-decisions.md` — ADR 0078.
- **`test/test_protos.ml`** (168 tests) and **`corpus/`** (59 cases, 41 with `+proscript`).
  `corpus/word-selfload/out.dict` mirrors `examples/proscript.prs` verbatim and must be blessed
  with the swap.

## Strategy

Decided by `spec-design`; the pipeline follows it without re-deciding.

- **Test:** core · **e2e:** no
- **Smoke script:** —
- **Modules to test:** `lib/eval.ml` — one unit test per class boundary in the delta-1 table: a
  calculator leaves its first operand intact (`_len` on a seq is the sharp one), an effect op
  performs its effect *and* yields, `_del`/`_setnth` yield the displaced value, and a body yields
  its last unit including when that unit is `_store` or `Nil`. Arity: `_typeof V` and bare
  `_input` parse and evaluate; the old 2-/1-operand forms are errors. The prelude and the four
  example programs are covered by the corpus, not by new unit tests.
- **Implementation — technique:** direct
- **Implementation — execution:** subagent-driven: dynamic
- **e2e test case:** —

**Corpus rule for this sprint: bless per package, never once at the end** — a reviewable diff has
exactly one cause. Do not predict which expectation files will change; list `corpus/*/` and read
the failing run.

## Implement packages

- **P1 — the calculators lose their target operand** · ticket: `T-027` · files:
  `lib/eval.ml` (`eval_core` arms for `Typeof`, `Input`), `lib/parse.ml` (`core_arity`), `test/test_protos.ml`, `corpus/typeof/`.
  `_typeof T V` → `_typeof V`, `_input T` → `_input`. `_read` is **not** touched. Callers use the
  prelude's `=`, which still exists at this point, so this package is independently green.
  Mechanical and small — it exists to keep P2's diff single-caused.
- **P2 — the write-back falls and the prelude follows** · tickets: `T-027`, `T-028` · files:
  `lib/eval.ml`, `bin/main.ml`, `test/test_protos.ml`, `examples/*.prs`, `corpus/**`.
  In this order: (a) make the core edit — deltas 1, 3, 4, 5; (b) **run** `dune test --force` and
  the four example programs and read the first failures as the inventory, before editing any
  `.prs`; (c) fix `proscript2.prs` against that inventory plus the four known breaks above;
  (d) `git mv examples/proscript2.prs examples/proscript.prs`; (e) bring the four example programs
  over; (f) apply the REPL display rule (delta 6); (g) adapt the unit tests and bless the corpus.
  This package is large and single-caused by design — see Approach 4.
- **P3 — the docs catch up** · ticket: `T-028` · files: `docs/proscript.md`, `docs/konzept.md`
  (§6.1), `docs/decisions.md`, `artefacts/core-expressions/sprint-decisions.md`.
  Rewrite the guided reading against the new prelude in source order; topple §6.1; write ADR 0078
  (the two refinements of 0072: `_read` keeps its destination because of ADR 0061, and
  `_setnth`/`_append` split on mutate-vs-construct at the surface — explicitly *not* on the
  implementation, which builds a new `IntMap` either way under ADR 0037; and note that the
  uniform "every op yields" rule is affordable because echo suppression is the REPL's job, not a
  carve-out in the op classification). Confirm 0078 is still
  the next free number in `docs/decisions.md` before writing.

## Acceptance criteria

- [ ] `_len s` leaves `s` a sequence: `_len s` twice in a row yields the same number, and a
      following `_nth s 0` still works.
- [ ] No calculator writes back — `_add`, `_sub`, `_mul`, `_div`, `_mod`, `_and`, `_or`, `_xor`,
      `_len`, `_nth`, `_typeof`, `_input`, `_append` leave every operand's target untouched.
- [ ] `_read` still names an imported stream after its file: an error inside a `_read`+`_exec`
      stream reports the path, not the key (ADR 0061 corpus cases stay green unchanged).
- [ ] `_setnth` still writes into the named list, and yields the element it displaced.
- [ ] `_store`, `_del`, `_write`, `_print`, `_read`, `_input` each yield a value, none yields `Nil`.
- [ ] A body yields its last unit's value even when that value is `Nil` or comes from `_store`.
- [ ] `_typeof V` and bare `_input` are the only accepted forms; the old arities are errors.
- [ ] In the REPL, `print 1` shows the value once, not twice, and a `_read` of the prelude no
      longer floods the console with the file.
- [ ] `examples/proscript2.prs` no longer exists; `examples/proscript.prs` is the 170-line v5
      prelude and line 1 of every program is unchanged.
- [ ] `for` terminates: `for x in 0 until 3 do { … }` runs exactly three times.
- [ ] `not`, `==`, `!=`, `<`, `<=`, `>`, `>=`, `and`, `or` return correct values through the
      rewritten prelude (corpus).
- [ ] `examples/brainfck.prs` prints `4 2 3 4 6 8` with its rules written inline.
- [ ] `bubblesort.prs`, `ps_fakultaet.prs`, `helloworld.prs` produce their previous output.
- [ ] `dune build` clean, `dune test --force` green — all unit tests and all 59 corpus cases.
- [ ] `docs/proscript.md` reads the new prelude in source order; `konzept.md` §6.1 no longer
      claims the write-back; ADR 0078 is recorded in both `decisions.md` and `sprint-decisions.md`.
