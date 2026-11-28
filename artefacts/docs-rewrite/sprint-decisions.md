# Decisions — sprint docs-rewrite

<!-- Template: ~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md -->

## 0184 — Docs on the workspace schema: `behaviour.md`, product docs, `konzept.md` frozen

- **Ticket:** `T-105`, `T-106`, `T-107` — settled in the sprint planning

The project kept `docs/konzept.md` in the rulebook role and listed `docs/behaviour.md` as
deliberately absent. The concept paper grew with every sprint into 1,400 lines of German prose
mixing rules, rationale, history and interpreter structure, so it served neither as a rulebook
`shape` can read whole nor as something a user can learn from. There were no end-user docs at all.

Decided: `docs/behaviour.md` is the rulebook to the workspace schema, an index over one file per
layer in `docs/behaviour/`; `docs/product/` holds the user docs in Diátaxis form — `reference/`
(0 kernel natives, 1 prelude, 2 coreutils, 3 notation modules, 4 ProScript) and `tutorials/`
(ProScript). All new docs are English, following the workspace rule. `docs/konzept.md`,
`docs/proscript.md` and `Projektdokumentation.md` move unchanged to `artefacts/docs-rewrite/` and
freeze with the sprint; 2–3 milestone versions of `konzept.md` from the git history are filed in
the artefacts of the sprints they closed. v1 and v2, the original concepts, stay outside the repo. Keeping `konzept.md` as a
maintained doc next to `behaviour.md` was rejected: two homes for one rule drift.

Consequences: `AGENTS.md`' doc map changes when `T-105` lands; nothing durable may cite the frozen
files afterwards, and `close-sprint` folds into `behaviour.md` from this sprint on.

## 0185 — The ProScript demo is a new, simpler implementation written with the tutorial

- **Ticket:** `T-107`, `T-071` — settled in the sprint planning; amends 0179

ADR 0179 split ProScript into the efficient `proscript.prs` and `proscript-demo.prs`, the latter
being today's source moved and frozen. Today's source carries every workaround of nine sprints and
the full surface; explained top to bottom it took 1,200 lines. A tutorial needs a language a reader
can build in one sitting.

Decided: `T-071` rewrites `proscript.prs` in place; today's source is not kept as the demo.
`T-107` writes `examples/proscript-demo.prs` fresh, smaller than today's surface, step by step
along the tutorial, so every line of the demo is a line the tutorial explains. The demo has its
own Protos test; the efficient source stays the only ProScript programs load (0058 holds).

## 0186 — Protos 1.0 is this sprint; everything else is 1.1+

- **Ticket:** none — settled in the sprint planning

The roadmap held four more sprints before 1.0: compiled bodies, lambdas and types, libraries, plus
the final kernel review. The kernel, coreutils and the Protos tests stand; what was missing for a
version others can use is the efficient ProScript and docs a user can learn from — this sprint.

Decided: 1.0 is the state this sprint closes with, published by `release` after the close.
Compiled bodies (`T-077`), the kernel review (`T-103`), lambdas (`T-050`), user types (`T-061`),
libraries (`T-055`) and the unscheduled refinements move to 1.1 and later. Holding 1.0 for
lambdas was rejected: they extend the language, they don't complete it.

Consequences: the backlog's roadmap is the 1.1+ plan; new feature tickets are welcome again.

## 0187 — An absent optional anchor reparses its slot at the rule's precedence

- **Ticket:** `T-102` — settled in spec-design; an exception to the sprint's no-kernel-changes non-goal

A slot behind a terminal parses at the loosest precedence, since the terminal ends it. ADR 0093
reads a group divergence like an `_opt`, so `run MACRO` beside a slot-led call rule `run A mxmax B`
anchors the shared slot on `mxmax` — optionally — and `run K = 7` takes `K = 7` as the slot, then
execs 7. Parsing the shared slot at the rule's precedence always would break `run 1 + 2 mxmax 4`.

Decided: a slot whose anchor is optional (a terminal-led `_opt` behind it, or a divergence with
a branch that ends there) parses at loosest first; when none of the anchoring terminals follows,
it is reparsed at its rule's own precedence. Fixed in the kernel parser here rather than as a 1.1
ticket, since `T-102` is in this sprint and no ProScript form avoids the shared prefix without a
new call syntax (rejected).

Consequences: one reparse on the miss path only; `local X` and every other optional-anchor slot
follow the same rule.

## 0188 — ProScript strings and chars end at their line

- **Ticket:** `T-101` — settled in spec-design

The string rule `_quote " "` matched the shortest text up to the next `"` anywhere in the file, so
a stray `"` in an unfinished construct paired across lines and through `_unload PROSCRIPT`.

Decided: `"` and `'` literals match up to the next quote or the line end, and only a quote closes
them; an unpaired quote starts no literal and chunks as a plain token. Text spanning lines gets a
form of its own, `"""…"""`, closed by the next triple quote anywhere. Ending an unclosed string
at the line end with an error was rejected: the `"` inside `regex … end` is a legitimate token.
Keeping `"` multi-line and closing `T-101` as a limitation was rejected too.

Consequences: a `"…"` string spans no line break; the tests that wrote one across lines use the
triple quote.

## 0189 — ProScript's operator bodies are raw macros, with no native members

- **Ticket:** `T-071` — settled in spec-design; amends `T-071`'s "What"

`T-071` asked for `+`'s int and float dispatch members with a native body again, which needs a
native value outside the prelude, against ADR 0178.

Decided: ADR 0178 holds strictly. Every ProScript rule is written on core ops with a raw `_macro`
body (one activation, no scope) — `+` included, with no int/float members; sequences keep their
own `+` members. The notations ebnf, regex and numbers stay loaded: they cost ≈25 ms of ≈340 ms,
and `rule ebnf … end` and `regex … end` are surface. Exposing natives under prelude keys, or
ProScript writing `__ARITH__`, were rejected.

## 0190 — `for … of` iterates indices, `for I in N` counts, `switch` chains like `if … else`

- **Ticket:** `T-049` — settled in spec-design

Decided: `for I of S do B` runs I over the indices of S, beside `for X in S` over its elements;
`for I in N` with an int N counts `0 … N − 1`, a dispatch member of `for … in`. `switch V case A
then { … } case B then { … } else { … }` chains its cases on the closing `}` lines like
`if … else`; the first case value `==` V wins, without fallthrough; no match and no `else` yields
NIL. Swapping `in` and `of` as in JavaScript, an index-and-element `for I, X of S`, and a block
of `case` lines in braces were rejected.

## 0191 — Escapes in ProScript strings and chars

- **Ticket:** none — asked for after row 1, settled in the chat; refines 0188

Decided: in `"…"` and `'…'` a backslash escapes the next character: `\n \t \r \0 \\ \" \'` stand for line
feed, tab, carriage return, NUL, backslash and the quotes, and an escaped quote does not close the literal. Any
other escape is a RunError when the literal is read, so a typo never passes silently; keeping it literally was
the alternative and costs the same. `"""…"""` stays verbatim, the form for multi-line text and program source
for `_eval`.

Each quote keeps one lexical rule whose first branch is the escaped form, so a tie goes to it: two extra rules
cost about 11 % on the parse benchmark, since every active lexical rule costs per token. Only a literal with an
escape runs the decoder.
