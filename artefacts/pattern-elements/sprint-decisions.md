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

Open for the spec: the branch separator's spelling, whether a branch may be slot-led (at most one,
negatively gated like `_opt`?), what a slot bound in two branches means, and the nested-body
change that `_rep` needs, since its body is flat today.

## 0128 — Places are a bind sort `_bindplace`

- **Ticket:** `T-014`, settled in the sprint planning (direction; details in its spec)

Every writer (`=`, the eight compound assignments, `++`/`--`, the setter) binds a bare key with
`_bindkey`. `a[i]` is a value, so each writer × accessor pair needs its own overload, a matrix that
grows on both sides. A nested target (`m[i][j] = v`) cannot be written at all.

Decided: a sixth bind keyword, `_bindplace`, binds a place, which is a key plus an index path. A
bare identifier is a place with an empty path. Every writer takes a place, every accessor yields
one, and the core gains a write through a path, extending `_setnth`'s write-back (ADR 0078). The
key resolves like any key, innermost namespace out to the dict (ADR 0101). This follows the
workspace rule of one abstraction over a growing overload matrix.

Rejected: keys as the only lvalue, with the per-pair overloads written down as the form.

Open for the spec: how an accessor rule yields a place (a value form or a parse-time shape), how
the guard of ADR 0064 judges a rule node in a place position, and whether `_bindkey` becomes a
place with an empty path or stays its own sort.

Consequence: the core gains a write primitive. Which layer owns it is `T-036`'s question.
