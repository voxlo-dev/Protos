# Spec — One slot builder

Date: 2026-11-18 · Status: draft · Tickets: `T-074`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

A slot value is built four ways: seven `_bind*` keywords read by the parser, the `_collect` prefix
the parser folds itself (`read_collect`), `_bindin` with its own lookahead
(`collects_before_bindin`), and `Mkslot` for `_get` names. Under ADR 0153 (one purpose per op)
that is one purpose spread over four mechanisms. The `_bind*` family review asked whether each
word has one purpose, the words split along the same axes, and compose with `_collect` the same
way.

## The `_bind*` review

Axes as built: **sort** (`slot.typ`: nil · place · macro · char), **extent** (`bindmode`: Plain ·
Defer · Body, Body carrying an optional grammar), **collect**.

| Word | Purpose | Verdict |
| --- | --- | --- |
| `_bind X` | a value, one deref | keeps |
| `_bindplace X` | a place, unread (lvalue) | keeps; the sort ADR 0157's targets need |
| `_bindmacro X` | evaluated, must be a macro | keeps as a pure sort word (B3) |
| `_bindchar X` | a char, an int in scalar range converts | keeps; a string is `_collect _bindchar` |
| `_binddefer X` | parsed, not evaluated | keeps |
| `_bindbody X` | a sequence of units, extent by token balance, live grammar | keeps; merge into `_bindin` ticketed (`T-081`) |
| `_bindin G X` | `_bindbody` under the grammar value G | keeps |
| `_bindraw X` | no coercion | keeps, moves axis (B1) |

- **B1 — `_bindraw` sits on the extent axis.** It parses exactly like `_bind` and differs only in
  coercion, but is modelled as `mode = Raw`. `Grammar.same_slot` compares mode, not sort, so
  `_bind X`/`_bindplace X` are parser-equal while `_bind X`/`_bindraw X` are not. Fix: raw is a
  sort; `bindmode` holds extent only.
- **B2 — `_collect` on a body slot is not one sequence level.** It switches to "each unit is an
  element, bound raw", while `typ` still claims macro, and `_collect _collect _bindin` adds a
  `TSeq` nothing reads — it binds the same as one `_collect` (no use anywhere). Three special arms
  in `eval.ml` exist for it (`coerce_slot`, `stamp_site`, the `collect_tbl` element sort). Fix: on
  a body slot `_collect` sets collect and the sort raw; a second one is a RunError.
- **B3 — whether a macro runs at its caller hangs on the sort word.** A macro bound without a site
  gets the caller's env (ADR 0101/0104) through `_bindmacro`, `_binddefer`, `_bindbody`, but not
  through `_bind`, where it runs in the rule's activation. Fix: every non-raw slot stamps an
  unsited macro; `_bindmacro` is then only its tag check. Probe: 485 unit tests and 144/144
  corpus green with `_bind` stamping.
- **Not taken here.** `_bindtype T X` replacing the sort words, plus dispatch among parser-equal
  rules by slot sort (`a + b` costs 88 activations today) → `T-080`, kernel build. Merging
  `_bindbody` into `_bindin` needs a value for the live grammar → `T-081`.

## Scope

- **In:** B1, B2, B3; `_collect` as a core op on a slot value; `read_collect` and
  `collects_before_bindin` removed; tests for each edge.
- **Out:** `T-080`, `T-081`, `T-078` (`_glued`), any surface rename; konzept §3.3/§3.4/§3.4e
  are written back at sprint close.

## Approach

The slot sort becomes its own type: `slotsort = Sort of ttag | Raw`, held in `slot.sort`;
`bindmode = Plain | Defer | Body of grammar option`. `coerce_slot` and `stamp_site` match on the
sort alone. `_collect` joins `core_ops` with arity 1 and an opcode `Collect`; its operand parses
as any nud atom, so `_collect _bind X` is `Collect(NLit NT)`, `_collect _bind _get X` is
`Collect(Mkslot …)`, `_collect _bindin G X` is `Collect(Bindin …)`. Pattern blocks already
evaluate their elements, so a slot built at eval reaches the rule build the way a literal does.

## Behaviour delta

- `_collect S`: S must be a slot value (else RunError naming what it got). Not yet collect →
  collect. Already collect → element sort wrapped in one more sequence. Body-mode slot → collect
  and sort raw; a body slot already collect → RunError.
- `_collect` before a non-slot is a RunError, no longer a ParseError.
- `_bind X` and `_bindraw X` are parser-equal: two rules differing only there share a group
  prefix (each binds its own sort, as `_bind`/`_bindplace` already do), and a younger rule of the
  same shape shadows the older.
- A macro without a site bound through any non-raw slot runs at its caller (ADR 0101 point 4
  extended to `_bind`). A place slot never holds a macro, so it is unaffected.
- Everything else reads as today: `_collect _bind X`, `_collect _collect _bind X`,
  `_collect _bindin G X`, `_collect _bindbody X`, all build-time shape checks.

## Components

- `lib/types.ml` — `slotsort`, `slot.sort`, `bindmode` without `Raw`, opcode `Collect`.
- `lib/build.ml` — `bind_kws` yields `(slotsort, bindmode)`; `bind_kw_of`, `mk_slot`; the
  `_rep` check and the led leading-slot check.
- `lib/grammar.ml` — `same_mode` without `Raw`; `check_slot`.
- `lib/eval.ml` — `coerce_slot`, `stamp_site`, the collect element sort in `eval_node`, the
  `Collect` op, `Mkslot`/`Bindin` unchanged in shape; `Collect` added to the opcode name lists.
- `lib/parse.ml` — `_collect`/`_bindin` arms, `read_collect`, `collects_before_bindin` go;
  `slot_literal` loses `~collect`; `guard` and `erase_typ` read `slot.sort`.
- `lib/oracle.ml` — slot printing, opcode name.

## Strategy

- **Testing:** core · **e2e:** no (the corpus is the acceptance gate)
- **Test scope:** `test_eval.ml` (B2 error, B3 stamping through `_bind`, `_collect` op incl.
  non-slot error), `test_grammar.ml` (B1 parser-equality), `test_parse.ml` (`_collect` chains
  parse to the same slots as before), `test_build.ml` (keyword → sort); existing helpers in
  `test/helpers.ml` follow the type change.
- **Smoke script:** —
- **Delegation:** inline

## Implement packages

1. **Slot sort axis (B1, B3)** — `slotsort`, `bindmode` without `Raw`, `stamp_site` on the sort
   · ticket: `T-074` · files: `lib/types.ml`, `lib/build.ml`, `lib/grammar.ml`, `lib/eval.ml`,
   `lib/parse.ml`, `lib/oracle.ml`, `test/*`
   - [ ] `Raw` is no `bindmode`; every match on the sort is exhaustive, no `_` arm
   - [ ] `_bind X`/`_bindraw X` parser-equal, each binding its own sort (test)
   - [ ] an inline macro passed through `_bind` runs at its caller (test)
   - [ ] unit tests and corpus green
2. **`_collect` as an op (R3, B2)** — opcode `Collect`, parser arms removed · ticket: `T-074` ·
   files: `lib/types.ml`, `lib/parse.ml`, `lib/eval.ml`, `lib/oracle.ml`, `test/*`
   - [ ] `read_collect` and `collects_before_bindin` gone; `_collect`/`_bindin` have no parser arm
         of their own beyond the core-op table and `bindin_literal`
   - [ ] the special body arms in `coerce_slot`/`stamp_site`/`collect_tbl` gone
   - [ ] `_collect _collect _bindbody X` and `_collect 5` are RunErrors (tests)
   - [ ] unit tests and corpus green, `git status corpus/` clean

## Acceptance criteria

- [ ] One path builds a slot: keyword + name (or `_get`), with `_collect` and `_bindin` ops over it
- [ ] B1, B2, B3 hold as in the Behaviour delta, each pinned by a test
- [ ] 485+ unit tests and the 144-case corpus green, no corpus file changed
- [ ] `T-080` and `T-081` on the backlog
