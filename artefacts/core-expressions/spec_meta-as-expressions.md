# Spec — The meta layer becomes the expression layer

Date: 2026-08-20 · Status: implemented · Tickets: `T-026`, `T-007`

Feature spec for `dynamic-workflow` — the *Pflichtenheft*, written by `spec-design`.
**A throwaway artifact:** its durable truth graduates at the docs step — semantics →
`docs/konzept.md`, structure → `docs/architecture.md`, decisions → `docs/decisions.md`.

## Goal / problem

The interpreter has **two readers for one token stream**. `Parse` runs the Pratt parser;
`Build` keeps its own cursor (`bpeek`/`badv`/`read_name`/`expect`/`read_int`) that reads meta
units and does not know the grammar. The duplication costs language substance, not just code:

- A `_rule`'s macro operand cannot be written `{ … }`, because `{ }` is a grammar rule. Hence the
  named intermediates in [brainfck.prs:11](../../examples/brainfck.prs#L11) — four lines of
  ceremony per rule for no meaning.
- A `_pattern` body cannot contain `" foo "` for the same reason — that is `T-007`, and it is why
  `PTerm` still exists at all (ADR 0056).
- Unit dispatch must *guess* before parsing: `has_meta_block` scans for `_macro`/`_pattern`, and
  `is_assign_bootstrap` asks the grammar whether `=` is installed yet. Both warts exist only
  because two readers share a stream.

This spec removes the second reader instead of repairing it. It implements ADR 0074.

## Scope

- **In:** `_rule`/`_ruleright`, `_macro`, `_pattern`, `_opt`, `_rep`, `_quote`, `_collect` and the
  `_bind*` family become nuds in the Pratt parser. `UMeta`, `eval_build`, `is_meta_head`,
  `has_meta_block`, `is_assign_bootstrap` and the bootstrap `KEY = <meta-block>` form are deleted.
  A pattern body becomes a sequence of element **expressions**, which is what solves `T-007`.
  `examples/brainfck.prs` is rewritten to inline rules as the acceptance signal.
- **Out:** the write-back (`T-027`) and the prelude rewrite (`T-028`) — they are the next spec, and
  `examples/proscript2.prs` is *their* target, not this one's. Segmentation (`T-001`/`T-002`):
  `lex.ml` is not touched, `is_block_opener`/`skip_block`/`consume_to_eol` survive unchanged.
  Live-parsed macro bodies (`T-004`): the `cap` freeze and the body cache stay as they are — this
  spec makes inline and named identical, which makes `T-004` cheaper, not solved.
  `T-023` (a `_rep`/`_opt`-led rule has no head terminal) stays rejected exactly as today.

## Approach

Three observations shape the design; each removes work a naive port would have done.

**1. A `_bind*` element is a literal, not a computation.** Its sort comes from the keyword
(ADR 0065) and its name from the next token — both known at parse time. So `_bind X` parses to
`NLit (NT slot)`: no opcode, no eval arm, nothing at runtime. `_collect` nests around it and stays
literal. Roughly half of the meta layer therefore needs no evaluator at all.

**2. `Parse.capture_build` already does the right thing** for `_macro`/`_pattern` — capture the
`… _end` slice, build once at first eval, memoise (ADR 0010/0031). It is missing only
`_opt`/`_rep`/`_quote`, which `Lex.is_end_opener` already balances. That lets the switch happen in
**two green steps** instead of one leap: first the *unit* gets a single reader (pattern bodies
still captured as a slice), then the *pattern body* becomes expressions too.

**3. Nothing needs a new node type.** `NCore of opcode * node list` carries a node list, which
serves variable arity as well as fixed. Every operand reads at `Grammar.tightest` — the third
construct ADR 0075 named, using the constant it already installed.

| Construct | Node | Value built |
| --- | --- | --- |
| `_word foo` | `NLit` (string) | parse time (unchanged) |
| `_bind*` / `_collect …` | `NLit (NT slot)` | parse time |
| `_macro … _end` | `NBuild` | first eval, memoised |
| `_pattern`/`_opt`/`_rep`/`_quote` | `NCore (Pattern/Opt/Rep/Quote, elems)` | eval → `Pat` |
| `_rule` / `_ruleright` | `NCore (Rule/Ruleright, [prec; pattern; macro])` | eval → install, yields `Nil` |

Two consequences fall out rather than being built. The **P4 sugar** (`_rule 95 _quote … _end`)
stops being a special case in `install_rule`: a bare `_opt`/`_rep`/`_quote` is simply an expression
yielding a one-element pattern. And a pattern element that evaluates to a `Pat` **splices** —
named pattern fragments become composable. That is kept and documented, not forbidden: forbidding
it would cost a check and buy nothing.

**Module boundaries do not move** (AGENTS.md: a wrong boundary is a decision, not a refactor).
`build.ml` keeps the dict, the slot-sort mapping, the static pattern checks and `install_rule` —
it loses only its token cursor. `parse.ml` gains the nuds. No new module, no merge, no split.

## Behaviour delta

1. **One reader per unit.** Every top-level unit and every macro-body unit goes through the Pratt
   parser. `unit_parse` collapses: a body is a `node array`.
2. **A rule's operands are expressions.** `_rule <prec> <pattern> <macro>` reads three operands at
   `Grammar.tightest`. `{ … }` therefore works as the macro operand (it is a nud, and a nud is
   entered regardless of `min_prec`), as does a named macro key, as does `_macro … _end`.
3. **A pattern element is an expression** (ADR 0077). Its *value* decides the element:
   a string → `PTerm`, an `NT` → `PSlot`, a `Pat` → spliced. Anything else is a `RunError`.
   `PTerm` keeps its shape (`PTerm of string`); only its producer changes. This overturns the
   reasoning of ADR 0041/0056 that a pattern body never sees the grammar — hence `" foo "`
   (`T-007`).
4. **The bootstrap assignment `KEY = <meta-block>` is gone** (ADR 0076). It was valid only while
   `=` was not yet a rule, and its mechanism — ask the grammar, then bypass the parser — is exactly
   what this spec deletes. Binding a name before `=` exists is `_store NAME _macro … _end`.
5. **`_word` stays literal** (ADR 0056): one token, no deref, built in ahead of the grammar
   lookup, so `_read PRS _word examples/proscript.prs` still runs on an empty grammar. Unchanged,
   restated because it is the bootstrap's load-bearing property.
6. **`_bind*` still takes a name, read as one literal token** — not as an expression. The keyword
   names the sort (ADR 0065); reading the name as an expression would let an installed nud rule
   shadow a slot name, which buys nothing.
7. **Error classes move, the taxonomy does not.** A sort mismatch on a rule operand becomes a
   `RunError` (it is `coerce`'s verdict now). A malformed pattern — `check_follow`,
   `check_dst_sorts`, a `_rep` without a collect slot, an `_opt` carrying slots inside a `_rep`, a
   `_quote` whose shape is wrong — stays a `BuildError`, raised when the pattern *value* is built,
   which is now eval time rather than unit-dispatch time. `BuildError` keeps its meaning: a meta
   value is malformed.
8. **`_rule` still installs at eval**, exactly as `eval_build` did, so grammar-version sequencing
   is unchanged. An inline `_macro`'s `cap` is the grammar the *node* was parsed under (ADR 0031),
   which at top level is the grammar current at eval — equivalent to today.
9. **The oracle dump gains information.** `(meta ...)` disappears; a rule install dumps as an
   ordinary core node with its operands.

## Components

- **`lib/types.ml`** — `opcode` gains `Rule | Ruleright` (P1) and `Pattern | Opt | Rep | Quote`
  (P2). `unit_parse` is deleted; `body = { units : node array }`. Update the `opcode` doc comment:
  the claim that meta heads "are not opcodes" is what this spec reverses.
- **`lib/parse.ml`** — new nud arms, built in ahead of the grammar lookup (no `_rule` can shadow a
  meta head, same argument as for core ops). `capture_build` extends to every `Lex.is_end_opener`
  head (P1) and loses the pattern heads again in P2. `parse_unit`, `is_meta_head`,
  `has_meta_block`, `is_assign_bootstrap` are deleted; `parse_expr` becomes the only entry point.
  `guard`'s `NBuild` arm: a `_macro` slice binds to `TMacro`/`TNil`, a pattern slice to
  `TPattern`/`TNil`. The element loop **must skip `TNL`** — a `_pattern` block keeps its newlines
  (the segmenter retains TNL at balance > 0), and `nud` raises on `TNL`.
- **`lib/build.ml`** — the cursor (`bpeek`/`badv`/`skip_nl`/`read_name`/`expect`/`read_int`/
  `build`/`build_macro`/`build_pattern`/`eval_build`) goes; `read_pelems`/`read_subpattern`/
  `read_quote` survive P1 and die in P2. `install_rule` changes signature to take **evaluated
  values**: `install_rule : right:bool -> prec:int -> value -> value -> unit`, keeping the
  role/head derivation and its error messages verbatim. `bind_kw_typ`, `mk_slot`,
  `pattern_has_slot`, `check_follow`, `all_slots`, `check_dst_sorts` stay and are re-used from the
  new eval arms. `build_one` shrinks to macro construction (`make_macro ~cap toks`).
- **`lib/eval.ml`** — `eval_core` gains the `Rule`/`Ruleright` arm (P1) and the pattern arms (P2),
  including `pelem_of_value`. `eval_unit` keeps the bare-atom rule (`NKey k -> deref1 k`) and loses
  its `UMeta` arm. `parse_log` holds nodes. `ensure_body` maps `Parse.parse_expr` over the body's
  unit slices.
- **`lib/oracle.ml`** — `unit_parse_str` is deleted, `parse_line` takes a node, `opcode_str` covers
  the new opcodes.
- **`lib/lex.ml`** — untouched.
- **Sources that use the dying bootstrap form** (measured, not guessed — the 11 corpus cases with
  no `+proscript` marker): `depth-limit`, `grammar-capture`, `list-expr-element`, `quote-literal`,
  `quote-reserved`, `quote-whitespace`, `recursion`, `rep-adjacent-atom`, `rep-trailing`,
  `sequence-nests-in-itself`, `string-as-chars`, plus the test preludes in `test/test_protos.ml`.
  Each `X = _macro … _end` becomes `_store X _macro … _end`. `examples/proscript.prs` is **not**
  affected: it already writes `_store ASSIGN_M _macro`, and everything after line 14 runs on the
  installed `=` rule.

## Strategy

- **Test:** core · **e2e:** no
- **Modules to test:** `Parse` (the new nud arms, operand extent, the TNL skip, the dispatch
  collapse), `Build` (`install_rule` on values, the static pattern checks now raised from eval),
  `Eval` (the `Rule`/pattern arms, `pelem_of_value`), `Oracle` (the dump shape). The `corpus/`
  suite is the acceptance surface and carries the migration evidence.
- **Implementation — technique:** direct
- **Implementation — execution:** subagent-driven: dynamic

**Corpus rule for every package: bless within the package, never collected at the end.** A
reviewable diff has exactly one cause. Measure the blast radius **by running the suite**, not by
grepping — the failing run is the complete inventory (project memory).

**Corrected after P1** — this paragraph predicted the wrong blast radius, and the correction is
worth more than the prediction was. The expectation files a case can carry are `out.dict` (49),
`out.trace` (49) and `out.error` (8); **there is no `out.parse` in the corpus at all**, so the
oracle's node dump is a unit-test surface only, and none of the eight `out.error` cases involves a
meta sort, so no error class moved. P1's actual corpus diff was 11 `in.src` sources (the dying
bootstrap form) plus one `out.dict` — `word-selfload`, which `_read`s `examples/proscript.prs` and
embeds its text verbatim, so any edit to the prelude reflects into it. P2 and P3 should expect the
same shape: source edits plus whatever `word-selfload` mirrors, not a wave of re-blessed
expectations.

## Implement packages

- **P1 — One reader per unit** · ticket: `T-026` · files: `lib/types.ml`, `lib/parse.ml`,
  `lib/build.ml`, `lib/eval.ml`, `lib/oracle.ml`, `test/test_protos.ml`, the 11 corpus sources
  above.
  `_rule`/`_ruleright` become nuds; `capture_build` covers `_macro`/`_pattern`/`_opt`/`_rep`/
  `_quote`; `_bind*`/`_collect` become literal nuds; `install_rule` takes values; `UMeta`,
  `eval_build`, the three dispatch predicates and the bootstrap `=` are deleted; `unit_parse`
  collapses to `node`. Pattern bodies are still read by `read_pelems` from the captured slice.
  Write ADR **0076** (the bootstrap assignment falls) — section in `sprint-decisions.md`, one line
  in `docs/decisions.md`, after re-checking the next free number against that file.
- **P2 — A pattern body is a sequence of expressions** · tickets: `T-026`, `T-007` · files:
  `lib/types.ml`, `lib/parse.ml`, `lib/build.ml`, `lib/eval.ml`, `lib/oracle.ml`,
  `test/test_protos.ml`, `corpus/`.
  `_pattern`/`_opt`/`_rep`/`_quote` read elements instead of tokens; `pelem_of_value`; the
  structural checks move into the new eval arms; `read_pelems`/`read_subpattern`/`read_quote` and
  the last of the cursor are deleted. Add a corpus case for a bare `" foo "` terminal in a pattern.
  Write ADR **0077** (a pattern element is an expression), same three-part move.
- **P3 — Acceptance: inline rules** · ticket: `T-026` · files: `examples/brainfck.prs`, `corpus/`.
  Rewrite the six rules as `_rule 3 _pattern " + " _end { … }`, dropping `PLUS`, `MINUS`, `LEFT`,
  `RIGHT`, `PRINT`, `RUNLOOP`. The rule *bodies* keep their current semantics — the write-back is
  `T-027`'s business, not this package's. Pin the result in the corpus.

## Acceptance criteria

- [x] `_rule <prec> _pattern … _end { … }` installs a rule; `examples/brainfck.prs` runs with no
      named intermediate macros and still prints `4 2 3`.
- [x] A named macro key and an inline `_macro … _end` remain valid as the macro operand — inline
      and named are the same thing (ADR 0074).
- [x] `_rule 95 _quote _word " _bind STR _word " _end STR_M` still installs (the P4 sugar survives
      as an ordinary expression, with no special case left in `install_rule`).
- [x] `_pattern " foo " _end` installs a rule whose head terminal is `foo` — `T-007`.
- [x] A pattern element that evaluates to a pattern splices into the enclosing pattern.
- [x] `_read PRS _word examples/proscript.prs` followed by `_exec PRS` still runs from an **empty**
      grammar, and `examples/proscript.prs` loads unchanged.
- [x] `_store X _macro … _end` binds a macro with no grammar loaded; `X = _macro … _end` without an
      installed `=` is a plain parse error, with no bootstrap path around it.
- [ ] `grep -rn "UMeta|eval_build|has_meta_block|is_assign_bootstrap|is_meta_head" lib/` finds
      nothing. **Not literally true** — see "What the implementation corrected about the plan"
      below; none of the four names survives as a live identifier, but P1/P2 left them in
      *prose* comments narrating what was removed, which the same grep still matches.
- [x] A malformed pattern (`_rep` with no collect slot, two adjacent `_rep`s, a `dst` bound by both
      a collect and a scalar slot) is still rejected, as a `BuildError`, from the pattern's
      evaluation.
- [x] A rule operand of the wrong sort (a non-macro third operand, a non-pattern second) is a
      `RunError`.
- [x] A multi-line `_pattern … _end` still parses (the TNL skip).
- [x] `dune build` clean, `dune test` green, corpus blessed per package with a diff whose every
      entry has one of the two documented causes (dump shape, error class).

## What the implementation corrected about the plan

**P3 — the "grep finds nothing" acceptance criterion measures the wrong surface.** P1 and P2 both
deleted `UMeta`/`eval_build`/`has_meta_block`/`is_assign_bootstrap`/`is_meta_head` as live
identifiers, but each left a doc comment narrating the removal in its own words (`lib/eval.ml:461`,
`lib/parse.ml:491-492`, `lib/types.ml:200`) — exactly the kind of "what this replaced" note
AGENTS.md's comment style asks for. A literal `grep -rn "UMeta|eval_build|…" lib/` therefore still
returns three hits, all inside comments, none inside code. The criterion should have read "no
occurrence outside a comment" or been phrased as a compile check (the names are gone from every
signature and pattern match); as written it cannot pass once the deletion is documented in prose,
which is the outcome AGENTS.md's own comment convention wants. Left unticked above rather than
reworded, since P3's scope is `examples/brainfck.prs` and `corpus/`, not `lib/`.

**P3 — the corpus already had half of the acceptance form pinned; only the inline-body half was
missing.** `corpus/pattern-string-terminal` (from P2) already exercises `_pattern " foo " _end`
but points its `_rule` at a *named* macro key. No existing case put `{ … }` directly in the third
operand position. Added `corpus/rule-inline-macro` for that half — `_rule 90 _pattern " foo " _end
{ … }` end to end — rather than duplicating `pattern-string-terminal` wholesale.
