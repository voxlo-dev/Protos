# Decisions — sprint pattern-elements

<!-- Template: ~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md -->

## 0126 — A slot ends at its anchoring terminal

- **Ticket:** `T-048`, settled in the sprint planning (direction; details in its spec)

`slot_prec` parses a slot followed by a terminal at `loosest`, assuming the terminal stops the
fold (ADR 0020). That assumption fails when the terminal is also a led: in
`" local " key VAR " = " VAL` the slot folds `x = 2` as an assignment, and the rule fails with
`expected terminal "="`. ProScript works around this with ADR 0102's two-rule `local`, which
declares before it evaluates.

Decided: the terminal that follows a slot stops that slot's led fold whenever it is the next
token, whatever its precedence. A led that is also an anchoring terminal can still be used inside
the slot within brackets, which parse their own content.

Rejected: keeping ADR 0102's limit and documenting it. The cost (`local X = X + 1` reads the new
`NIL`) is a real semantic error, not just an ugly spelling.

Settled in the spec ([spec_slot-anchor](spec_slot-anchor.md)): a slot waits for a *set* of
anchoring terminals. The set holds the terminal behind it, the lead terminal of a following
terminal-led `_opt` (plus what follows it), and at a rule group's divergence each terminal-led
branch's lead (plus the outer FOLLOW for an ending branch). Only the innermost open slot's set
stops a fold. A nested slot without its own set inherits it, as `_opt`'s slot gate already does,
so the stop reaches a nested trailing slot, and a bracket's own set shadows it. Only a mandatory
anchor keeps the unit open across a newline. An optional one stops folds but leaves the newline a
unit boundary, otherwise `if c then M` would absorb a `++ k` on the next line. A plain-terminal-only
stop was rejected, because a `_opt` or a group would then still swallow the led silently.

## 0127 — Patterns get a choice element `_alt`

- **Ticket:** `T-044`, settled in the sprint planning (direction; details in its spec)

Alternation exists only between whole rules. Top-level alternatives distribute into a rule group,
but alternation inside a `_rep` has no finite set of flat rules, and distribution grows
exponentially and leaves many rule values where `_unrule` expects one. `ebnf.prs` cannot offer
`|`.

Decided: a sub-pattern `_alt <branch> … _end`, `_end`-closed like `_opt`/`_rep` (memory: brackets
stay free for surface syntax). Each branch is chosen LL(1) by its first token, on the model of a
rule group's lockstep parse. The slots of a branch not taken bind `Nil`, like a skipped `_opt`.
`_alt` may sit inside `_rep`.

Rejected: distribution in Protos (`|` as a list of patterns, `,` as a cross product). It needs no
core change, but it gives no alternation inside `_rep` and many rule values per rule. Also
rejected: keeping the flat grammar as the limit.

Settled in the spec ([spec_alt-element](spec_alt-element.md)):

- **Branches.** Each operand is one branch, and there is no separator word (`_or` is taken).
  Operands compose as values, so a program can fold branches with `_alt ACC B _end`, and a lone
  `_alt` branch is flattened.
- **Choice.** A branch is chosen in order: a terminal lead, then at most one slot-led branch
  (gated by FOLLOW), then at most one empty branch. A branch led by `_opt`/`_rep`/`_alt` is
  rejected, because it has no single FIRST.
- **A shared `dst`.** A `dst` bound in two branches binds the taken branch, because an absent
  slot never overwrites a present one. This now holds for `_opt` too.
- **FOLLOW.** FOLLOW became a set, since `_opt`/`_rep` in front of an `_alt` stop at any branch
  lead.
- **Inside `_rep`.** A body collects only the taken branch, and slots sharing a `dst` share one
  buffer, so iteration order holds.

Found during the run: `ebnf.prs` cannot split a collected element list at a `|` marker. A bare
slot name is a raw key there, and every list operation dereferences it. Rejected: a core raw-read
operation, which reaches deep into ADR 0064's lvalue/rvalue model, and a textual pre-pass over the
EBNF source, which is fragile. Instead, `|` became a separator in the EBNF rules' own patterns,
which needs:

- a nested `_rep`, yielding one `NSeq` per outer iteration;
- a terminal-led `_rep` right behind another `_rep`.

Both are decidable once FOLLOW is a set. EBNF gains nested `{ { } }` as a side effect.

## 0128 — Places are a bind sort `_bindplace`

- **Ticket:** `T-014`, settled in the sprint planning (direction) and its spec (`spec_places.md`)

Every writer (`=`, the eight compound assignments, `++`/`--`, the setter) binds a bare key with
`_bindkey`. `a[i]` is a value, so each writer × accessor pair needs its own overload, a matrix that
grows on both sides. A nested target (`m[i][j] = v`) cannot be written at all.

Decided: a slot binds a place, which is a key plus an index path. The key sort folds into it: a
key is a place with an empty path, the value form `Key` becomes `Place`, and `_bindkey` is renamed
`_bindplace` (`place X` in `ebnf.prs`), so the sort count stays. Every writer takes a place, and
an accessor yields one as a value: `_nth` on a place extends its path and reads nothing, and value
position reads a place through. The core gains a write through a path, extending `_setnth`'s
write-back (ADR 0078). The key resolves like any key, innermost namespace out to the dict
(ADR 0101). The guard of ADR 0064 judges a place slot as it judged a key slot. A place with a path
never outlives its key's namespace: a closing scope or rule activation reads it through. This
follows the workspace rule of one abstraction over a growing overload matrix.

Rejected:
- Keys as the only lvalue, with the per-pair overloads written down as the form.
- A parse-time shape, where the writer recognises an accessor node: it would have to know which
  rule is an accessor and which slot its index.
- `_bindplace` beside `_bindkey`: `local`/`delete` reject a path at runtime instead, for one
  sort less.

Consequence: the core gains a write primitive. Which layer owns it is `T-036`'s question.
