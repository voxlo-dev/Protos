# Sprint — usable-speed

Date: 2026-11-17 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**Make the interpreter faster with what is already decided, without waiting for the kernel.**
`minimal-kernel` measured where the time goes (`artefacts/minimal-kernel/perf-diagnosis.md`).
This sprint takes the costs that need no kernel: key resolution rehashes per namespace (`T-069`),
`if` rides a one-shot loop because `_if`/`_sign` are decided (ADR 0155) but not built (`T-076`),
and a `define` inside a function leaks its rule and grows the head's history on every call
(`T-070`, decided and built here).

**Acceptance signal:**
- `T-069` and `T-076` shipped, corpus green; `_whileneg` gone, `_whilenot0` is `_while`.
- `T-070`'s lifetime settled in `sprint-decisions.md` and indexed; a re-run `define` no longer
  grows a head's history without bound, and an install no longer re-walks it.
- `python bench/bench.py` re-run against the `minimal-kernel` baseline, both sides in one
  session, the figures recorded at close.

## Non-goals

- **The optimised ProScript (`T-071`).** It is written once the surface is complete, after
  `T-049`, so it is not written twice (ADR 0162).
- **The kernel build** (`T-038`) and the behaviour-neutral refactorings of `kernel-prep`
  (`T-072`, `T-073`, `T-074`, `T-078`).
- **Compiled bodies** (`T-077`).

## Behaviour context

No `docs/behaviour.md`; `docs/konzept.md` holds the rules. The slice this sprint works in:

- **§5.4 Namespaces.** Reads and writes resolve innermost-out over slot namespaces and scopes,
  else the dict; `_local` declares in the innermost *scope*, skipping slot namespaces; resolution
  is dynamic (ADR 0101, 0105). `T-069` changes the cost of resolution, never its result.
- **§1.4, §6.1, §6.2 Loops.** Control flow rests on `_whilenot0 K M` and `_whileneg K M`; `if`
  is the one-shot loop, and §6.2 argues the kernel needs no `_ifz`. Shall change (ADR 0155):
  `_while K M`, `_if V T E`, `_sign X`; `_whileneg` goes; §6.2's argument is replaced by the
  purpose split, and ProScript's `if` stands on `_if`.
- **§3.1 Activation is global** (ADR 0109, 0112). `_activate`/`_deactivate` write the one live
  grammar, every running body sees the change from its next unit, and the live grammar has no
  scope. `T-070` decides whether an activation made inside a scope ends with it, and whatever it
  decides, history growth and the re-walk on install go.

## Decisions

- [0163](sprint-decisions.md#0163--an-activation-lives-as-long-as-the-innermost-scope-it-is-made-in) An activation lives as long as the innermost scope it is made in; install updates the active group incrementally (`T-070`, supersedes 0109)
- [0162](sprint-decisions.md#0162--the-kernel-build-is-measured-on-proscriptprs-t-071-follows-t-049) The kernel build is measured on the then-current `proscript.prs`; `T-071` follows `T-049` (amends 0160)

## Pipeline

| # | Tickets | Workflow | Strategy | Mode | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | `T-069` | minimal-workflow | — | — | — |
| 2 | `T-076` | minimal-workflow | — | — | — |
| 3 | `T-070` | dynamic-workflow | — | — | — |

Row 3: `spec-design` settles the lifetime as the spec's first decision, the spec builds it. A
build beyond L or one that needs the kernel becomes a ticket in `backlog.md` instead.

---

## Board

### Tickets

- [`T-069`](../../backlog/T-069-namespace-lookup-cost.md) Key resolution rehashes the key for every namespace — Every key access probes each namespace of the env with its own hash of the key and then hashes again to read; a spike without the rehash ran 27–30 % faster · to test
- [`T-076`](../../backlog/T-076-if-and-sign-first.md) `_if` and `_sign` ahead of the kernel build — Ship the two ops ADR 0155 decided, `_if V T E` and `_sign X`, as ordinary core ops now, and stand ProScript's `if` on `_if` instead of a one-shot loop · to test
- [`T-070`](../../backlog/T-070-rule-lifetime.md) Does a rule activated inside a function end with it? — `_activate` is global and permanent, so a `define` nested in a function leaks its rule and adds a shadowing copy on every call; decide whether an activation made inside a scope ends with it, and build it · [spec](spec_rule-lifetime.md) · to test
