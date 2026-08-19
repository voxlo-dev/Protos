# T-014 — The list setter writes with `( )` because `[` has room for only one rule

- **Summary:** ProScript reads with `a [ i ]` but writes with `a ( i ) = v`, because one led rule per token wins and a setter on `[` would delete the getter
- **Category:** decision
- **Importance:** medium
- **Effort:** S in ProScript (the syntax swap) · M–L in the interpreter (what actually unblocks it)
- **Depends on:** ordered choice in the grammar, or `T-011`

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
