# Architecture — Protos

**Status:** current

## Overview / System context

Protos is a self-extending rewriting language: a minimal dictionary-based core, grown at
runtime through a meta layer (`_word`/`_bind`/`_pattern`/`_macro`/`_rule`) into a user-extensible
surface syntax. Interpreter #1 (this repo) is a from-scratch OCaml implementation — a CLI that
reads a `.prs` source (see `examples/proscript.prs`), tokenizes, incrementally parses and
evaluates it. No external services; state lives entirely in an in-process dict + frame stack.
The language's rules: `docs/behaviour.md`; rationale: `docs/decisions.md`. The module contract is the **Module map** below — this
document is its home, not a frozen artefact.

## Module map

| Module / path | Responsibility | Entry point |
| --- | --- | --- |
| `bin/main.ml` | CLI (`--trace`, `--parse-dump`, `--max-depth`, `--prelude PATH`, `--bare`), boots the interpreter with `Defaults.boot` before any program and runs one file; the REPL is the program `kernel/repl.prs` (ADR 0181) | `main` |
| `lib/types.ml` | Value/macro/slot/pattern/rule/grammar/node/frame ADTs, the `prim` record a native macro and an `NCore` node carry + the value-representation constructors (`seq_of_list`, `seq_of_string`/`string_of_seq`) | type defs only |
| `lib/lex.ml` | Tokenizer and nothing else (ADR 0079): the lexical-rule matcher (`matches`, with `_till` and the `BOL`/`EOL` anchors) and the chunker over the rules a caller passes (ADR 0132, 0148), `_lexskip` trivia folded into `sep` (ADR 0149), `digit+` as the one number form (`classify_chunk`), and `is_end_opener` for the two consumers that balance `_end` themselves. No delimiter list, no segmentation, no grammar access — and it cannot fail | `tokenize` |
| `lib/grammar.ml` | Persistent grammar map (nud/led, lexical rules), the rule clock (`tick`), rule install/withdraw (`install`/`remove`, `add_lex`/`remove_lex` for lexical ones), grammar values (`of_rules`, `with_rules`; ADR 0141/0146), slot precedence, token sets (`tset`: *only W* / *all but W*, ADR 0137), and `follow_of` — the one FOLLOW notion both `build.ml` and `parse.ml` read | — |
| `lib/build.ml` | What neither `parse.ml` nor `eval.ml` owns: building a macro value from raw tokens (`make_macro`), translating the one pattern value into a layer at installation (`pelems_of` for `_rule`, `lexels_of` + `check_lex` for `_lexrule`/`_lexsplit`, ADR 0136), a pattern's static shape checks (`check_follow`, `check_dst_sorts`), a slot's sort from its type id (no registry — ADR 0065, 0176), building a grammar rule value from evaluated values without installing it (`build_rule`, ADR 0152) and reading a grammar value as its rules (`rules_of_value`) | — |
| `lib/parse.ml` | Pratt parser + pattern match (side-effect-free); the sole reader of a unit (ADR 0074) **and the place its boundary is decided** (ADR 0079) | `parse_unit`, `parse_expr` |
| `lib/frame.ml` | Frame stack, each frame's namespace env (ADR 0101), depth limit, `RunError` frame-chain context | — |
| `lib/eval.ml` | Unit eval, post-order `eval_node`, bind coercion, key resolution through the namespaces, places, activation, the top-level driver; an `NCore` node and a rule with a native body resolve their operands by the prim's operand sorts and call its `run` — no op semantics of its own | — |
| `lib/native.ml` | The δ-set (ADR 0157, 0159, 0169): every op as a `prim` record — word, dict name `__NAME__`, operand sorts (value · place · raw), its pattern (one slot per operand, ADR 0177), `run` over values — one native per family with modes as operands (ADR 0175, 0178), `fix` for `_fix`, the reader natives (`__MACRO__`, `__PATTERN__`, `__WORD__`, `__SLOT__`, `__COLLECT__`, `__RULE__`, `__ACTIVATE__`, `__FIX__`), the function pair `__LAMBDA__`/`__APPLY__`, and `__bootstrap__`, the one prim the parser builds a node for | `all` |
| `lib/defaults.ml` | The dict defaults: `NIL`, `EOL`, `BOL`, `EMPTY_STRING`, `EMPTY_LIST`, `ERROR`, and one native macro per δ-op under its `__NAME__`; `boot` runs `preload`, then drives the prelude (beside the binary, `--prelude PATH`, or none under `--bare`) as its own stream; a prelude error is fatal | `boot` |
| `lib/oracle.ml` | Dict/trace/parse-dump serialization for `--trace`, `--parse-dump` and the unit tests | — |
| `kernel/prelude.prs` | The kernel layer's first file (ADR 0161, 0170, 0173): installs the reader forms with `__bootstrap__` lines (`_fix` and `_store` first, then the mode and type keys), binds every op `_name` as a native-bodied rule at `_OP_PREC`, and aliases the pre-filled constants under their plain names. Copied beside the binary by the build | — |
| `examples/proscript.prs` | **ProScript** — the bootstrap program, written for speed on core ops (operator bodies raw macros, ADR 0189): grows the surface syntax (comments as `_lexskip` trivia, strings and chars as lexical rules, `{ … }` as a scope/`local`/`;`/arith/compare/logic/conditionals/`switch`/list-literal/`for`/`until`/functions, lambdas and calls, lexical `rule` forms, rulesets) from the core, layered by capture dependency (ADR 0007), plus its token groups. Not part of the interpreter — a program loads it itself (ADR 0058). Documented in `docs/product/reference/4-proscript.md` | — |
| `examples/proscript-demo.prs` | A small ProScript for the tutorial `docs/product/tutorials/proscript.md`: the same idea written for reading, every rule after `rule` written with the rules before it (ADR 0185). No program loads it but its test | — |
| `kernel/numbers.prs` | The number literals beyond `digit+` (floats, exponents, hex, binary, `_` separators) as one `_lexrule` written in `regex … end`, `_number` reading a text by that rule, and `toint`/`tofloat` over `_number`; imported by ProScript (ADR 0123, 0140) | — |
| `kernel/regex.prs` | Regex notation for patterns, `regex … end` (ADR 0140): core instructions only, loaded by ProScript after `ebnf.prs` | — |
| `kernel/test.prs` | The test framework, a coreutils module: `_test`, `_expect`, `_expect_error`, `_report`, `_output` over the `_SINK` key (ADR 0195), the `<<<TEXT>>>` literal (ADR 0183) | — |
| `test/protos/` | The acceptance tests: one Protos file per layer, each its own process; fixtures in `fixtures/` | run via `dune test` |
| `test/unit/` | The Alcotest unit suite, one module per suite | run via `dune test` |

Two globals live outside `types.ml` where §12 leaves no home (ADR 0006): the dict `mem` and the
body-id counter in `build.ml`, the grammar `current` in
`grammar.ml`, the frame stack in `frame.ml`, and the `_print`/parse-dump logs in `eval.ml`. A
slot's sort lives entirely in the pattern that binds it (ADR 0065), so there is nothing to track
outside the dict. A stream driven by `_eval TEXT NAME` is named after NAME, which its tokens
carry as their source.

## Subsystems

### Tokenizer

- **Status:** implemented
- **Purpose:** turn the whole source into tokens, once — nothing else. Where a unit ends is the
  parser's question (ADR 0079).
- **Interface:** `tokenize ?src ?line ?rules` over a whole string; `rules` (youngest first)
  defaults to none, which chunks at whitespace only. Callers pass `!Grammar.current.lex`, so the
  tokenizer reads the lexical rules without depending on the grammar. `matches` is the matcher
  itself, which `_parse` also uses; `~bol` tells it whether the text starts a line, for the `BOL` anchor.
  `is_end_opener` is the one thing left that other modules ask it: the two consumers
  that balance `_end` themselves (`capture_build`, `parse_pattern_block`) need to know which heads
  open one.
- **Depends on:** `types.ml` only (pure).
- **Notes:** chunking splits on whitespace, and a newline arrives as its own `TNL` kind, so no chunk
  can ever spell one. That is what makes `EOL` (ADR 0081) a collision-free terminal *by
  construction* rather than by convention — unless a rule names a newline in a `_chars` (ADR
  0130); a newline inside a `raw` then advances the line of the tokens after it. At each token
  start a `_lexskip` (trivia) match is tried first, the longest, the youngest on a tie, and no claim cuts it
  (ADR 0149): its text goes into the separator buffer, so it lands in the next token's `sep`, emits no
  `TNL` (a newline inside a trivia match does not end the unit, though the line counter advances) and an
  unterminated one does not match at all. Otherwise the candidates are the default run (non-whitespace up to the first position a claiming
  rule owns) and every rule matching there; the longest match wins, the youngest breaks a tie, the
  default run is the oldest. A trivia start position also ends a default run. A claiming rule (`_lexsplit`) owns every position it matches against
  older rules, memoised per (rule, position). Each rule carries the first-char set of its pattern,
  so a rule that cannot start at the current char is skipped before any matching. The matcher is a position-set simulation without
  backtracking: per end position the first path wins (`_opt` takes, `_rep` is greedy, `_alt`
  prefers its first branch), and captures ride along as an assoc list. The source is decoded as
  UTF-8 to match, while `raw`/`sep` stay byte-exact. A token cut by a rule with an action carries
  that rule and its captures in `hit`, for the parser. `classify_chunk` makes a chunk
  `TNum (Int _)` only when it is `digit+` and fits an int; anything else is a word, and
  lexical-rule actions make values of them at parse time (see **Parser**). The tokenizer is **total**: `LexError` stays in the §10 taxonomy with no raise site.
  A token is `{ k : tkind; sep; raw; line; src; hit }` (ADR 0043): its exact source text plus the
  whitespace and trivia run immediately preceding it, so Σ (`sep ^ raw`) reconstructs the source — `raw` is
  not redundant for a number (`1.50` and `1.5` are one `Flt`). That is what lets `_cap`, a `_bindin`
  slice and `rechunk_rest` re-read a span as text — and it lives *on the token*, not as an offset, because a token slice outlives
  its source string (REPL per-input tokenisation, lazy macro-body parse). `Parse.peek` returns
  `tkind option`; anything needing a span indexes the array directly. `line` (1-based) and `src` (ADR 0057) ride along for the same reason: `Lex.tokenize ~src` stamps
  every token, so an error in a lazily-parsed body still names the line and file it was
  *written* in rather than the ones that activated it.

### Unit boundary

- **Status:** implemented
- **Purpose:** decide where one unit ends and the next begins — in the parser, from the grammar,
  with no set of delimiter tokens anywhere (ADR 0079).
- **Interface:** `Parse.parse_unit g toks pos` returns the node and the position after it; it is the
  single entry for every frame, called through `Eval.next_unit` on the frame's cursor — frame 0 and a
  block body are literally one code path (ADR 0085/0108). Where a block *ends* is not a unit
  question: `body_slice` finds it by token balance (see **Parser**).
- **Depends on:** `grammar.ml` (precedence is what actually decides the boundary).
- **Notes:** a unit is a **maximal Pratt parse**. It ends where `led_loop` can fold no further, not
  at a token. A newline is skipped wherever something is still open and stops where nothing is; when
  something *is* open, three claimants decide in order — continuation, the terminal an enclosing
  pattern awaits, an installed EOL led rule (ADR 0083) — and a newline none of them can use is left
  in place. Two `pstate` fields carry this: `pending` (the anchor stack of the slots being parsed) and
  `body_floor` (how deep `pending` was when this unit began, which is what separates "an enclosing
  rule awaits a terminal" from "something is open above me", ADR 0085; only a `closed` anchor holds
  the unit open). No rule is a statement (ADR 0150): a leftover token after a completed parse is a
  trailing-token `ParseError`, at top level and in a body alike. A slot-led `_rep` that a terminal
  must follow runs across a line end (ADR 0147).

### Grammar

- **Status:** implemented
- **Purpose:** persistent, versioned nud/led rule map; `_activate` installs a rule value as a new
  version effective from the next unit (spec §2, §3.1).
- **Interface:** `install`/`remove` (`_activate`/`_deactivate`, ADR 0152), each taking a fresh version from
  the one clock `tick`;
  `find_nud`/`find_led` return a head's **active group**. Macro values capture a grammar snapshot
  at definition time (closure-over-grammar semantics).
  A grammar keeps two maps per role: `nud`/`led` hold every rule ever installed per head, youngest
  first, and `nud_act`/`led_act` cache each head's active group (`active`: walking from the
  youngest, a rule stays unless a younger active rule has its shape or `conflicts` with it). The
  cache changes only for the one head `install`/`remove` touches, never on lookup. An install
  updates the previous group (`active_after_add`) when the new rule shadows nothing or only rules
  of its own shape, and walks the head's history otherwise; removing an inactive rule keeps the
  group. A removal of an active rule recomputes it, which is what brings older rules back. A rule's `rv` is the clock value taken when `_rule` built it, unique per rule and
  therefore its identity: installing keeps it, so a withdrawn rule can be activated again.
- **Depends on:** `types.ml`.
- **Notes:** two pure functions here are shared vocabulary rather than grammar state, and they
  live in this module because `build.ml` and `parse.ml` both depend on it and neither depends on
  the other (§12). `slot_prec` answers *how far a slot parses* between the two sentinels
  `loosest` (−1, below every installable precedence) and `tightest` (`max_int`, above all of
  them — exactly one nud atom, ADR 0069). `follow_of ~outer` answers *which terminals may follow a
  position in a pattern* — a set (ADR 0127): `build.ml` validates a pattern against it at install
  time and `parse.ml` gates on it at match time, so the two can never disagree about where an
  `_opt`, `_alt` or `_rep` ends. `slot_anchor` answers *which terminals end a slot* (ADR 0126): an
  `anchor` is a terminal set plus `closed` (one of them must follow, so a newline stays inside the
  unit); `shared_anchor` is the same answer for a slot a rule group shares. `reopen_prec` gives the
  precedence a slot falls back to when its optional anchor is absent (ADR 0187).
  Rules sharing a head form a group (ADR 0093). `conflicts` decides whether two rules of one head
  and role can never be told apart: it walks their patterns in lockstep (behind a led rule's lead
  slot, which is parsed before the rule is known), shares parser-equal elements, and where they
  differ requires one token to decide — distinct terminals, at most one pattern end, at most one
  slot-led rest. They conflict on two slot-led rests; an `_opt`/`_rep`/`_alt` where they differ; one
  terminal beginning two different elements; a shared slot with a different slot precedence in
  each rule, or a shared body slot where they diverge; a shared `_opt`/`_rep` (other than a
  terminal-led `_opt`) with a different FOLLOW.
  A shared `_bindin` slot conflicts unless both rules name the same grammar (physically) and the
  slot's FOLLOW.
  `partition`/`branch_of` are the classification the parser's lockstep walk uses too.
  **Lexical rules** live beside the head maps (`lex`, youngest first, ADR 0129): `lexrule`
  records (`lpat`, `action`, `lkind` — `Chunk`, `Split` or `Skip` —, `lv`) with an identity from the same clock,
  like a rule's `rv`. A rule value is `Syntax` or `Lexical`, so `_activate`/`_deactivate` take either.
  **Grammar values** (ADR 0141/0146): `of_rules` builds the grammar a rule value or a list of them forms
  — a fresh version, active groups computed as if those rules alone were installed, the youngest
  (highest `rv`/`lv`) shadowing — and `with_rules` adds a slot's own rule(s) to one.

### Parser

- **Status:** implemented
- **Purpose:** Pratt expression parsing + side-effect-free pattern match producing a parse
  tree (spec §4); a match yields a variable-arity `binding list` per rule (`BVal`/`BNil`/
  `BCollect`) to carry `_opt`/`_rep` results (`docs/behaviour/parsing.md`, Patterns).
- **Interface:** `parse_unit` is the driver-facing entry (see **Unit boundary** above); `parse_expr`
  is the same parse over a token array that is already exactly one unit, which is what the unit
  tests and `--parse-dump` use. There is no per-unit dispatch: every unit, core-op and meta alike,
  is one Pratt parse over `parse(minPrec)` (ADR 0074).
  **The parser knows one word, `__bootstrap__ K N`** (ADR 0173): K one raw token, N one nud atom,
  built as an `NCore` over the `__bootstrap__` prim. Every other reader form — `_macro`, the pattern
  blocks, `_word`, the slot words, `_collect`, `_rule`, `_activate`, `_fix` — is a nud rule the prelude
  installs through it, with a native body whose own pattern (`prim.pat`, one slot per operand, a raw
  atom each by default, ADR 0177) is the rule's pattern. `nud` keeps one diagnostic arm beside it: a
  stray `_end` in operand position, which builds nothing. A `ParseError` raised inside a
  native-bodied rule is prefixed with that rule's head once, so a reader's errors still name it.
  `_macro`'s body slot holds its token slice as `NBuild` (`docs/behaviour/machine.md`, Macros; ADR 0010) — built once
  and memoised on first `eval_node` reach, not at parse time. An `_binddefer` slot reuses exactly
  that: `walk` parses it normally, then holds the consumed token slice as the body of an
  `NBuild` (`docs/behaviour/parsing.md`, Deferred slots; ADR 0019), so deferral costs no new value type and no evaluator change.
  A `_bindbody` slot is the third of the same family and the one that is *not* a precedence
  question: `body_slice` scans a token balance — the terminal before the slot raises the depth, the
  one behind it lowers it, that one at depth 0 ends the slot; with `_end` as the stop terminal every
  `Lex.is_end_opener` word raises it — without parsing, then holds it the same
  way (ADR 0110, 0177). Its units parse later, when the block runs. `_bindin G X` is the same slot with a
  grammar (`Body (Some g)`, ADR 0141/0146): the extent is still the host token balance, but the slice is
  re-chunked under G's lexical rules alone (`rechunk`, from `sep ^ raw`, keeping lines) and read under G
  plus the rule(s) holding the slot — no host rule applies inside, and the sub-language nests in itself.
  `_collect` on a body or `_bindin` slot parses the contents at outer-parse time as expressions in
  sequence (`parse_seq`) and binds the list of their values. A slot splits along two
  axes (ADR 0164): `slot.sort : slotsort` (`Sort of ttag | Raw`, `Raw` skipping the coercion) is
  what the value binds as, `slot.mode : bindmode` (`Plain | Defer | Body of grammar option`) its
  extent — one field each because the cases on each axis are mutually exclusive. A core operand may itself be an inline
  `_macro … _end` — the loop ops' body form — an ordinary `NBuild` like any other (ADR 0071).
  Core instructions **are** expressions (ADR 0071): each is a prelude rule at `_OP_PREC`
  reading its fixed arity of operands — exactly one nud atom each (ADR 0075)
  — so they nest freely while a surface led operator in operand position needs `( )`.
  `test/protos/kernel.prs` pins both halves.
  The slot words read their name as a raw token (`_cap … _notword`, never parsed, so no rule
  shadows a slot name; `_bind _get X` the alternative) and build the slot at eval over `__SLOT__`.
  The pattern blocks read their elements as one atom each over `__PATTERN__` (ADR 0077); each
  element's *value* decides the layer-neutral `pel` in `native.ml` — a string becomes `EStr`, an `NT`
  becomes `ESlot`, a `Pat` splices in (so a named pattern fragment composes into the enclosing one).
  `_chars`/`_notchars`/`_notword`/`_cap` build `pel`s the same way (`_till` too, lexical only). The one pattern value (ADR
  0136) becomes `pelem`s only at `_rule` (`Build.pelems_of`), which is where the syntactic checks
  run. `PNotword` matches one token outside its set; `PCap` binds `span_text` of the tokens its
  sub-pattern matched (ADR 0138). Strings and chars are lexical rules, not
  pattern elements (ADR 0143/0144): the lexer cuts the literal and the rule's action returns its text.
  **Lexical-rule actions** (ADR 0133): a `TWord` in nud position with no nud group of its own
  whose token carries a `hit` hands rule, captures and text to `literal_hook` (`literal_or_key`),
  which `eval.ml` sets — the parser does not activate macros itself. The hook's result becomes an
  `NLit`; the word's own text back (or `Nil`) declines, leaving an `NKey`. The check is by text
  because a multi-unit body cannot yield `Nil` (ADR 0073).
- **Depends on:** `lex.ml`, `grammar.ml`.
- **Notes:** the match walk carries two pieces of context a pattern cannot see from inside
  itself. `~outer` is the FOLLOW inherited from the enclosing `_opt`/`_rep`, and `rep_pos`
  (`Outside | Separated | Adjacent`) says whether the walk is a repetition body and whether its
  iterations are terminal-separated — which decides both the collect binding shape and a
  body-final slot's precedence (ADR 0069). Beyond one rule's pattern there is `pstate.pending`,
  a stack of the anchor of every slot currently being parsed: a rule parsed *inside* another
  rule's slot has no other way to see the enclosing terminals, which is what an `_opt` at the end
  of a nested pattern gates on (ADR 0066) and what stops a led fold (ADR 0126). Only the innermost
  entry stops folds; a slot without an anchor of its own pushes nothing and so inherits it.
  Pushed and popped in the `PSlot` branch around the recursive `parse`, including on the
  exception path. A slot parsed at `loosest` for an optional anchor (a terminal-led `_opt`, a
  divergence with an ending branch) that finds none of its terminals next is parsed again from its
  start at `Grammar.reopen_prec` (ADR 0187), so `run K = 7` beside `run A mxmax B` assigns. `walk_alt` picks an `_alt` branch LL(1) — terminal lead, else the slot-led
  branch under `slot_gate`, else the empty branch — and binds the other branches' slots absent; an
  absent binding never overwrites a present one of the same `dst`. A `_rep` body nests: an inner
  `_rep` contributes one sequence per outer iteration (`NSeq`).
  **Choosing a rule from a group** (ADR 0093): `apply_nud`/`apply_led` hand the head's active
  group to `lockstep`, which walks the candidates' remaining patterns together. While their next
  element is the same for the parser (`Grammar.partition` yields one part), `step` parses it once
  — erasing slot types, since no candidate may judge a shared operand — and the bindings are
  later re-judged against the chosen rule (`reslot`). A shared slot takes its anchor from the whole
  group (`Grammar.shared_anchor`). Where the candidates diverge, `diverge` lets one token select
  the part: a terminal first (seen across a newline, except the newline terminal itself), then
  the slot-led rest under `slot_gate` — the same negative test a slot-led `_opt` uses — then the
  pattern end. One candidate left continues with its own `walk`. A led group folds by its highest
  precedence (`group_prec`); if the chosen rule's own precedence does not exceed the context's,
  the veto raises a `ParseError` rather than re-parsing.
  **Dispatch groups** (ADR 0176): candidates that reach the pattern end together are parser-equal
  and differ only in slot sorts. Each re-slots the shared bindings; one whose static guard rejects a
  literal operand drops out (the first one's error stands when none is left). Two or more left
  become one `NDispatch` node, youngest first; the evaluator evaluates the shared operands once and
  binds the first candidate whose sorts accept every value. `Grammar.covers`/`shadows` decide which
  same-shape rules stay in the active group at all.

### Meta value building (`build.ml`)

- **Status:** implemented
- **Purpose:** the meta layer's units — `_macro`, `_pattern`/`_opt`/`_rep`/`_alt`, the `_bind*`
  family, `_rule`/`_ruleright` — parse and evaluate like any other expression through
  `parse.ml`/`eval.ml` (ADR 0074/0077). `build.ml` holds what neither of those two owns: the one value form whose construction
  still needs raw tokens (`Macro`, via `make_macro`), the pattern's static shape checks shared by
  more than one caller, the sole source of a slot's sort, and building a grammar rule from
  already-evaluated values.
- **Interface:** `make_macro` builds a macro from the bare body token array an `NBuild` holds —
  `Parse.capture_build` drops the `_macro … _end` wrapper where it reads it, a deferred or body
  slot holds its slice as is. An activation runs on that array, uncopied. `build_rule ~right ~prec pattern_val
  macro_val` derives a rule's `(role, head)` from the pattern's first elements — a head terminal is required
  (ADR 0094) — takes its identity from the clock and returns the rule; it installs nothing (ADR 0152), `_activate` does. The rule holds a private copy of the macro
  (same id, own cache) whose `cap` is extended by the rule itself, so the body sees its own rule
  (ADR 0113) — the one place a macro's `cap` is written after construction. Its two operands
  arrive already evaluated and `coerce`d by `Eval.eval_core`'s Rule/Ruleright arm, so a sort
  mismatch is a `RunError` raised there, not here. `bind_kws` maps the words that fix a mode to
  their `(slotsort, bindmode)` pair (`_bind`, `_binddefer`, `_bindbody`, `_bindraw` is sort `Raw`; `_bindin` is a `Body` slot with a grammar;
  every other sort is `_bindtype <id>`, resolved by `Types.tag_of_id`, ADR 0176),
  `bind_kw_of` names a pair back for errors and dumps (a typed slot as `_bindtype <id>`), and `mk_slot` builds the slot. `_collect` is not a
  keyword but the core op `Collect` on a slot value (`Eval`): it marks the slot collecting, wraps
  one `TSeq` per further level, and turns a body slot into a raw collecting one — so one path
  builds every slot, literal or evaluated. `check_body_slots` is the guard that
  keeps `_bindbody`/`_bindin` honest: its extent is the terminal behind it, so that terminal must exist, it
  cannot be the lead slot of a led rule, and inside `_opt`/`_rep`/`_alt` there is no fixed one at all.
  `rules_of_value` reads a grammar value as a rule list. `set_mem` is the single funnel for every dict write.
- **Depends on:** `types.ml`, `grammar.ml` (for `follow_of`).
- **Notes:** this module is where a pattern is *validated*, and the only place a slot's sort comes
  from (ADR 0065). Two
  static checks run over the finished pattern (built by `eval.ml`'s Pattern/Opt/Rep/Alt arms
  from already-evaluated elements, ADR 0077): `check_follow` walks it top-down with the inherited
  FOLLOW and rejects what `follow_of` cannot decide (a slot or an `_opt` where a stop terminal is
  needed, a slot-led `_rep` behind a `_rep`, clashing or slot-led `_alt` branches), and `check_dst_sorts` rejects one `dst` bound by both a collect
  and a scalar slot. Both raise `BuildError` at install time, which is the point: an unparseable
  pattern never reaches the parser.

### Frames & activation

- **Status:** implemented
- **Purpose:** frame stack for macro activation and top-level growth, the namespaces each
  activation sees, the depth limit (spec §5), and the `RunError` context column (spec §10). A frame
  is identity + body + `env` + result register: no instruction pointer, no label table
  (ADR 0024–0027).
- **Interface:** push/pop around every activation; a loop iteration is one. `env ()` is the top
  frame's namespace list, innermost first (`[]` at frame 0); `find_cell` returns the innermost
  binding of a key (read and written in place), `find_ns` the namespace holding it,
  `ns_make`/`ns_set`/`ns_remove` build and edit one; `innermost_scope` the innermost `Scope`, skipping `Act`. `chain`/`context` render
  the live `body_id` stack for an error message; activation deliberately does *not* pop on the
  error path, so the chain is still intact where `eval.ml` formats it (ADR 0032).
- **Depends on:** `types.ml`.
- **Notes:** a namespace is `{ kind : Act | Scope; vars }` (ADR 0101), `vars` a short list of
  mutable cells compared by string equality — no hashing, since the env is walked on every key
  access and a namespace holds a handful of keys. A `Scope` also records the rules activated while
  it is the innermost scope (`rules`); closing it, normally or by an error unwinding through it,
  withdraws those still installed (ADR 0163). With no scope open an activation is global.
  `Eval.activate` builds a
  frame's `env`: a rule body gets a fresh `Act` table of its slots in front of its `site` if it has one, else the caller's env; a lambda applied by `_apply` a fresh `Act` table of its parameters in front of its captured env, which keeps those namespaces alive (ADR 0197); a
  macro run by `_exec` or a loop gets its `site` if it has one and the caller's env otherwise, and
  a `scoped` macro (`_scope`, ADR 0105) gets one more fresh `Scope` on top. A string driven by
  `_eval` is a nested frame 0 with `env = []`.
  A frame's `body` is a **unit cursor** (`btoks`, `pos`) plus where its grammar comes from (`gsrc`,
  ADR 0112): frame 0 is `Live` and reads `Grammar.current`; a macro frame is `Own`, starting at the
  macro's `cap` and tracking its net delta (`added`/`removed` rvs). `propagate` applies every
  `_activate`/`_deactivate` of a syntax rule to the running frame at once and records it in that
  frame's `pending` list for the frames below (ADR 0204); a suspended frame cannot parse, so it
  needs the change only when it runs again. `pop` hands the popped frame's `pending` to the frame
  below — an unwinding pop too — into both its own `pending` and, for an `Own` frame, its `todo`;
  `Eval.next_unit` applies `todo` (`catch_up`) before the frame's next parse. A withdrawal cancels
  a pending install of the same rule, so a rule installed and withdrawn while a caller waits —
  every scoped rule, every inner `define` — never reaches the caller, whose delta stays empty and
  whose body cache stays in use. This is what lets a body see its own changes and its callees',
  and why a removal also reaches the callers.

### Evaluator

- **Status:** implemented
- **Purpose:** post-order unit/node evaluation, lvalue/rvalue bind coercion, activation and the
  top-level driver (spec §6); the ops themselves are `native.ml`'s. `type_id : value -> int`
  backs `_typeof` (ADR 0067): a leaf id 0–10 per value form (9 a native macro, 10 a lambda, `Lam`), a sequence
  recursively as `16 + <element-id>`; `Types.tag_id`/`tag_of_id` are the same space over slot tags.
- **Native macros** (ADR 0157, 0169): an `NCore` node and a rule whose body is a `Native` share one
  calling convention — operands resolved by the prim's operand sorts, then `run`. Such a rule binds
  its slots like any rule, coerces each slot value once more by the prim's operand sort and runs
  the prim on them in order of first `dst`, with no frame and no namespace. A native anywhere else
  (`_exec`, a macro slot, a lexical action) is a RunError.
- **Interface:** `eval_node`, `coerce`; `emit` is where a `_print` goes — by default the `printed`
  log the trace reads, while a plain run and the REPL stream to stdout instead. A frame's result register carries the value of the last unit
  that *has* one — a nil unit leaves it alone, in a macro frame exactly as at frame 0
  (ADR 0073/0087).
  **Key resolution** (ADR 0101): `lookup`/`store`/`del` — and through them `deref1` and every core
  op with a target — ask `Frame.find_cell` (`del`: `find_ns`) first and fall back to the dict via `Build.set_mem`/
  `del_mem`, so a write lands in the namespace already holding the key, else in the dict.
  `declare_local` (`_local`) writes into `Frame.innermost_scope`, or the dict with none open. A
  macro bound through a macro/defer/body slot gets `site = Frame.env ()` in the coerce phase unless
  it has one already; `unsite` strips it on `_store`, `_local` and `_rule` (ADR 0104). A site or the
  `scoped` flag copies the macro record and shares its `cache` (position → unit), so such a copy
  never re-parses; only a rule's self-seeing copy gets its own. `run` pulls units through
  `next_unit`, which parses under the cursor's grammar and uses the cache only while the frame's
  delta is empty (ADR 0112) — units after a grammar change parse fresh on every activation.
  **Compiled units** (ADR 0207): a cache entry carries the unit compiled to a closure at its first
  run (`next_code`, `compile`), which takes the per-node decisions — plain slots, operand sorts,
  arity, a key's `Place` — once; units outside the cache (frame 0, a non-empty delta) and rare node
  shapes run through `eval_unit` as parsed. Keys still resolve by name through `find_cell`.
  **Frameless bodies** (ADR 0206): a rule or lambda whose unscoped body macro has exactly one unit
  (its `shape`) runs that unit through `inline_body` in the caller's frame, its slot namespace in
  front of the site or the caller's env, counted against the depth limit like a push; the
  frame chain of a RunError shows no entry for it.
  **Places** (ADR 0128): a key value is `Place { key; path }`, a bare identifier the empty path.
  `read_place` derefs the key and indexes along the path — what `coerce` does for every non-place
  sort; `store_place` writes an empty path like `store` and carries a non-empty one down
  functionally, writing the new outer sequence back to the key (ADR 0078's write-back along the
  path). `_nth` on a place extends it without reading. A scope or activation closing on a place
  with a path into its own namespace reads it through first.
  `eval_node` reads all bindings before writing any (evaluate, coerce, store — a place reads
  through before any sibling store, so the aliasing invariant holds for place operands too); in the coerce phase, several collect bindings sharing one `dst` concatenate in
  pattern order into a single sequence, coerced against the first-seen slot's element sort
  (ADR 0068's strict list is one rule with two such slots); the slots then go into the
  activation's fresh `Act` table, never the dict. It builds an `NBuild` node once and
  memoises it — under the grammar the node was *parsed*
  with, which the node carries (ADR 0031). `_exec` on `Nil` is a no-op (ADR 0015), on anything but a macro a RunError. `_eval TEXT NAME`
  tokenizes and drives the text as a nested top level (ADR 0053, 0158) — the same loop, sharing
  dict, grammar and body-id counter, which is what lets an imported file's rules outlive the
  `_eval` that ran them.
  `_rule`/`_ruleright`/`_lexrule`/`_lexsplit`/`_lexskip` only build a rule value; `_activate` installs one
  or a list (all checked before any installs; an active rule is a RunError) and propagates a syntax rule to
  the running frame (the frames below get it on resume), while a lexical rule does not propagate: lexical rules steer no parse, so body caches
  stay valid (ADR 0122). `_deactivate` withdraws them. An action runs
  through the rule-activation machinery (`run_lex_action`), one binding per capture. `_match L S` (a
  lexical rule) runs `Lex.matches` over the whole text and the action on a full match, and raises a
  `ParseError` without one; `_parse G S` (a syntax rule or a list) builds the grammar (`Grammar.of_rules`), chunks S under its
  lexical rules, parses it under exactly that grammar (`Parse.parse_text`) and yields the list of the
  evaluated units; a parse failure raises (ADR 0142, 0168). **Re-chunking** (ADR 0118):
  frame 0's driver remembers the `lex` list its unread tokens were chunked under and compares it
  physically after every unit; on a change `rechunk_rest` re-tokenizes `Σ sep ^ raw` of the unread
  rest, keeping lines. An outer stream makes the same check once the unit that `_eval`'d an inner
  stream returns, so every stream on the stack is covered without walking it. Action results
  are memoised per `(lv, text)` in `literal_memo`, cleared by `reset`.
- **Notes:** errors leave as throws (ADR 0154, 0166). A kernel error (`RunError`, `ParseError`,
  `BuildError`, `LexError`) is converted to `Thrown (ERROR, [KIND, MESSAGE, WHERE])` by
  `thrown_of_kernel_error` where it is caught while the stack is still intact, so WHERE names frame
  0's current unit and, for a `RunError`, the `Frame.context ()` chain. Every activation and every
  driven stream pops its frame on a `Thrown` and re-raises it; `_catch` and a `_catching` macro
  match it by `tag_equal`. `drive_frame0` is the public entry and the fallback printer: a throw that
  reaches it leaves as one of the four §10 classes (`uncaught_error`), so callers see only those
  (ADR 0057). File I/O
  translates every `Sys_error` into a `RunError` naming the path; paths resolve against the
  process's working directory.
- **Depends on:** `frame.ml`, `grammar.ml`, `build.ml`.

### Sequences

- **Status:** implemented
- **Purpose:** the one aggregate value type — an element-typed, persistent sequence, of which
  `string` is the `char` case (ADR 0036–0039).
- **Interface:** `VSeq of ttag * seq` where `seq = { len; elems : value IntMap.t }` keyed
  `0 … len-1`. Three prims in `native.ml` (`_len`/`_nth`/`_append`) read or build over it; they
  are calculators that compute and return without touching an operand (ADR 0072/0078). `_nth` on
  a key yields the element's place, so `_store` writes one element through `store_place` (ADR
  0171). The representation lives behind these and `eval.ml`'s place reader and writer, so
  swapping in an RRB trie later touches nothing else.
- **Depends on:** `types.ml` (the `IntMap` and the recursive `ttag`), `eval.ml` (`coerce`, for
  the per-element type check).
- **Notes:** the element tag rides on the *value*, not the slot — otherwise an empty sequence
  would be typeless and `_print` could not tell a string from a list of numbers. An element write
  and `_append` both build a new sequence (structure sharing makes value semantics cheap, ADR
  0037); only the write stores it back under the place's key, `_append` just yields it.
  Only `oracle.ml` treats `TSeq TChar` specially, by decoding it to UTF-8.

### Oracle

- **Status:** implemented
- **Purpose:** deterministic dumps of the dict, the printed trace and the parse log (spec §8).
- **Interface:** `main.ml`'s `--trace` and `--parse-dump`, and the unit tests; formats `Eval.parse_log`
  for the parse dump. Acceptance tests check themselves in Protos (`test/protos/`, ADR 0183).
- **Depends on:** `build.ml` (dict), `eval.ml` (print + parse logs).

## Structural data flow

1. `main.ml` reads the source file and hands the whole token stream to `eval.ml` (`lex.ml` tokenizes,
   and that is all it does — there is no segmentation pass at any point).
2. Top-level frame (frame 0) walks the stream by position: `Parse.parse_unit` reads one unit with the
   grammar current at that point (`parse.ml` + `grammar.ml`) and returns where it ended, `eval.ml`
   evaluates it, and only then is the next unit parsed (ADR 0033). The boundary is therefore found by
   the same grammar that will parse the next unit — a `_rule` in unit *i* is visible to unit *i+1*'s
   boundary, not just to its body. Every unit is reached exactly once, so nothing is cached and
   nothing re-parses (ADR 0030).
3. Meta units (`_macro`, `_store`, `_activate`, …) mutate the grammar or dict as a side effect of eval
   (`build.ml`); this is visible to units parsed *after* them, never the current one.
4. `_exec` or a rule reduction activates a macro: push a frame with its namespace env and a cursor
   starting at the macro's `cap`, parse and run its units one at a time exactly like frame 0
   (cached per position while the frame has made no grammar change), pop, propagate the frame's
   result register.
5. `_while` re-tests its condition key and runs one full activation per iteration; `_if` runs one
   activation for the chosen branch — control flow never leaves the frame it started in
   (ADR 0024–0027, 0155).

## Boundaries & cross-cutting

- Error taxonomy (Lex/Parse/Build/Run) and where each is raised: spec §10 — not duplicated here.
  **`LexError` has no raise site** (ADR 0079, T-012): the tokenizer is total. The class stays
  in the taxonomy rather than being deleted, so a future lexical failure has a home.
  Every message carries the line **and the source name** the failing token was lexed from (ADR 0057);
  A Protos test catches an error as `[KIND, MESSAGE, WHERE]` and pins its kind, its message where it matters.
- I/O: `_print`, `_input` (stdin), `_read`/`_write` (whole files, ADR 0051) and the CLI's file read.
  No external services. A relative path resolves against the running file's directory (ADR 0099).
