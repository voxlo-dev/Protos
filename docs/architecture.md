# Architecture — Protos

<!-- CONTRACT (binding — the STATUS mechanic is protocol between skills, keep it exact; the
     section layout is only a suggestion):
  - PURPOSE: the planned/implemented software *structure* — where things live and how the
    pieces connect. Optimised as agent context: "where does X live", boundaries, entry points.
  - WHO WRITES: seeded as `draft` by `project-initialiser`; `maintain-docs` fills subsystems
    from real code as they're built.
  - BOUNDARIES — keep these OUT: product behaviour/rules → `docs/konzept.md` (fills the role
    of behaviour.md for this project — it is the language-semantics rulebook); the *why* of a
    choice → `decisions.md`; api signatures, setup, gotchas → `dev.md`. This doc answers
    only *structure*.
  - STATUS (exact): doc top = `draft → partial → current`; each subsystem = `planned → implemented`.
    Never mark `implemented` from a plan alone — only from shipped code.
  - STRUCTURE: scale to the project. Sections below are suggestions; drop what you don't use,
    never leave them empty. Diagrams are OPTIONAL — in an indexed repo codegraph is the live
    structure; keep any diagram here only if it earns its upkeep.
  - SPLIT at ~300–500 lines → one file per subsystem under `architecture/`, keep this as the index.
-->

**Status:** current

## Overview / System context

Protos is a self-extending rewriting language: a minimal dictionary-based core, grown at
runtime through a meta layer (`_word`/`_bind`/`_pattern`/`_macro`/`_rule`) into a user-extensible
surface syntax. Interpreter #1 (this repo) is a from-scratch OCaml implementation — a CLI that
reads a `.prs` source (see `examples/proscript.prs`), tokenizes, incrementally parses and
evaluates it. No external services; state lives entirely in an in-process dict + frame stack.
Full design rationale: `docs/konzept.md`. Full module contract: `artefacts/interpreter-init/spec-interpreter1.md` §12.

## Module map

| Module / path | Responsibility | Entry point |
| --- | --- | --- |
| `bin/main.ml` | CLI (`--trace`, `--parse-dump`, `--max-depth`), corpus runner (holds the wired ProScript path, ADR 0058), `--repl` — which starts bare | `main` |
| `lib/types.ml` | Value/macro/slot/pattern/rule/grammar/node/frame ADTs + the value-representation constructors (`seq_of_list`, `seq_of_string`/`string_of_seq`) | type defs only |
| `lib/lex.ml` | Tokenizer; unit segmentation as a pull cursor (`cursor`/`next_unit`, drained by `segment`) — boundaries are purely lexical | — |
| `lib/grammar.ml` | Persistent grammar map (nud/led), rule install, slot precedence, and `follow_of` — the one FOLLOW notion both `build.ml` and `parse.ml` read | — |
| `lib/build.ml` | `eval_build` — meta layer (`_macro`/`_pattern`/`_word`/`_bind`/`_bindkey`/`_bindmacro`/`_bindchar`/`_binddefer`/`_rule`); a slot's sort comes from its bind keyword, no registry (ADR 0065) | — |
| `lib/parse.ml` | Pratt parser + pattern match (side-effect-free), unit dispatch | — |
| `lib/frame.ml` | Frame stack, depth limit, `RunError` frame-chain context | — |
| `lib/eval.ml` | Unit eval, post-order `eval_node`, bind coercion, core ops, file I/O, the top-level driver, `_exec`/`_get` | — |
| `lib/oracle.ml` | Dict/trace/parse-dump serialization for corpus conformance | — |
| `examples/proscript.prs` | **ProScript** — the bootstrap program: grows the surface syntax (arith/compare/logic/conditionals/list-literal/string literals/`/* */`/`;`/`for`/`until`) from the core, layered by capture dependency (ADR 0007). Not part of the interpreter — a program loads it itself (ADR 0058). Read alongside `docs/proscript.md` | — |
| `corpus/` | §9 acceptance suite (55 cases); each dir has `in.src` + expected `out.dict`/`out.trace`/`out.error`, optional `args`, a `+proscript` opt-in marker (ADR 0008) and — since file I/O — any fixture files the case reads | run via `dune test` |

Two globals live outside `types.ml` where §12 leaves no home (ADR 0006): the dict `mem`, the
read-origin table `origin` and the body-id counter in `build.ml`, the grammar `current` in
`grammar.ml`, the frame stack in `frame.ml`, and the `_print`/parse-dump logs in `eval.ml`. The
former slot-type registry is gone (ADR 0065) — a slot's sort now lives entirely in the pattern
that binds it, so there is nothing left to track outside the dict. `origin` (ADR 0061) maps a key to the path `_read` filled it from, so
`_exec` can name a driven string after its **file** instead of after the key; it is diagnostics
only, and `Build.set_mem` — the single funnel for every dict write — drops the entry on any
other write so the name can never go stale.

## Subsystems

### Lexer & pre-scan

- **Status:** implemented
- **Purpose:** turn the whole source into tokens once, then locate unit boundaries without any
  grammar (spec §3). Units are a plain sequence — there is no addressable unit index (ADR 0024–0027).
- **Interface:** a pull cursor (`cursor` + `next_unit`) plus `segment`, the eager drain over it.
  Two callers, two modes: the top-level driver *pulls* one unit at a time, so unit *i* is evaluated
  before unit *i+1*'s extent is computed (ADR 0033); macro-body parse *drains* the whole body at
  first activation, because that parse is cached in the macro value (§5.2).
- **Depends on:** nothing (pure, grammar-independent).
- **Notes:** newline-separated units at zero `_end` balance — and, since ADR 0071, nothing else:
  the arity table that used to cut a core-op unit short moved to `parse.ml`'s nud side, so a unit
  boundary is purely lexical again.
  An `_end` at balance 0 is a `ParseError` **at that token** — letting the balance go negative
  would disable the end-of-line stop for the whole rest of the stream, so the unit would swallow
  every following line and the error would surface wherever that garbage unit failed instead.
  A token is `{ k : tkind; sep; raw }` (ADR 0043): its exact source text plus the whitespace run
  immediately preceding it, so Σ (`sep ^ raw`) reconstructs the source. This is what makes `_quote`
  possible at all — and it lives *on the token*, not as an offset, because a token slice outlives
  its source string (REPL per-input tokenisation, lazy macro-body parse). `Build.bpeek`/`Parse.peek`
  return `tkind option`; anything needing a span indexes the array directly. `src` (ADR 0057) rides
  along for the same reason: `Lex.tokenize ~src` stamps every token, so a lazily-parsed body still
  names the file it was *written* in rather than the one that activated it.

### Grammar

- **Status:** implemented
- **Purpose:** persistent, versioned nud/led rule map; `_rule`/`_ruleright` installs a new
  version effective from the next unit (spec §2, §3.1).
- **Interface:** `install`, rule lookup by head; macro values capture a grammar snapshot at
  definition time (closure-over-grammar semantics).
- **Depends on:** `types.ml`.
- **Notes:** two pure functions here are shared vocabulary rather than grammar state, and they
  live in this module because `build.ml` and `parse.ml` both depend on it and neither depends on
  the other (§12). `slot_prec` answers *how far a slot parses* between the two sentinels
  `loosest` (−1, below every installable precedence) and `tightest` (`max_int`, above all of
  them — exactly one nud atom, ADR 0069). `follow_of ~outer` answers *what terminal follows a
  position in a pattern*: `build.ml` validates a pattern against it at install time and
  `parse.ml` gates on it at match time, so the two can never disagree about where an `_opt` or a
  `_rep` ends.

### Parser

- **Status:** implemented
- **Purpose:** Pratt expression parsing + side-effect-free pattern match producing a parse
  tree (spec §4); a match now yields a variable-arity `binding list` per rule (`BVal`/`BNil`/
  `BCollect`) to carry `_opt`/`_rep` results (konzept §3.4).
- **Interface:** `parse(minPrec)`, per-unit dispatch (`UMeta`/`UExpr`, ADR 0011/0071).
  The nud for `_macro`/`_pattern` captures an inline operand as `NBuild` (konzept §3.5, ADR 0010) —
  built once and memoised on first `eval_node` reach, not at parse time. An `_binddefer` slot reuses
  exactly that: `walk` parses it normally, then re-wraps the consumed token slice as a synthetic
  inline `_macro` (konzept §3.4b, ADR 0019), so deferral costs no new value type and no evaluator
  change. A core operand may itself be an inline `_macro … _end` — the loop ops' body form, and since
  ADR 0071 an ordinary `NBuild` like any other, memoised the same way. `_word <token>` is a
  built-in nud producing a string `NLit`, so a terminal reads the same in every position
  (ADR 0056/0059); built in rather than installed as a rule, because the bootstrap loader must be
  able to name a path with no grammar loaded. Core instructions **are** expressions (ADR 0071):
  each is a built-in nud reading its fixed arity of operands at `Grammar.tightest` — exactly one
  nud atom each (ADR 0075) — so they nest freely while a surface led operator in operand position
  needs `( )`. `corpus/core-op-nests` and `corpus/operand-is-one-atom` pin both halves.
  `PQuote` is the one pattern element the *match* turns
  into a value: it scans raw tokens to the closing delimiter, reassembles the source from their
  spans, strips at most one whitespace character per end and decodes UTF-8 into an
  `NLit (VSeq (TChar, …))` (ADR 0044). Purity is intact — a string literal is a literal.
- **Depends on:** `lex.ml`, `grammar.ml`.
- **Notes:** the match walk carries two pieces of context a pattern cannot see from inside
  itself. `~outer` is the FOLLOW inherited from the enclosing `_opt`/`_rep`, and `rep_pos`
  (`Outside | Separated | Adjacent`) says whether the walk is a repetition body and whether its
  iterations are terminal-separated — which decides both the collect binding shape and a
  body-final slot's precedence (ADR 0069). Beyond one rule's pattern there is `pstate.pending`,
  a stack of the FOLLOW of every slot currently being parsed: a rule parsed *inside* another
  rule's slot has no other way to see the enclosing terminal, which is what an `_opt` at the end
  of a nested pattern must gate on (ADR 0066). Pushed and popped in the `PSlot` branch around
  the recursive `parse`, including on the exception path.

### Meta layer (`build.ml`)

- **Status:** implemented
- **Purpose:** the layer the language grows itself through — `eval_build` reads a meta unit
  (`_macro`/`_pattern`/`_word`/the `_bind*` family/`_rule`/`_ruleright`) and produces a macro
  value, a pattern, or an installed rule (spec §7).
- **Interface:** a cursor over the meta token stream (`bpeek`/`badv`), `read_pelems` recursing
  into the `_end`-closed sub-patterns, and `install_rule` deriving a rule's `(role, head)` from
  `pattern[0]`. `read_subpattern` is that recursion factored out so `_opt`/`_rep`/`_quote` can
  also stand bare after `_rule <prec>` (T-022). `set_mem` is the single funnel for every dict
  write.
- **Depends on:** `lex.ml`, `grammar.ml`, `types.ml`.
- **Notes:** this module is where a pattern is *validated*, and since ADR 0065 it is also the
  only place a slot's sort comes from — `bind_kw_typ` maps the binding keyword to it, and
  `_collect` composes with any of them by wrapping one `TSeq` per level. There is no registry
  and no declaration step left. Two static checks run over the finished pattern: `check_follow`
  walks it top-down with the inherited FOLLOW and rejects what `follow_of` cannot decide (a slot
  or an `_opt` where a stop terminal is needed, two adjacent `_rep`s), and `check_dst_sorts`
  rejects one `dst` bound by both a collect and a scalar slot. Both raise `BuildError` at
  install time, which is the point: an unparseable pattern never reaches the parser.

### Frames & activation

- **Status:** implemented
- **Purpose:** frame stack for control state (macro activation, top-level growth), the depth limit
  (spec §5), and the `RunError` context column (spec §10). A frame is identity + body + result
  register: no instruction pointer, no label table (ADR 0024–0027).
- **Interface:** push/pop on `_exec`; a loop iteration is one such activation. `chain`/`context`
  render the live `body_id` stack for an error message; activation deliberately does *not* pop on
  the error path, so the chain is still intact where `eval.ml` formats it (ADR 0032).
- **Depends on:** `types.ml`.

### Evaluator

- **Status:** implemented
- **Purpose:** post-order unit/node evaluation, lvalue/rvalue bind coercion, core
  instructions, file I/O, the top-level driver, `_exec`/`_get` (spec §6). `type_id : value -> int`
  backs the `Typeof` opcode (`_typeof <dst> <any>`, ADR 0067): a leaf id 0–6 per value form, a
  sequence recursively as `16 + <element-id>`.
- **Interface:** `eval_node`, `coerce`; frame result register carries the last non-nil value.
  `eval_node` resolves all bindings before writing any (two-phase, preserves the aliasing
  invariant); in that second phase, several collect bindings sharing one `dst` concatenate in
  pattern order into a single sequence, coerced against the first-seen slot's element sort
  (ADR 0068's strict list is one rule with two such slots). It builds an `NBuild` node once and
  memoises it — under the grammar the node was *parsed*
  with, which the node carries (ADR 0031). `_exec` on `Nil` is a no-op (ADR 0015); on a
  **string** it tokenizes and drives the text as a nested top level (ADR 0053) — the same loop,
  sharing dict, grammar and body-id counter, which is what lets an imported file's rules outlive
  the `_exec` that ran them.
- **Notes:** the driver is split in two so the error decoration runs exactly once. `drive_located`
  owns the pull loop and, on the way out, appends the line, the source and (for `RunError`)
  `Frame.context ()`, then re-raises wrapped in the module-private `Located`; an already-wrapped
  exception passes through untouched, so a nested drive is decorated by its *innermost* level. That
  is the correct level, not merely the convenient one — `Frame.context ()` reads the whole stack and
  therefore already covers every enclosing drive. `drive_frame0` is the public entry and the only
  place that unwraps `Located`, so the §10 taxonomy stays four classes wide (ADR 0057). File I/O
  translates every `Sys_error` into a `RunError` naming the path; paths resolve against the
  process's working directory.
- **Depends on:** `frame.ml`, `grammar.ml`, `build.ml`.

### Sequences

- **Status:** implemented
- **Purpose:** the one aggregate value type — an element-typed, persistent sequence, of which
  `string` is the `char` case (ADR 0036–0039).
- **Interface:** `VSeq of ttag * seq` where `seq = { len; elems : value IntMap.t }` keyed
  `0 … len-1`. Four core ops in `eval.ml` (`_len`/`_nth`/`_setnth`/`_append`) write into their
  first operand and return, like arithmetic. The representation lives entirely behind them, so
  swapping in an RRB trie later touches nothing else.
- **Depends on:** `types.ml` (the `IntMap` and the recursive `ttag`), `eval.ml` (`coerce`, for
  the per-element type check).
- **Notes:** the element tag rides on the *value*, not the slot — otherwise an empty sequence
  would be typeless and `_print` could not tell a string from a list of numbers. `_setnth`/
  `_append` return a new sequence; structure sharing makes value semantics cheap (ADR 0037).
  Only `oracle.ml` treats `TSeq TChar` specially, by decoding it to UTF-8.

### Oracle / corpus runner

- **Status:** implemented
- **Purpose:** deterministic conformance artifacts (`out.dict`, `out.trace`, optional
  `out.parse`) for the test corpus (spec §8, §9).
- **Interface:** invoked from `main.ml`'s corpus runner (`--corpus DIR [--bless]`, prepends the
  ProScript to cases carrying a `+proscript` marker) and formats `Eval.parse_log` for `out.parse`.
  The runner is a `dune test` gate; unit tests run through Alcotest.
- **Depends on:** `build.ml` (dict), `eval.ml` (print + parse logs).

## Structural data flow

1. `main.ml` reads the source file and hands the whole token stream to `eval.ml` (`lex.ml` tokenizes;
   there is no separate segmentation pass any more).
2. Top-level frame (frame 0) pulls one unit at a time from a `lex.ml` cursor: parse it with the
   grammar current at that point (`parse.ml` + `grammar.ml`), evaluate it (`eval.ml`), only then ask
   for the next boundary (ADR 0033). Every unit is reached exactly once, so nothing is cached and
   nothing re-parses (ADR 0030).
3. Meta units (`_macro`, `_rule`, …) mutate the grammar or dict as a side effect of eval
   (`build.ml`); this is visible to units parsed *after* them, never the current one.
4. `_exec` activates a macro: push a frame (parsing its body lazily, cached in the macro
   value itself), run its units, pop, propagate the frame's result register.
5. `_whilenot0`/`_whileneg` re-test their condition key and run one full activation per
   iteration — control flow never leaves the frame it started in (ADR 0024–0027).

## Boundaries & cross-cutting

- Error taxonomy (Lex/Parse/Build/Run) and where each is raised: spec §10 — not duplicated here.
  Every message carries the line **and the source name** the failing token was lexed from (ADR 0057);
  `out.error` stores only the error *class*, so the corpus can never be the net for a message-shaped
  change — unit tests are.
- I/O: `_print`, `_input` (stdin), `_read`/`_write` (whole files, ADR 0051) and the CLI's file read.
  No external services. Paths resolve against the working directory, which is why the corpus runner
  `chdir`s into each case dir around the run — that is what lets a case ship fixture files beside its
  `in.src` and write without leaking into the repo (it sweeps `*.tmp` afterwards).
