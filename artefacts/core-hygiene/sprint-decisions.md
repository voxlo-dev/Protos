# Decisions — sprint core-hygiene

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0088 — End of input counts as a line end

- **Ticket:** none — settled in the minimal-workflow review fixes before this sprint (commit `446b919`)

ADR 0081 made the newline terminal an ordinary pattern element (`EOL`), and ADR 0084 lets an
`EOL`-closed quote end at the newline without consuming it. Both assumed a newline is there. The
last line of a file often has none, and a REPL input never does — so a line comment on the last
line, or any `EOL`-terminated rule typed into the REPL, failed with a parse error for want of a
character the user cannot see.

Decided: the end of input satisfies an `EOL` pattern terminal and closes an `EOL`-closed quote,
consuming nothing. The alternative, appending a synthetic newline to every input, would make the
REPL and file runs differ from the token stream the user wrote, and it hides the case instead of
defining it. Not consuming is the only consistent choice: there is nothing to consume, and ADR
0084 already established that the closing newline is not the quote's.

Refines 0081/0084; stated in `docs/konzept.md` §1.3a.

## 0089 — A grammar rule is a value; `_unrule` removes it, `_del` stays a dict operation

- **Ticket:** `T-040` — the shape settled in the sprint planning, the details are the spec's

A rule could be installed but never removed: `_rule` yields `Nil`, so nothing names it afterwards.
The first idea was a rule id stored in the dict and removed with `_del`. But `_del` deletes a
*key*, not the value behind it — overloading it means `_del x` on a variable that happens to hold
a rule id changes the grammar as a side effect, while every other key holding the same id goes
stale. That couples the dict to the grammar.

Decided: `_rule`/`_ruleright` yield a first-class rule value (as macro, pattern and NT already
are), and a new core instruction `_unrule <expr>` removes exactly that rule as a new grammar
version; a shadowed older rule becomes visible again. Grammar snapshots (`_grammar` /
`_setgrammar`) were considered as the alternative: cheap on the persistent map and good for
"a DSL for one section", but they roll back *everything* since the snapshot, not one rule — a
possible later addition, not the answer here.

Consequence: a `_rule` line now has a value and counts for the result register (ADR 0087);
grammar captured before a removal (`cap`) keeps the rule.
