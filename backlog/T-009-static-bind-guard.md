# T-009 — The static bind guard predates typed data — half done, scope reduced

- **Summary:** After the ADR 0064 hotfix the guard's motivating case is still open: a sequence literal nested directly in another (`[ 1 [ 2 3 ] ]`) fails at the element slot
- **Category:** decision
- **Importance:** medium
- **Effort:** S
- **Depends on:** `T-011` — now genuinely, not merely by preference

## Why

**Hotfixed 2026-08-17 (ADR 0064).** `NRule` joined `NKey` as statically unknown, so the guard now
judges only what it can see — literals and inline builds — and leaves a rule's result to the
runtime `coerce`. What that bought: **`{ … }` binds directly in `if`/`while`/`for`**, and a rule
expression reaches a `listof value` slot. What it cost: `1 + 1 = 5` was a ParseError and is now
`RunError: expected a key (lvalue slot)` — diagnosis, not safety, since the runtime check was
always there.

The hotfix removed the *symptom that hurt daily* and left the item's own motivating case
untouched: `[ 1 [ 2 3 ] ]` still fails, only now at the element slot instead of at the guard,
because that slot is `value`-typed and the coercion rejects a sequence. The workaround is
unchanged — bind the inner sequence to a key first (covered by the `nested sequence` unit test).

**The old compromise stays dead.** Narrowing the guard to "a rule may produce data but not a meta
value" was the earlier proposal; it fails because `{ … }` legitimately produces a macro —
`BLOCKLIT_M` reduces to its `macro`-typed `BLOCK_M` slot. That is precisely the case the hotfix
had to allow, so the narrowing is ruled out permanently, not just deferred.

## What

What is left to decide, and it is no longer a guard question:

- whether a `_bindcollect` element slot should accept a sequence at all, i.e. whether rank ≥ 2
  is a thing this language has (sprint plan AD-5 deliberately left it open)
- whether the parse-time diagnosis the hotfix gave up is worth buying back in another form — a
  static check that knows a rule's *result sort* would need the rule table at parse time, which
  §7.1 forbids ("parse-Erfolg hängt pro Version nicht am Laufzeit-Dict")
- what `guard` is even for once `T-011` moves the sort into the pattern; the remaining
  `NLit`/`NBuild` cases may shrink to nothing or change shape entirely

Pick this up *after* `T-011`, not beside it.

## Links

Old `docs/backlog.md` item 9 ("BACKLOG 9"). ADR 0064 (the hotfix), ADR 0036 (created the case),
konzept §4.2, §7.1. Related: `T-011`, `T-014`.

Settled 2026-08-20 as **ADR 0070**. Two of the three questions the sprint had already answered in
code: rank ≥ 2 works since ADR 0065 (`corpus/sequence-nests-in-itself`) and the parse-time
diagnosis is not buyable back, because "a rule never yields a key" is false — `exec K = 7`
assigns through a computed lvalue. No interpreter behaviour changed; `Parse.guard`'s reachable
slot-sort domain is now written down and its one impossible error message fixed.
