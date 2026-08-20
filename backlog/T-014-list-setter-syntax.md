# T-014 — The list setter writes with `( )` because `[` has room for only one rule

- **Summary:** ProScript reads with `a [ i ]` but writes with `a ( i ) = v`, because one led rule per token wins and a setter on `[` would delete the getter
- **Category:** decision
- **Importance:** medium
- **Effort:** S in ProScript (the syntax swap) · M–L in the interpreter (what actually unblocks it)
- **Depends on:** ordered choice in the grammar, or `T-011`. — **met**, shipped in sprint `pattern-slots` (2026-08-20); the ticket file dissolved at close, the record is the frozen board plus its ADRs. Re-scoped 2026-08-20, see the Update below — the real dependency is a compound-lvalue decision that does not exist yet

## Why

The asymmetry is not a taste decision, it is forced. `Grammar.install` prepends a rule under its
head token and `led_loop` takes `r :: _`, so **one led rule per token wins and the rest are
unreachable** — a setter on `[` does not extend `LIST_GET_M`, it deletes it. Measured: with such
a rule installed, a plain `a [ 1 ]` dies as `ParseError: expected terminal "="`. `(` was free on
the led side (`IDENT_M` is nud, and nud/led are separate maps), so the setter went there.

**Why the obvious fixes don't work:**

- *One rule with an `_opt` tail* (`a [ i ] _opt = v _end`) parses fine but cannot be implemented:
  the macro would have to tell "the `_opt` was absent" from "the value was `0`", and **there is no
  nil predicate**. `_whilenot0` on Nil is a `RunError`, not false; making Nil falsy does not help,
  because then `a [ i ] = 0` is indistinguishable from a read and silently writes nothing. `_len`
  is no test either (a scalar and Nil both answer 1), and an absent `_opt` binds Nil rather than
  an empty list, so the `_bindcollect` counting trick is out too.
- *A postfix `a [ i ] set v`* runs, but its led head is `[` — same shadowing, getter gone.
- *`a set i = v`* fails in the parser: the index slot sits before the terminal `=`, so `slot_prec`
  gives it `loosest`, where every led rule folds — `ASSIGN_M` eats `i = v` and the pattern's own
  `=` is gone. A separator with no led rule (`a set i to v`) works.

Deferred because the lvalue question here — *does this slot bind a key or a value?* — is exactly
`T-011`'s question, and answering it twice would mean answering it wrong once.

## What

Either give `find_led` real ordered choice with backtracking — which `grammar.ml` already
anticipates in a comment ("to prepare PEG ordered choice") but which costs the LL(1) property
documented all over `parse.ml` — or add a nil predicate (`_isnil`, arity 1, ACC/OP idiom) and
merge the two rules into one.

The second is much smaller and would make `_opt` slots testable in general, which today only
macro-typed slots are (via `_exec` on Nil being a no-op, ADR 0015).

## Links

Old `docs/backlog.md` item 14 ("BACKLOG 14"). ADR 0062 (one led rule per token), ADR 0037,
ADR 0015, `corpus/list-set` (pins the current form). Related: `T-011`, `T-009`.

Sprint `pattern-slots`: ADR 0067 picked the nil-predicate route over ordered choice and then
generalised it — the actual unblocker is `T-018` (`_typeof`), which must land first. The
"M–L in the interpreter" estimate above priced the ordered-choice route and no longer applies.

## Update — 2026-08-20: the ticket as written is a hotfix

Pushed back out of sprint `pattern-slots` by the user, unstarted. What the ticket asks for —
swap `a ( i ) = v` for `a [ i ] = v` — is reachable now that `_typeof` exists, and it would
close the *symptom*. It does not answer the question underneath, and shipping it would spend the
one led slot on `[` before that question is asked.

The question is **what may be an lvalue**. `a [ i ] ++` has to work eventually, and it is not the
setter problem in another costume:

- `POST_INC_M` is `_rule 91 _pattern _bindkey VAR _word ++ _end` (`examples/proscript.prs:83`).
  Its lead slot is `_bindkey`, which binds a **bare identifier** — the key guard takes an atom,
  not a rule node. `a [ i ]` parses to an `NRule` over `LIST_GET_M`, so `++` cannot bind it no
  matter how the `[` rules are arranged.
- Merging get and set into one `[` rule with a nil-tested `_opt` tail therefore buys nothing for
  `++`: after the merge, `a [ i ]` is still a value-producing rule node in an lvalue position.
- So the real shape is a **compound lvalue**: a slot that binds *a place* — a key plus a path
  into it — rather than a key or a value. Every writer would take it: `=`, `++`/`--`, a future
  `+=`, and the setter itself. That is a language-level decision (a third bind sort beside
  `_bind`/`_bindkey`? a `_bindplace`?), not a syntax swap, and it interacts with ADR 0064's
  guard and with `T-009`.

Consequence for this ticket: the `( )` form stays as the documented temporary syntax, and the
`S` estimate for "the syntax swap" is not the work. Re-scope before pulling it again — either
split the compound-lvalue decision off as its own `decision` ticket and make this one depend on
it, or rewrite this ticket to *be* that decision.
