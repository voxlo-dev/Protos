# Spec — Live macro bodies

Date: 2026-10-20 · Status: done · Tickets: `T-004`, `T-005`

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`.

## Goal / problem

`ensure_body` parses a whole macro body at first activation under its frozen `cap` and caches it
forever. A `_bindbody` slot finds its end by parsing its units under the enclosing grammar
(ADR 0085). Either way, a rule installed inside a body is invisible to the body's next line, which
blocks local functions (`T-052`) and forces `define`'s raw-text body (`T-051`). This spec makes a
body parse unit by unit under its own grammar (ADR 0108) and makes a body slot end at a token
balance (ADR 0110).

## Scope

- **In:** a grammar per macro frame and change propagation to every frame on the stack; one unit
  cursor and one parse step for frame 0 and macro frames; the body-parse cache under the empty
  delta; `_bindbody` extent by token balance; body parses in `--parse-dump`; corpus cases;
  re-blessing the traces that move. `T-005` closes because `body` becomes the cursor.
- **Out:** recapture primitive and `define` on `_bindbody` (`T-051`); `_quote` back to flat
  (`T-051`); local functions in ProScript (`T-052`); any grammar scope (ADR 0109). The docs
  (konzept §3.4c, §5.1, §5.2, the 0031/0085 revisit notes) are this run's docs step.

## Approach

**Grammar per frame (ADR 0108, 0112).** A macro frame owns a grammar that starts at its macro's
`cap`. `_rule`/`_ruleright`/`_unrule` keep updating `Grammar.current`. Then the same change is
applied to every frame on the stack that owns a grammar, so the callers of the frame that made the
change see it too. A rule keeps its `rv` in every grammar it enters. The frame grammar takes the
global version the change produced as its `v`, so a body that changes nothing shows the same
numbers as today. Removing a rule a frame grammar does not hold leaves that frame unchanged.
Frame 0 (top level, driven text) owns no grammar: it reads `Grammar.current`, as today.

**One cursor, one step.** `body` becomes the cursor over a frame's units: tokens, position,
grammar source, delta. `Eval.next_unit` parses the next unit under the frame's grammar, advances
the cursor and logs the parse. `drive_stream` (frame 0) and `run` (macro frames) both loop over
it. The error handling of the two callers stays as it is. `ensure_body` disappears.

**Cache (ADR 0112).** The delta is the net change set relative to `cap`: the rvs added and the
rvs of `cap` removed. Installing a rule and then removing it cancels out. While the delta is
empty, a unit is looked up in and stored to `macro.cache` (position → node, end position), shared
by every copy of the macro. Under a non-empty delta the unit is parsed fresh every time and not
stored.

**Token balance (ADR 0110).** `read_body` no longer parses. The opener is the terminal standing
directly before the body slot in the pattern, if there is one; the stop is the terminal after it.
An opener raises the depth, a stop at depth > 0 lowers it, and a stop at depth 0 ends the slot. A
stop `"\n"` matches `TNL`. Running out of tokens before that is a ParseError naming the expected
stop. The slice is wrapped as today (`_macro … _end`, or passed through by `is_whole_macro`), with
the enclosing parse grammar as its `cap`. Its units are parsed by the cursor at activation.

## Behaviour delta

- A macro body parses one unit at a time. Unit *n* sees `cap` plus every grammar change made
  during this activation before unit *n*, by the body itself or by anything it called.
- A rule installed elsewhere after the body's snapshot stays invisible to it, for its whole
  activation.
- Grammar changes stay global: after the body returns, the top level sees them (ADR 0109).
- A `_bindbody` slot ends at the balanced stop terminal. Its content is not parsed at read time:
  a parse error inside a block surfaces when the block is first activated, after the units before
  it have run. A block that is never activated never reports one.
- A stop terminal inside a string in a block (`" } "`) breaks the balance (known limit, ADR 0110).
- A removal reaches the callers too. So a body whose later units still need a rule must not call
  anything that removes it. That is why `UNLOAD_PROSCRIPT` loops in core syntax: a ProScript `for`
  would lose `run` from its own `WHILE_M` frame halfway through the loop.
- `--parse-dump` lists body unit parses next to top-level ones. A body unit taken from the cache
  is not a parse event and is not listed.

## Components

- **`lib/types.ml`**
  - `gsrc = Live | Own of { mutable g : grammar; mutable added : gv list; mutable removed : gv list }`.
    `Live` is frame 0, which reads `Grammar.current`. `added`/`removed` form the delta.
  - `body = { btoks : tok array; mutable pos : int; gram : gsrc; owner : macro option }`. This is
    the cursor. `owner` is the macro whose cache serves it; it is `None` at frame 0.
  - `macro.cache : (int, node * int) Hashtbl.t`, mapping a position to the unit parsed under `cap`
    and its end position.
  - `gchange = GAdd of rule | GRemove of rule`.
- **`lib/grammar.ml`**
  - `add_at : grammar -> rule -> v:gv -> grammar` inserts an already-stamped rule. `install` is
    `add_at g (stamp g r) ~v:(g.v + 1)`.
  - `remove_at : grammar -> rule -> v:gv -> grammar option`. `remove` uses it with `g.v + 1`.
- **`lib/frame.ml`**
  - `propagate : gchange -> v:gv -> unit` applies the change to every `Own` frame on the stack and
    updates its delta. A `Live` frame is skipped, and a `GRemove` its grammar lacks is a no-op.
- **`lib/build.ml` / `lib/eval.ml`**
  - The `_rule` path (`install_rule`/`eval_rule`) and `Unrule` call `Frame.propagate` after
    updating `current`, with `current.v` as `v`.
  - `make_macro` creates an empty cache table.
- **`lib/eval.ml`**
  - `next_unit : frame -> node option` reads the next unit off `f.body` under its grammar, through
    the cache when the delta is empty, and logs every real parse.
  - `activate` builds an `Own` cursor and `run` loops `next_unit` → `eval_unit`. A parse error in a
    body keeps today's "— in a macro body …" note.
  - `drive_stream` builds a `Live` cursor and loops the same step. Its `cur_line`/error decoration
    is unchanged.
  - `parse_log : (body_id * int * gv * node) list`: the frame id (0 = top level), the unit index
    within that cursor, the grammar version and the node.
- **`lib/parse.ml`**
  - `read_body st ~opener ~stop` does the balance scan with no parse. `walk` passes the terminal
    before the slot as `opener`.
- **`lib/oracle.ml`**
  - `parse_line` keeps the top-level format `(unit <idx> gv=<gv> <node>)` and renders body entries
    as `(body#<id> unit <idx> gv=<gv> <node>)`.

## Strategy

- **Testing:** light-tdd · **e2e:** no
- **Test scope:**
  - `test/test_grammar.ml`: `add_at`/`remove_at` keep `rv`, set `v`, and `install`/`remove` behave
    as before.
  - `test/test_frame.ml`: `propagate` updates `Own` frames only and keeps the delta net
    (add then remove gives an empty delta).
  - `test/test_parse.ml`: `read_body` balance covers a nested opener, an unterminated block, a
    `"\n"` stop, a body using syntax the parse grammar lacks with no error at read time, and the
    `is_whole_macro` pass-through.
  - `test/test_eval.ml`:
    - a rule installed in a body is usable on the next line;
    - a callee's change is visible to the caller's next line;
    - a rule installed elsewhere after the snapshot is invisible;
    - cache: the second activation of a change-free body logs no parse, while units after a
      change re-parse;
    - `_unrule` brings the delta back to empty.
  - `test/test_oracle.ml`: body entries in the parse dump.
  - `corpus/`: new cases for live bodies (core `_macro` + `_rule`), a ProScript block using a rule
    installed on the block's previous line, and a block parse error surfacing at activation.
- **Delegation:** delegated

## Implement packages

1. **Contract & tests** — the types, signatures and stubs from Components, plus the tests in Test
   scope and the new corpus cases with hand-written expected outputs. No logic: new functions
   raise `Failure "not implemented"`. The old path is adapted only as far as needed to compile, and
   may route through the stubs · ticket: `T-004`, `T-005` · files: `lib/types.ml`,
   `lib/grammar.ml`, `lib/frame.ml`, `lib/eval.ml`, `lib/parse.ml`, `lib/oracle.ml`,
   `lib/build.ml`, `test/test_*.ml`, `corpus/<new>/`
   - [x] `dune build` compiles.
   - [x] `dune test` is red, and every new failure traces to a stub (not a compile, import or
     fixture error). The failing tests are listed in the report.
2. **Frame grammar & propagation** — `add_at`/`remove_at`, `Frame.propagate`, and the hook in the
   `_rule`/`_unrule` paths · ticket: `T-004` · files: `lib/grammar.ml`, `lib/frame.ml`,
   `lib/build.ml`, `lib/eval.ml`
   - [x] The `test_grammar` and `test_frame` contract tests are green.
   - [x] Top-level grammar versions are unchanged for programs whose bodies change no grammar.
3. **Cursor, live driver, cache, parse dump** — `next_unit`, `activate`/`run`/`drive_stream` on
   one step, the cache under the empty delta, the body entries in `parse_log` and Oracle,
   `ensure_body` removed · ticket: `T-004`, `T-005` · files: `lib/eval.ml`, `lib/types.ml`,
   `lib/oracle.ml`, `lib/build.ml`
   - [x] The live-body `test_eval` tests, the cache tests and the `test_oracle` tests are green.
   - [x] The corpus is green apart from cases that need `_bindbody` balance (package 4).
   - [x] `body` is the cursor record, so `T-005` is closed by this package.
4. **Token balance for `_bindbody`** — `read_body` by balance, `opener` threaded from `walk`,
   corpus re-bless of the traces that move · ticket: `T-004` · files: `lib/parse.ml`, `corpus/`
   - [x] The `test_parse` balance tests and the ProScript block corpus cases are green.
   - [x] Every re-blessed corpus diff follows from this spec: a moved block parse error, or the
     `proscript.prs` text an `out.dict` embeds. Each one is listed in the report, and
     `git status corpus/` is reviewed.
   - [x] Full `dune test` is green.

## Acceptance criteria

- [x] A `_macro` body installs a rule with `_rule` and uses it on its next line.
- [x] A rule installed by a callee is usable on the caller's next line.
- [x] A rule installed at top level after a macro's capture is not seen inside that macro's body.
- [x] A ProScript `{ … }` block can use a rule installed on its own previous line.
- [x] A parse error inside a block is reported at the block's first activation, with the line of
  the offending token.
- [x] A body that changes no grammar is parsed once over all its activations, as visible in the
  parse dump.
- [x] `--parse-dump` shows body unit parses.
- [x] `dune test` is green. The only corpus diffs are the new cases and the `out.dict`s that
  embed `proscript.prs`.
- [x] `T-005` is closed: `body` is the cursor record.
