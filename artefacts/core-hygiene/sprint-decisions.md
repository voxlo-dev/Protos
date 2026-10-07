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
