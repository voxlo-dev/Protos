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
