# Decisions — Protos

<!-- CONTRACT (binding):
  - PURPOSE: the append-only decision log (ADR-lite). One home for every architecture,
    engineering, and product decision + its rationale. Agents read it to NOT re-litigate
    settled choices.
  - APPEND-ONLY: never rewrite or delete an entry. To change a decision, add a new one and
    set the old one's Status to `superseded by NNNN`.
  - ENTRY FORMAT is fixed (below); the document has no other structure — newest on top.
  - "Open decisions" = an entry with Status `proposed`. `sprint-cycle` seeds these during
    planning; they resolve to `accepted` or `superseded`.
  - SPLIT when long → one file per decision under `decisions/NNNN-slug.md`, keep this as the index.
-->

## 0005 — `tok` gains a `TNL` newline pseudo-token

- **Status:** accepted · 2026-07-17
- **Context:** spec §3 introduces "Newline als Pseudo-Token für die Segmentierung", but §1 types
  `tok = TNum | TWord` with no newline. Segmentation must stay grammar-free (konzept §1.3), so
  expression units are bounded by end-of-line, not by parsing. Macro bodies are segmented
  *lazily* at first activation (§5), so a raw `macro.toks` must still carry its line boundaries.
- **Decision:** add `TNL` to `tok`. `Lex.tokenize` emits it per source newline; `Lex.segment`
  drops it from single-line units but keeps it *inside* `_macro`/`_pattern` blocks, so the raw
  body slice stored in `macro.toks` retains the newlines its later segmentation needs.
- **Consequences:** `parse.ml` only ever sees TNL-free unit token arrays (segmentation already
  stripped them, except inside meta blocks that are handled as raw `UMeta`), so no downstream
  module special-cases TNL beyond segmentation and body extraction.

## 0004 — Spec §1 ADT sketch reconciled with the §2/§4/§6 prose

- **Status:** accepted · 2026-07-17
- **Context:** the `artefacts/spec-interpreter1.md` §1 value-model sketch is an early draft that
  the later prose refines in three places; transcribing §1 verbatim would contradict §2/§6.
- **Decision:**
  1. **`macro.cap` is a `grammar`, not a `gv`.** §1 writes `cap: gv`, but §2 ("Makro-Werte
     halten ihre Capture-`grammar`, nicht nur die Nummer") and §7 (`cap = !current`, where
     `current : grammar ref`) require the whole captured grammar to re-parse the body with the
     frozen closure grammar (§5.1). The gv number for cache-keys/dumps is recovered as `cap.v`.
  2. **`_label X` dispatches to `ULabel`, not `UCore`.** §4.1, §5 and §3 all build the label
     table from `ULabel` units; the §6.1 table loosely lists `_label` in the `UCore` "→ Nil" row,
     but that is a grouping-by-result artifact, not a dispatch claim. `opcode` therefore has no
     `_label`.
  3. **Arithmetic opcodes: non-`f` promote, `f` force float.** konzept §1.4 lists both `_add`
     and `_addf`. The §9 test `1.5 < 2` flows through `_sub` (`SUB_M`), so `_sub` et al. must
     accept float operands — the non-`f` ops promote (Int op Int = Int; any Flt ⇒ Flt), the `f`
     variants force float. `_mod/_and/_or/_xor` stay integer-only. The `f` variants are unused by
     the prelude but kept in `opcode` for an exhaustive, honest core.
- **Consequences:** `types.ml` deviates from the §1 sketch as above; the §1 text stays as the
  historical sketch. No behavioural surprise downstream — the prose was already the contract.

## 0003 — Test framework: Alcotest

- **Status:** accepted · 2026-07-17
- **Context:** need a test runner for the OCaml interpreter — unit tests over the ADT-heavy
  eval/parse layer plus the `docs/konzept.md` §9 corpus oracle (dict/trace diffing).
- **Decision:** Alcotest, over OUnit2 or a bare `dune test` + hand-rolled runner.
- **Consequences:** adds `alcotest` (+ transitive `cmdliner`/`fmt`/`re`) as a dev dependency;
  the corpus/oracle runner itself (§8/§9 of the spec) still lives in `main.ml`, Alcotest only
  wraps the unit-test layer around it.

## 0002 — Interpreter #1 is a from-scratch rewrite, not a port

- **Status:** accepted · 2026-07-17
- **Context:** an earlier prototype exists, but v3's value model (Frames, Result-Register,
  lazy-cached macro-body parse, `key`/`lbl` types) is structurally incompatible with it
  (`konzept.md` §7.2/§10).
- **Decision:** build Interpreter #1 from scratch in OCaml per `artefacts/spec-interpreter1.md`;
  do not attempt to migrate the prototype's code.
- **Consequences:** more upfront work, but avoids papering over a structural mismatch;
  correctness before speed is the explicit goal for #1 (a JIT is #3, out of scope for now).

## 0001 — v3 replaces the two-phase buffer model with a single-pass interpreter

- **Status:** accepted · 2026-07-17
- **Context:** v2's compile → expand → flat buffer → run pipeline required label-sealing via
  gensym and a `B`/`D` namespace split; both added complexity that fought the goal of a
  minimal, self-extending core.
- **Decision:** v3 tokenizes the whole source once, then does incremental parse-then-eval per
  unit with first-class macros (the fexpr/operative model) and an explicit Frame stack for
  control state. See `docs/konzept.md` for the full rationale and consequences.
- **Consequences:** simpler mental model (Definition vs. Activation replaces the two-tier
  immediate/deferred split), but per Wand 1998 no general static program transformations are
  valid once unevaluated code is first-class observable (`konzept.md` §7.2) — accepted
  explicitly as the price of the design.
