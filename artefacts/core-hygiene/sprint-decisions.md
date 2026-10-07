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

## 0090 — A bind step reads every operand before it writes any slot

- **Ticket:** `T-034`

The §4.2 aliasing invariant held for flowed values only. A bare identifier evaluates to a `Key`
and was dereferenced by `coerce` in the write loop, interleaved with the sibling stores — so
`B <+> A` into slots `A`/`B` printed `2 2`, and every rule author had to follow the ACC/OP rule
(never use a slot key as a bare operand of an expression that binds it), with `TEMP` rescues in
ProScript's `<=`/`>`.

Decided: a bind step runs in three phases — evaluate every slot node, coerce every result (the
deref of a bare key happens here), then store. The authoring rule and the rescues are gone;
konzept §4.2 states the invariant without the caveat. Dereferencing each key operand at its own
evaluation (left to right, interleaved with nested rule evaluation) was the alternative; it
would also change what a key operand sees after a sibling's nested activation clobbered it,
which is activation sharing, not this step, so the deref stays after all evaluation.

Corpus shift: only `TEMP` residue in five `out.dict` dumps and the prelude text in
`word-selfload`; no `out.trace` moved. Two activations sharing one set of keys stays as it was.

## 0091 — A char is its own scalar value; kernel arithmetic is permissive, float contagious, otherwise left-determined

- **Ticket:** `T-020` — revisits ADR 0039

ADR 0039 gave `char` a name but not a type: a char was an int, so a lone char printed as `72` and
`_typeof` could not answer its reserved id 7. Keeping that and adding a display hook later
(`T-036`'s `_str`) was weighed and rejected: the hook would receive a bare `72` with the "this was
a char" information already gone. Representation is the kernel's job even in the minimal-kernel
direction (`T-036`: mechanism down, policy up); syntax (a char literal) and meaning (what `+`
does) stay grammar. Dropping `TChar` entirely fails ADR 0037 — an empty string must stay
distinguishable from an empty list.

Decided: `num` gains `Chr` beside `Int`/`Flt`; `coerce TChar` converts an in-range int to a char,
so programs that write codepoints keep working. Kernel arithmetic accepts every scalar; what `+`
means and whether it is allowed is the language's call. Result form: float is contagious,
otherwise the left operand decides (`c + 1` is a char, `sum + c` an int — the accumulator's form
stays stable). Purely left-determined was the first preference but truncates `2 - 2.5` to `0`,
which breaks ProScript's `_sub`-based comparisons; "char always decays to int" forces a `_char`
re-wrap on every char computation. `T-039` is neutral here: it moves where a literal is
recognised, not what arithmetic does with it.

## 0092 — The core spells empty sequences as preset keys and casts with `_char`; concatenation is grammar

- **Ticket:** `T-015` (with `T-019` consuming it)

The core had no spelling for an empty sequence, no char cast, and `_append` takes one element.
For the empty sequence, `_empty <bindkw>` (the sort vocabulary of ADR 0065) was weighed against
preset keys; preset keys need no new instruction and cover the two sorts a hand-written program
starts from — `EMPTY_STRING`, `EMPTY_LIST`, ordinary overwritable values like `EOL`. Rarer empty
sorts still come from `_collect`.

`_char` joins `_int`/`_float` as a cast (int, float, char, or a one-char string → char).

No concatenation instruction: overloading `_append` on a sequence operand cannot work, since a
`listof nil` accepts any value as an element; and a native `_concat` would not beat a loop
asymptotically — the persistent map inserts each element at O(log n) either way. Only a
different representation (rope, RRB vector) gives sub-linear concat, which is a separate
question. So concatenation is written in ProScript as a loop over `_append`, which preserves the
left operand's element tag by construction.

## 0093 — Rules sharing a head form a group, chosen LL(1) where their patterns diverge

- **Ticket:** `T-041` (with `T-040` building on it) — supersedes 0062

ADR 0062 recorded that one led rule per token is reachable: a second rule on `[` deletes the getter,
so ProScript writes lists with `a ( i ) = v`. ADR 0067 then dropped the only remedy on the table,
PEG ordered choice, because backtracking costs the LL(1) property. Overloading itself was never
weighed — only backtracking.

Decided: rules with one head and role form a group. Same shape for the parser (terminals,
structure, slot mode and collect — not slot names or types) is a redefinition and the youngest
shadows, as before; a different shape joins. The parser walks the active group in lockstep and
chooses where the patterns diverge, with the gates `_opt` already has (terminal by the next token,
end vs rest as a terminal- or slot-led `_opt`). Two rules that can never be told apart
*conflict*, and the younger wins: it shadows every older rule it conflicts with, so the active
group is always decidable and `_unrule` brings the shadowed rules back. A slot shared right before
the divergence is anchored for the whole group the way an `_opt` would anchor it — led by
terminals and the pattern end, it parses as before a terminal — so `if C then T` and
`if C then T else F` coexist exactly as the single `_opt` rule did.
A led group folds by its highest precedence; a chosen rule whose own precedence does not exceed
the context is a ParseError (`x + a [ i ] = v`) — the one way to give the getter (92) and the
setter (45) their own precedences without backtracking. Same precedence for a whole group was
simpler but rules out the motivating case; folding by the maximum without the veto parses
`x + (a [ i ] = v)` silently.

Conflicts were first meant to be BuildErrors. `examples/brainfck.prs` showed what that forbids: a
DSL taking over a head (its `_unit` `-` and `[` against ProScript's prefix minus and list literal)
— and deferring the check to parse time would not help, since the BF text hits the ambiguity at
once, or worse, the gate would silently read `- +` as a negation. A strict variant (every clash an
error, takeover only through `_unrule`) costs every DSL a dependency on the host language's rule
names; it stays available as a tool instead: ProScript collects its rules and `UNLOAD_PROSCRIPT`
removes them, for a DSL that wants only its own syntax. Silent shadowing — of the same shape or on
conflict — also keeps re-running a definition harmless (`import` twice). Whether a conflict-shadow
should warn is a new principle — the interpreter has no diagnostic channel — and is `T-042`.
Compound lvalues (`a [ i ] ++`, `m [ i ] [ j ] = v`) are not solved by this and stay
`T-014`.

## 0094 — A rule needs a head terminal

- **Ticket:** `T-023`

A `_rep`/`_opt`-led pattern has nothing to key the nud table on. The alternative was a third rule
role that owns a whole unit, tried before the Pratt loop. It has no consumer: `examples/brainfck.prs`
gives each token its own `_unit` rule, and a construct that needs the whole line as one list can
put a head terminal before a `_bindbody`. The role would also need its own arbitration, an answer
to how a program leaves it (every later line belongs to it, `_unrule` included), and a relation to
body level and `cap`. `T-039`'s number rule is no case for it either — that is a nud at an
expression position found by token class, not a unit owner.

Decided: every rule has a head terminal, stated as law in konzept §3; the BuildError names both
ways out. The unit role stays a Draft (`T-043`) until a program needs it.
