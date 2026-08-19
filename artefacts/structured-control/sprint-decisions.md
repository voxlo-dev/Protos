# Decisions — sprint structured-control

Loops and conditionals as derived surface, the frame stack, and the pull cursor.

These sections predate the current ADR shape: each carries a `**Status:**` line — status,
date, sprint and any supersede relation — where a section written today would carry
`**Ticket:**`. Content is unchanged from `docs/decisions.md`; only the order was flipped to
ascending so new sections append at the bottom. The one-line index over all decisions is
[`docs/decisions.md`](../../docs/decisions.md).

## 0024 — The loop condition is a key, not a macro

- **Status:** accepted · 2026-07-27 · sprint `structured-control` (AD-1)
- **Context:** `_whilenz` needs a condition. Either a **key** (re-tested each iteration, body must write
  it) or a **macro** (`_exec`d each iteration, its result tested). The macro form looks more convenient:
  the caller does not have to thread re-evaluation.
- **Decision:** key form — `_whilenz <key> <macro>`, fixed arity 2, same shape as the deleted
  `_brz <key> <target>`. The macro operand may be a key or an inline `_macro … _end` (ADR 0010).
- **Consequences:**
  - The "every caller threads re-evaluation" objection does not hold: exactly one site threads it,
    `WHILE_M` in the prelude, in two lines. The surface `while … do …` (with its `_ntdefer` condition
    slot, ADR 0019) is unchanged.
  - **`break` is free** — the body writes the condition key. The same trick gives one-shot execution,
    which is what 0026 builds `if` on, and what `ISZERO_M`/`ISNEG_M`/`AND_M`/`OR_M` are built on.
  - Smallest possible core: the macro form would have needed replacement constructs for both.

## 0025 — Loop polarity is positive: `_whilenz` / `_whilelz`

- **Status:** accepted · 2026-07-27 · sprint `structured-control` (AD-2)
- **Context:** the draft `prelude/prelude_whilez.txt` uses `_whilez` (loop while zero), inherited from
  `_brz`'s inverted reading. `while cond do …` reads positively, so every condition has to be negated.
- **Decision:** `_whilenz <key> <macro>` loops while `key != 0`; `_whilelz <key> <macro>` loops while
  `key < 0`.
- **Consequences:**
  - Measurable gain in the draft: the `_exec NOT_M` line after each condition evaluation in `WHILE_M` and
    in the comparison macros disappears.
  - Breaking with the `_brz`/`_brlz` naming lineage costs nothing — those instructions are deleted in
    this same sprint.
  - `prelude/prelude_whilez.txt` is therefore a **reference, not a template**: every loop in it must be
    inverted when carried over.

## 0026 — `if` stays derivable: no `_ifz`/`_ifnz` core instruction

- **Status:** accepted · 2026-07-27 · sprint `structured-control` (AD-3)
- **Context:** with 0024 in place, a conditional is a loop that runs at most once (first body line clears
  the condition key). A dedicated `_ifnz` would be arity-2 and trivial to implement, and would make
  `IF_ELSE_M` obviously readable.
- **Decision:** no. Anything the prelude can build does not belong in the core — that is the point of
  Protos. `IF_ELSE_M` remains a single prelude rule with an `_opt` else branch (ADR 0015 unchanged).
- **Consequences:**
  - The `IF_ELSE_M` site needs an `ELSE` sentinel and clobbers `ACC`; it must carry a comment explaining
    the one-shot-loop encoding, or it is unreadable.
  - Revisit if the prelude's control-flow section becomes unmaintainable.

## 0027 — Non-local exit is dropped without replacement; `break` comes from the condition key

- **Status:** accepted · 2026-07-27 · sprint `structured-control` (AD-4)
- **Context:** `Lbl` values plus `#jmp` gave longjmp semantics with body-identity checks (konzept §6.2):
  non-local exit from nested frames, exercised by `corpus/unwind-hook` and the early abort in
  `corpus/recursion`. Removing the label machinery removes that capability. Options weighed: keep a
  minimal `_return` (abort current frame), introduce a structured escape value, or drop it entirely.
- **Decision:** drop it entirely for this sprint. `break`/`continue` are covered by 0024 (write the
  condition key from inside the body); early exit from a macro is expressed by wrapping the remainder of
  the body in a one-shot loop. No `_return`, no escape type.
- **Consequences:**
  - `corpus/unwind-hook` is deleted; `corpus/recursion` is rewritten to prove the one-shot-loop idiom
    keeps recursion expressible — that rewrite is the load-bearing evidence for this decision.
  - `_lblof` (konzept §11) and the whole computed-jump branch disappear from the roadmap.
  - `--test-lbl` in `bin/main.ml`, the `#jmp` prelude rule and the `Lbl` value type are removed.
  - ADR 0021 is **partly stale from here on**: its rationale rests on `_brz`/`#jmp` setting the
    instruction pointer to `units_toks.(ip)`. That mechanism is gone; prec 10 is free again. 0021 stays
    as written (append-only) — this entry is the correction.
  - If the restriction proves too tight in practice, restoring a frame exit is its own sprint.

## 0028 — Removing forward jumps unlocks lazy segmentation (follow-up sprint)

- **Status:** proposed · 2026-07-27 · sprint `structured-control`
- **Context:** segmentation must be purely lexical and eager today because `segment` has to produce a
  label table of unit indices *before* any grammar exists (ADR 0021, konzept §1.3). That circularity is
  what blocks a delimiter table (`_delim { }`) and multi-line `{ … }` blocks (ADR 0020/0023).
- **Decision:** once 0024–0027 land and no jump can target a unit index, segmentation may become lazy —
  units produced on demand, with the grammar available at segmentation time. Deliberately **not** part of
  the `structured-control` sprint: that sprint only removes the blocker.
- **Consequences:**
  - ADR 0021's argument "EOL cannot be dropped, it is the instruction boundary" loses its premise. EOL
    stays untouched in `structured-control`; revisiting it is this entry's sprint.
  - 0020 and 0023 should be decided together with this one, not piecemeal.

## 0029 — A core operand may be an inline `_macro … _end` (`AMacro`)

- **Status:** accepted · 2026-07-27 · sprint `structured-control`
- **Context:** `_whilenz`/`_whilelz` (0024) take a macro as their second operand, and the prelude
  writes that body inline: `_whilenz K _macro … _end`. But `arg` only had `AName`/`ADeref`/`ALit` —
  a `UCore` operand could not hold a macro at all. That is why `_store`/`_delete` carrying a meta
  block are routed to `UMeta` instead (ADR 0011).
- **Decision:** add a fourth operand form, `AMacro of tok list * value option ref`. `parse_core`
  captures the balanced block as a raw slice; `arg_value` builds it via `Build.build_one` on first
  evaluation and memoises it — the same build-once contract as `NBuild` in expression position
  (ADR 0010).
- **Consequences:**
  - A loop body keeps **one** identity across all iterations. Binding it to a key instead
    (`BODY = _macro … _end` before the loop) would allocate a fresh `body_id` on every execution of
    the enclosing macro and clobber that key under nesting — which is why this is a core change and
    not a prelude idiom.
  - `_exec` accepts the inline form too, for free.
  - Routing these units to `UMeta` (the `_store` precedent) was rejected: `eval_build` lives in
    `build.ml`, which `eval.ml` depends on, so a loop implemented there would invert the module
    dependency.
  - `corpus/inline-loop` now pins the build-once property through a loop body rather than through a
    backward jump.

## 0030 — The top-level unit cache is dead code and is removed

- **Status:** accepted · 2026-07-27 · sprint `structured-control`
- **Context:** `lib/cache.ml` held a `(unit index → gv × unit_parse)` cache for frame 0. Its whole
  purpose was the backward jump (konzept §6.3): re-reaching a unit re-parsed it only if the grammar
  version had moved on since. Macro bodies never used it — their parse lives in `macro.parse` and
  never invalidates (§5.2).
- **Decision:** delete the module. With 0024–0027 there is no backward jump, so every top-level unit
  is reached exactly once and `Cache.find` can never hit. The driver now parses each unit with the
  grammar current at that point and evaluates it immediately.
- **Consequences:**
  - `corpus/jump-backward-over-expr` (the case that exercised the re-parse path) is deleted rather
    than migrated — the path it covered no longer exists.
  - "Unit *i* parses under the grammar unit *i−1* installed" is still the load-bearing property and
    is still observable via `--parse-dump` (`Eval.parse_log` keeps the gv column).
  - If lazy segmentation (0028) ever reintroduces re-reachable units, this comes back as a new
    decision, not as a revert.

## 0031 — An inline macro's `cap` is its parse-time grammar, not its build-time grammar

- **Status:** accepted · 2026-07-28 · sprint `structured-control`
- **Context:** the language had two freeze points for `macro.cap`. A named macro (`M = _macro … _end`,
  a `UMeta` unit) is built when the unit executes, so its `cap` is the grammar at that moment — and
  because each execution of the definition creates a *new* macro value, that is self-consistent. An
  inline `_macro … _end` (`NBuild`/`AMacro`, ADR 0010/0029) is memoised: the value is created **once**
  but its site runs many times, so "the grammar when it was built" means "the grammar during whichever
  activation happened to reach this site first". `build.ml` admitted as much ("just at first eval, not
  install"). Inside a macro body the two moments genuinely diverge: the whole body is parsed at first
  activation under `macro.cap`, but a later body unit builds its inline macro only when execution
  reaches it — a rule installed by an earlier body unit sits in between.
- **Decision:** an inline macro captures the grammar its source slice was **parsed** under. `NBuild`
  and `AMacro` gain a `grammar` field, filled from `st.g` in `capture_build`/`defer_wrap`/`parse_core`;
  `Build.build_one ~cap` threads it into `bstate`, and `build_macro` reads `st.cap` instead of
  `!Grammar.current`. Inside a macro body this makes the inline macro's `cap` equal to the enclosing
  body's `cap`. The rule is now sayable in one line: *an inline macro literal freezes lexically, an
  executed macro definition freezes dynamically.*
- **Consequences:**
  - Building still happens at first eval — it must, because it allocates a `body_id` and the §4.1
    parse invariant forbids side effects. Only the captured grammar moves; ADR 0010's build-once
    identity is untouched.
  - Snapshotting a persistent grammar is a pure value copy, so the parse stays pure.
  - Verified behaviour-neutral on the existing suite: all 79 unit tests and all 23 corpus cases pass
    **unchanged** — no `out.dict` needed re-blessing, so no inline macro in the prelude or corpus was
    built at a different `gv` than it was parsed. The corpus therefore did not cover this at all; the
    new `t_inline_cap_is_parse_time` is the regression net, and it was confirmed to fail under the
    old build-time freeze.
  - `artefacts/interpreter-init/spec-interpreter1.md` §7 ("`_macro` … friert `cap = !current` ein") stays accurate for
    the `UMeta` path only; this entry is the correction for the inline path.
  - Does **not** touch the `cap`-freeze itself, which stays: it is what allows `macro.parse` to be one
    unconditional cache with no gv-invalidation (the mechanism ADR 0030 deleted).

## 0032 — The frame stack pays for itself as the `RunError` context; no pop on the error path

- **Status:** accepted · 2026-07-28 · sprint `structured-control`
- **Context:** after 0024–0027 stripped the instruction pointer and the label table, the frame stack
  was read by nothing in the interpreter — `push`/`pop` maintained it only so `depth` could guard
  runaway recursion, `Frame.current` was referenced solely by its own unit test, and `frame.fid` was
  written but never consumed. Meanwhile `types.ml` §10 has always claimed a `RunError` carries a
  "frame-chain (body_id stack) + ip" context column, which it did not. Options: delete the stack and
  keep a bare counter, or make it deliver the documented context.
- **Decision:** deliver the context. `Frame.chain`/`Frame.context` format the live `body_id` stack
  (`" in macro#1 <- macro#2 <- top-level"`), `Frame.current` is deleted, and `fid` now has exactly
  one consumer. Crucially `activate` **stops popping on the error path**: an error aborts the whole
  run (nothing between it and `run_source` catches a `RunError`), so leaving the stack intact is what
  lets `drive_frame0` format the chain at the catch site. `Frame.reset` at the start of every run
  clears it, which the REPL already did per input.
- **Consequences:**
  - Deleting the stack instead was rejected: in a language whose control flow is nested macro
    activations, "where did this fail" is worth more than the ~20 lines it costs, and §10 promised it.
  - Formatting at one catch site (rather than at each of the ~25 `raise (RunError …)` sites) is what
    keeps the diff small — the price is that the chain is the one at *unwind* time, which is the same
    stack because nothing pops on the way out.
  - `out.error` compares only the error *class*, so the corpus is unaffected. One unit test asserted
    an exact message and was updated; `t_error_context_chain` now pins the nested shape.
  - The `+ ip` half of §10's promise stays unfulfilled and is now unfulfillable — there is no
    instruction pointer since 0024–0027. The comment is corrected in place.

## 0033 — Top-level segmentation is a pull cursor (realises the top-level half of 0028)

- **Status:** accepted · 2026-07-28 · sprint `structured-control`
- **Context:** ADR 0028 established that removing forward jumps lets segmentation become lazy, and
  left the follow-through to a later sprint. `main.ml` still computed the whole unit table up front
  (`Lex.segment (tokenize src)` over prelude+source in one pass) and handed the array to
  `drive_frame0`. That eager pass is precisely what ADR 0020 named as limit (iii): a delimiter
  registered by the prelude arrives too late, because every boundary was already decided.
- **Decision:** `Lex` gains a `cursor` + `next_unit` pull API; `segment` becomes a thin drain over
  it and stays the eager form for macro bodies (§5.2, one cached parse per value) and for the tests
  that assert unit boundaries. `Eval.drive_frame0`/`run_toplevel` now take the raw `tok array` and
  pull one unit at a time: unit *i* is parsed **and fully evaluated** before unit *i+1*'s extent is
  computed.
- **Consequences:**
  - **Behaviour-neutral by construction, and measured so:** `next_unit` is still purely lexical
    (konzept §1.3), so this moves *when* a boundary is decided, not *what* decides it. All 80 unit
    tests and 23 corpus cases pass with no re-blessing.
  - The value delivered is the seam, not an observable feature — deliberately so. It is only worth
    having because a grammar-aware boundary follows; standing alone it would be speculative
    structure.
  - `run_toplevel : tok array -> unit` (was `tok array array`), which is also simply a nicer API —
    callers no longer segment by hand.
  - Does **not** touch macro bodies: `ensure_body` still segments the whole body eagerly at first
    activation. Making *those* lazy is the `cap`-freeze question, which stays closed (ADR 0031).
  - ADR 0028 stays `proposed`: its `_delim`/multi-line-block half is not done, and 0020/0023 are
    still open. This entry realises only the mechanism, not the payoff.
