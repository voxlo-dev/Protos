# Spec — Native concatenation and the I/O families

Date: 2026-12-10 · Status: done · Tickets: `T-095`, `T-099`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

coreutils' `_cat` is an `_each` loop that appends one element per activation, and every list
`_print` formats runs through it. Measured on a 200-int list (`.temp/bench/print_heavy.prs`, 50 prints):
0.25 s with today's `_cat`, 0.13 s with a native prototype — about 75 % of a list's print cost; the
ProScript load drops 0.095 → 0.085 s, bubblesort n=200 0.189 → 0.185 s.

Output and input are split by destination over five natives (`__PRINT__`, `__WRITE__`, `__INPUT__`,
`__READ__`, plus `__OUTPUT__`), against ADR 0175's one native per family; coreutils reaches the shadowed
kernel printer only through the private alias `_CU_EMIT`.

## Scope

- **In:** `__APPEND__` becomes the sequence family `__SEQ__`; `__PRINT__`+`__WRITE__` become `__EMIT__`,
  which can also append to a key; the sink key `_SINK`; `__OUTPUT__` goes, `_output` becomes a rule in
  `kernel/test.prs`, its only user; `__INPUT__`+`__READ__` become `__READ__`; the prelude word `_emit`;
  `_CU_EMIT` goes; coreutils' Protos `_cat` goes.
- **Out:** `_CU_STR`/`_CU_KEYS`; any other sequence op (`_len`, `_nth`).

## Approach

Three family natives with the mode or endpoint as an operand, the surface words as `_fix` rules over
them in the prelude. Capturing output is no kernel feature: the kernel only streams to whatever the sink
key `_SINK` names, and the test framework redirects that key. Decisions 0194 (`__SEQ__`) and 0195 (I/O)
in `sprint-decisions.md`.

## Behaviour delta

- **Sequences:** `__SEQ__ MODE A B` — `_SEQ_ELEM` (0): B as one element after A's (today's `_append`);
  `_SEQ_ALL` (1): B's elements after A's, each coerced to A's element type; B no sequence is a RunError.
  Prelude: `_append A B` = `_fix __SEQ__ 0 _SEQ_ELEM`, `_cat A B` = `_fix __SEQ__ 0 _SEQ_ALL`. `_cat` is a
  prelude word, usable without coreutils; callers see no change.
- **Output:** `__EMIT__ MODE V T` sends V's text and yields V. `_EMIT_OUT` (0): T NIL streams it to
  stdout, T a string appends it to the string held at the key T spells (a missing or non-string key is a
  RunError). `_EMIT_FILE` (1): T a path, written as the whole file. Every target gets the text the stream
  would (a string its text, any other value its kernel form — `_write` of a non-string is no longer an
  error); any other T is a RunError. Prelude: `_emit V T` = `_fix __EMIT__ 0 _EMIT_OUT`, `_write V P` =
  `_fix __EMIT__ 0 _EMIT_FILE`, `_SINK` = NIL, `_print V` = `_emit V _SINK`. coreutils' `_print` and the
  REPL send through `_emit … _SINK`; `_CU_EMIT` is gone.
- **Capture:** `_output M` is a rule of `kernel/test.prs`: it points `_SINK` at a fresh buffer key
  (`_TS_OUT_<depth>`, so captures nest), runs M under `_catch ERROR`, restores `_SINK`, removes the buffer,
  and yields its text or throws the caught error on. A throw to another tag escaping M leaves the sink
  redirected (none does in the suite).
- **Input:** `__READ__ SRC` yields the next stdin line when SRC is NIL (RunError at end of input), the
  whole file when SRC is a string path. Prelude: `_read P` = `__READ__`, `_input` = `_fix __READ__ 0 __NIL__`.
- Natives: `__APPEND__`, `__PRINT__`, `__WRITE__`, `__INPUT__`, `__OUTPUT__` go; `__SEQ__`, `__EMIT__` come — net −3.

## Components

- `lib/native.ml` — `op_seq` (replaces `op_append`, word `_seq`), `op_emit` (replaces `op_print`,
  `op_write` and `op_output`, word `_emit`, streams through `Eval.emit`), `op_read` (absorbs `op_input`);
  the `ops` list.
- `kernel/prelude.prs` — mode keys `_SEQ_ELEM`/`_SEQ_ALL`, `_EMIT_OUT`/`_EMIT_FILE` beside the other
  mode keys; `_SINK`; the words `_append`, `_cat`, `_print`, `_emit`, `_write`, `_input`, `_read`.
- `kernel/test.prs` — the rule `_output`.
- `kernel/coreutils.prs` — the `_CU_EMIT` rule and the Protos `_cat` rule go; `_print` uses `_emit`.
- `kernel/repl.prs` — `_CU_EMIT X` → `_emit X _SINK`.
- `examples/helloworld-bare.prs` — `__bootstrap__ _emit _fix __EMIT__ 0 0`, `say` written over `_emit … __NIL__`.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** the natives' modes and errors in `test/protos/kernel.prs` (its `_print`/`_CU_EMIT`
  section at ~line 799 and the sequence section), `_output`'s nesting and error path beside the
  test-framework checks in `test/protos/test.prs`, coreutils' `_cat`/keys in `test/protos/coreutils.prs`,
  `test/unit/test_eval.ml`'s key list; `test/protos/examples.prs` pins every example's output.
- **Smoke script:** —
- **Delegation:** inline
- **e2e test case:** —

## Implement packages

1. **Sequence family `__SEQ__`** — `op_seq` with both modes, prelude keys and words, coreutils' `_cat`
   removed · ticket: `T-095` · files: `lib/native.ml` (`op_append`), `kernel/prelude.prs`,
   `kernel/coreutils.prs` (`_cat`), `test/protos/kernel.prs`, `test/protos/coreutils.prs`
   - [x] `_append` behaves as before; `_cat` concatenates strings and lists, coerces to A's element type,
     errors on a non-sequence B, and works without `_coreutils`
   - [x] no `__APPEND__` left in code or tests
   - [x] bubblesort n=200 ≤ 0.189 s (`bench/bench.py -c bubblesort`)
2. **I/O families `__EMIT__` / `__READ__`, capture in Protos** — `op_emit` with both modes and key
   append, `op_read` with NIL source, prelude words and `_SINK`, `_output` as a `test.prs` rule,
   `_CU_EMIT` replaced in coreutils and the REPL, the bare hello world rebootstrapped · ticket: `T-099` ·
   files: `lib/native.ml` (`op_print`, `op_output`, `op_write`, `op_input`, `op_read`),
   `kernel/prelude.prs`, `kernel/coreutils.prs`, `kernel/repl.prs`, `kernel/test.prs`,
   `examples/helloworld-bare.prs`, `test/protos/kernel.prs`, `test/protos/coreutils.prs`,
   `test/unit/test_eval.ml`, `test/unit/test_oracle.ml`
   - [x] `_emit V T` appends to a key, `_print` follows `_SINK`; `_output` captures, nests, restores the
     sink after an error and passes it on; `_write` writes a file and a non-string's kernel form; a bad
     target is a RunError; `_read` and `_input` as before
   - [x] no `__PRINT__`, `__WRITE__`, `__INPUT__`, `__OUTPUT__`, `_CU_EMIT` left in code or tests
   - [x] `helloworld-bare.prs --bare` and the REPL print as before

## Acceptance criteria

- [x] full `dune test` green, `test/protos/examples.prs` unchanged
- [x] a list print no slower than the prototype's figure (`print_heavy` 0.134 s, was 0.25 s); bubblesort
  n=200 0.184 s, not slower than 0.189 s
- [x] decisions 0194, 0195 in `sprint-decisions.md` and `docs/decisions.md`
