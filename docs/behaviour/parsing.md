# Behaviour — the parsing layer

Grammar, rules, patterns, slots and lexical rules: how a program grows its own syntax. The words that
build them come from the [prelude](prelude.md). Index: [`behaviour.md`](../behaviour.md).

## Grammar and rules

- The grammar is one persistent, versioned map of rules. Every `_activate`/`_deactivate` makes a new
  version, in force from the next unit; old versions stay valid, so a macro's capture never changes.
- A rule is a value. `_rule P PATTERN BODY` and `_ruleright P PATTERN BODY` (left- and
  right-associative) and `_lexrule`/`_lexsplit`/`_lexskip` build an **inactive** rule and yield it; a
  defect in pattern or body is a BuildError already there. Its identity comes from the clock that counts
  grammar versions; dumps show it as `rule@vN nud|led "HEAD"` or `lexrule@vN token|split|skip [ … ]`.
- A precedence is a non-negative int; a negative one is a RunError.
- Building a rule resolves its body to the macro value then: rebinding the name later changes no built
  rule.
- A rule body sees its own rule: its private copy of the macro captures the macro's grammar plus the
  rule itself, never a rule installed elsewhere later. A body therefore parses calls of its own rule at
  any depth, and recursion needs no declaration; an older rule of the same head is out of its reach
  through surface syntax.
- `_activate R` installs a rule or a list of rules in list order and yields R. A rule already active is
  a RunError, checked for the whole operand before anything installs.
- `_deactivate R` makes a version without exactly these rules and yields R; a rule not in the current
  grammar is a RunError. A deactivated rule can be activated again with the same identity.
- In the live grammar a rule is as old as its activation: the last activated shadows.
- A grammar change is global: it reaches every body running on the stack — the changing one and all its
  callers — each from its next unit. A removal also hits callers that still need the rule.
- An activation lives as long as its scope: the innermost scope open at `_activate` (slot namespaces are
  skipped). When that scope closes, normally or because an error unwinds through it, each of its rules
  still installed is taken back like `_deactivate`, and an older rule it shadowed holds again. Without an
  open scope (frame 0, a top level driven by `_eval`) an activation is permanent.
- A grammar value is a rule or a flat list of rules, active or not; any other element is a RunError. An
  op taking one (`_bindin`, `_parse`) reads under exactly these rules: within the list the rule built
  last shadows, whatever its position. No value holds a snapshot of the live grammar.

## Heads and groups

- nud or led follows from the pattern's first element: a nud rule starts with a terminal, a led rule
  with a slot and then a terminal. A pattern led by `_opt`/`_rep` has no head and is a BuildError.
- Rules with the same head and role form a group. The parser walks their patterns in step: what is
  equal (same terminals, slots of the same mode) it parses once; where they diverge, one token decides —
  a terminal before the slot-led rest, that before the pattern end. The grammar stays LL(1).
- The same shape is a redefinition: the younger rule shadows the older one, and every older one the
  parser cannot tell apart from it (two slot-led rests, an `_opt`/`_rep` at the fork, a terminal opening
  two different elements, a shared slot with a different slot precedence). Deactivating the younger
  brings the older back.
- A led group folds at its highest precedence; when the rule actually chosen binds looser than the
  context demands, that is a ParseError, not a silent reparse.
- Same shape, different slot sorts: a dispatch group. The rules parse together and choose at bind time,
  on the values: the youngest candidate whose sorts accept all values wins; none is a RunError
  `no rule "+" for (int, list): …`. A younger rule shadows an older one only when it covers it slot by
  slot (raw and `nil` cover each other and every sort, a sort itself, `seq` every sequence) or differs in
  precedence or associativity. A literal a candidate's sort rejects drops it at parse time; a ParseError
  only when all reject it.
- A group change on the live grammar steers chunking of unread text, never a body's parse: captures and
  their caches stay valid.

## Precedence and anchors

- A slot directly followed by a terminal, or by a terminal-led `_opt` or `_rep`, parses at the loosest
  floor (−1), so it takes every operator; `_opt X _rep , X _end _end` takes a full expression as its first
  element.
- A juxtaposed operand — not separated by a terminal from what follows — parses at the tightest
  ceiling: one nud atom, no led rule folds. This holds for a slot-led `_rep` element, a kernel op's
  operands (`_add A B`), the elements of `_pattern` and the arguments of `_rule`. Nesting stays free:
  a nud is entered whatever the precedence, so `_store K _add A B` and `_len s + 1` parse; a surface
  led operator in operand position needs `( )`.
- A `_rep` element takes its precedence from its separator: terminal-led body → loosest (`[ 1 + 2 , 3 ]`),
  slot-led body → tightest.
- A slot ends before the next token when that token is one of its anchor terminals, even if it has a led
  rule. A slot's anchors:
  - the terminal right behind it;
  - behind it a terminal-led `_opt`: its lead terminal plus the anchors of what follows the `_opt`;
  - behind it an `_alt`: the leads of all branches, with an empty branch plus the anchors behind it;
  - behind it a `_rep`: what follows the `_rep`;
  - at the pattern end: the FOLLOW of the enclosing `_opt`/`_rep`; on the top level none;
  - for a slot a group shares, with tails diverging right behind it and none slot-led: the union over
    the branches.
- A slot followed by a slot or a slot-led `_opt` has no anchors of its own. Only the innermost open
  slot's set stops a fold; a nested slot without a set inherits it; a slot with its own set (a
  bracket's content up to `)`) shadows the outer one, so `( a = b )` still assigns. A unit at body level
  sees no enclosing set.
- Only a mandatory anchor (a plain terminal, the FOLLOW of an enclosing `_opt`/`_rep`) keeps the unit
  open over a line break. An optional one (a terminal-led `_opt`, a group divergence, an `_alt` with an
  empty branch) stops folds but leaves the line break a unit boundary: `if c then M` and `++ k` on the
  next line stay two units.
- A slot whose anchor is optional, when none of its terminals follows, is parsed again at its rule's own
  precedence: `run K = 7` assigns beside a slot-led `define A mxmax B`, `run 1 + 2 mxmax 4` still binds
  `1 + 2`.

## Patterns

- One pattern value serves both layers: `_pattern`, `_opt`, `_rep`, `_alt`, `_cap`, `_notword`,
  `_chars`, `_notchars`, `_till` all yield a pattern (`_typeof` 3), and a pattern or a list of patterns
  splices into any other. The rule constructor decides the layer and rejects with a BuildError what its
  layer does not know: `_chars`/`_notchars`/`_till` and `BOL` under `_rule`; a slot or `_notword` under a
  lexical constructor. Every FOLLOW, gate, `_rep` and `_alt` check runs when the rule is built.
- A pattern element is an operand like any other, and its value decides the element: a string is a
  terminal, a nonterminal (from a slot word) a slot, a pattern or list splices. A terminal is its name;
  `_word foo` yields the same string in every position.
- Sub-patterns close with `_end`, keeping `[`/`]` free as surface terminals.

### FOLLOW

- The gate of a sub-pattern is its FOLLOW, a set of terminals. Behind a sub-pattern it holds: a
  following terminal; the leads of a following `_alt`, plus the FOLLOW behind it if it has an empty
  branch; through a `_rep`, its leads (if terminal-led) plus what follows it; at the pattern end, the
  FOLLOW of the enclosing rule or slot position — missing (unit end), the gate reads "unit not
  exhausted".
- A slot, a slot-led `_alt` or an `_opt` at that position makes the FOLLOW undecidable: a BuildError.
  The FOLLOW inherits across the slot boundary from the enclosing rule.

### `_opt`

- Optional, LL(1), no backtracking. A terminal-led `_opt` gates positively: taken when its lead terminal
  is next. A slot-led one gates negatively: taken when a next token exists and is not in the FOLLOW.
- Not taken, every slot in it binds nil, a `_collect` slot the empty sequence, consuming nothing.
- An `_opt` led by an `_opt` or `_alt` is a BuildError.

### `_alt`

- Each operand is a branch; a branch of several elements is a `_pattern … _end`; an `_alt` branch is
  flattened; at least two branches.
- Choice, in order: a terminal-led branch whose lead is next (across a line break, as `_opt`); else
  the slot-led branch when the slot gate admits the next token against the `_alt`'s FOLLOW; else the
  empty branch; else a ParseError naming the expected leads.
- Allowed: terminal-led branches with distinct leads, at most one slot-led, at most one empty. Two
  branches with one lead, two slot-led, two empty, a branch led by `_opt`/`_rep`/`_alt`, and a
  `_bindbody`/`_bindin` in an `_alt` are BuildErrors.
- The slots of branches not taken bind nil or the empty sequence. An absent slot never overwrites a
  present one of the same name in one match (also for `_opt`); of two present scalar slots the last
  wins.
- In a group an `_alt` is a gated element like `_opt`: two rules diverging on an `_alt` collide; two
  `_alt`s are equal for the parser when their branches are, in order.

### `_rep` and `_collect`

- `_rep … _end` matches its body repeatedly until a token of its FOLLOW is next; at the end of the
  pattern, until the unit ends. Two adjacent `_rep`s are allowed when the second is terminal-led or led
  by an `_alt` of terminal-led branches only.
- The body needs at least one collect slot; each iteration must consume a token. An `_alt`-led body
  gates on its lead set when all branches are terminal-led, else like a slot-led body; with an empty
  branch it is a BuildError.
- `_collect S` marks the slot S as collecting: across iterations its values build a sequence whose
  element sort the inner slot word decides (0 iterations → the empty sequence). `_collect` nests:
  `_collect _collect _bind X` collects a sequence of sequences. A plain `_collect _bind X` is
  unconstrained — an element may itself be a sequence, so a list rule nests in itself. A string is
  `_collect _bindtype _T_CHAR X`.
- The body may hold an `_alt` and an `_opt` with collect slots; each iteration appends only the present
  ones; collect slots sharing a name collect into one sequence in iteration order.
- A `_rep` nests: per outer iteration an inner `_rep` contributes, per collect slot, the sequence of its
  matches. A body-final slot or `_rep` of a terminal-led body stops at the stop and at the body's own
  lead.
- Outside a `_rep`, a present collect slot binds a one-element sequence (an absent one in an `_opt` the
  empty sequence). Several bindings of one name concatenate in pattern order. A name bound both by a
  collect and a scalar slot is a BuildError.
- On a body slot (`_bindbody`, `_bindin`) `_collect` collects once and raw; a second `_collect` there,
  and `_collect` before a non-slot, is a RunError.

### `_notword`, `_cap`

- `_notword W` — W a string or a non-empty list of strings — matches one token equal to no terminal in W:
  any number, any word outside W, a line break unless `EOL` is in W; never the end of input; it binds
  nothing. As the lead of an `_opt`/`_rep` body it gates on that test, and the FOLLOW behind it must lie
  in W. As an `_alt` lead the leads of all terminal-led siblings must lie in W, and no other branch may be
  `_notword`- or slot-led. Behind a slot it anchors it with "not in W". As a rule's first element it is
  a BuildError.
- `_cap X P` binds X to the exact source text of the tokens P matched: from the first token's raw text to
  the last one's, with the separators between, without edge whitespace; a line break contributes `"\n"`.
  P matched nothing → `""`; in a branch not taken → nil. A `_cap` in a `_rep` is a BuildError. A nud's
  head may lie in a `_cap`, a led rule's leading slot may not.

## Slots

- A slot's sort is a property of the rule, spelled by the slot word at its position in the pattern; one
  key may carry two sorts in two rules.

  | Word | Sort | Deferred | Binds |
  | --- | --- | --- | --- |
  | `_bind X` | nil | no | the value, read through once |
  | `_bindtype T X` | the sort id T names | no | T a `_typeof` id (the `_T_*` keys); an unknown id is a RunError `_bindtype: no type id N` |
  | `_binddefer X` | macro | yes | the parsed slot, unevaluated |
  | `_bindbody X` | macro | yes | a sequence of units, extent by token balance |
  | `_bindin G X` | macro | yes | as `_bindbody`, its content re-chunked and parsed under the grammar G |
  | `_bindraw X` | raw | no | without coercion: a bare word as its place, a value as itself |

- Sort ids: `int` and `float` take exactly an int or a float, a key read through, without promotion;
  `char` takes a char or converts an int in the scalar range; 16 takes any sequence and keeps its element
  tag; 23 a string.

### Deferred slots (`_binddefer`)

- The slot parses normally — precedence sets its extent — but binds the consumed tokens as a macro body.
  An explicit `_macro … _end` passes through unchanged. The rule body decides whether and how often it
  runs: short-circuit `and`/`or`, a `while` condition read anew per iteration.
- A rule body that reduces to exactly the deferred slot's key lifts the slice as a macro in expression
  position.
- The leading slot of a led rule cannot be deferred, and `_binddefer` inside `_rep` is a BuildError.
- A deferred expression runs at its call site: it sees the variables beside it in the source, not the
  slots of the rule running it.
- A deferred slot as the last pattern element parses at the rule's precedence; followed by a terminal it
  parses at the loosest floor up to its anchors.

### Body slots (`_bindbody`)

- The slot binds a sequence of units. Its extent is a token balance, never a parse: the terminal before
  it in the pattern raises the depth, the one after it lowers it, and that one at depth 0 ends the slot.
  With `_end` as the stop, every word that closes with `_end` (`_macro`, `_pattern`, `_opt`, …) raises
  the depth.
- A stop terminal must exist; in `_opt`/`_rep` there is none, so the mode is forbidden there.
- The content is not parsed when read: it parses unit by unit when the macro runs, so it may use syntax
  defined earlier in the same body. The balance counts tokens as the host cuts them: a `}` inside a
  string literal does not count.
- A body slot is a slot: its stop terminal is inherited by a nested final `_opt` like any FOLLOW.

### Slots under another grammar (`_bindin`)

- `_bindin G X` reads its content under the grammar value G, evaluated when the pattern is built. It
  shares the rules of `_bindbody`: a terminal before and after it, not in `_opt`/`_rep`/`_alt`, not the
  leading slot of a led rule.
- Extent: the token balance over the host's tokens, never how the content parses.
- Re-chunking: the slice's text (each token's separator and raw text) is tokenized again under G's
  lexical rules only, without them under the default chunking. Tokens keep their real line and source.
- The grammar inside the slot is G plus the rule whose pattern holds the slot (in a shared group prefix:
  the candidates), so a sub-language nests in itself; no host rule holds inside it.
- Binding: a macro over the re-chunked tokens, capturing the slot's grammar, parsed when it runs.
- A `_collect` binding (for `_bindin` and `_bindbody`) parses the content during the outer parse as a
  sequence of expressions, each a maximal parse at the loosest floor, line breaks between them skipped;
  at bind time each is evaluated in order without dereference, and X binds the list.
- Two rules sharing a `_bindin` slot collide unless they share the same G (physically the same list) and
  the same FOLLOW of the slot.
- The slice is chunked by the host first: host trivia holds inside it, so a `/*` in a section can open a
  comment that swallows its closing terminal. A comment inside the slot is one only when G carries a
  trivia rule.

## Lexical rules

- `_lexrule P ACT` (a token rule), `_lexsplit P ACT` (a token rule that also claims every position it
  matches at) and `_lexskip P` (trivia) build inactive rules; ACT is a macro or `NIL`.
- P is a regular pattern over chars: `_chars S` (one char of S), `_notchars S` (one non-whitespace char
  outside S), a string as a char sequence, `_opt`/`_rep`/`_alt`, `_cap`, and:
  - `_till P` — the shortest run of any chars (whitespace and line breaks included) up to the first
    position where P matches; P itself is not consumed; no such position kills the path; may match empty.
  - the one-char string `EOL` — a zero-width line-end anchor before a `\n` or at the end of text; a longer
    string with `\n` stays a char sequence. `BOL` — a zero-width line-start anchor at the start of text or
    right after a `\n`. Neither inserts text.
- Whitespace only explicitly: `_notchars` never matches whitespace; a pattern crosses it only through a
  `_chars` naming a whitespace char.
- Matching runs without backtracking over position sets; per end position the first path wins — `_opt`
  prefers taking, `_rep` is greedy, `_alt` prefers its first branch.
- BuildErrors: an empty `_chars`/`_notchars` string, a `_cap` in a `_rep` or in a `_till` argument, a
  `_rep` whose body can match empty, a pattern that can only match empty, any syntax-layer element.

### Lexing

- At every token start the trivia rules are tried first: the longest trivia match wins (on a tie the
  youngest), its text is discarded into the next token's separator, and the search starts again behind
  it.
- Then compete: the default chunk — the run of non-whitespace up to the first claimed position or the
  first start of a trivia match — and every token rule that matches here. The longest match wins, on a
  tie the youngest rule; the default chunk counts as the oldest candidate.
- A `_lexsplit` claims every position it matches at: there the default run ends, and no older rule may
  cover that position. A `_lexrule` competes only at the token start, so a number rule leaves `x3`,
  `2nd`, `3abc` alone where the default run is longer.
- A trivia start ends a default run but cuts no rule match: `"a // b"` stays a string. No claim cuts a
  trivia match. A trivia match makes no newline token; a `\n` in it counts lines. A trivia rule ending at
  the `EOL` anchor leaves the line break to the tokenizer.
- A rule that finds no closing delimiter does not match; the chars chunk as without it, and the parser
  reports the error.
- A token's raw text may contain whitespace; only a line break between tokens is a newline token.

### Actions and literals

- A token rule's action runs at parse time, not when chunking: for a word token in nud position that has
  no nud rule of its own and was cut by this rule. Its macro gets one binding per capture, and its result
  replaces the word as a literal.
- An action yielding nil or the token's raw text declines: the word stays a word. Any other value, a
  different string included, is the literal. The result is remembered per rule and text. An action is
  pure: it computes from its captures only.
- A rule without an action cuts only.
- An absent capture (in an `_opt`/`_alt` branch not taken) is nil and never overwrites a present one of
  the same name.
- Literal syntax is grammar: no char is reserved by the interpreter, and the kernel knows no quote. A
  string literal is a token a lexical rule cuts and an action makes a string; a comment is a trivia rule.

## Reading strings at run time

- `_match L S` — L a lexical rule: matches L against all of S and yields the action's value, or S when L
  has none or its action yields nil. Without a full match it throws a ParseError to `ERROR`.
- `_parse G S` — G a syntax rule or a list: S is chunked under G's lexical rules, parsed under exactly G
  and evaluated like the content of a `_collect _bindin` slot; the result is the list. A parse error throws
  a ParseError to `ERROR`; an error from an action or the evaluation passes through.
- The wrong kind is a RunError naming the word (`_match: expected a lexical rule, got a rule`).
- `_parse` and a `_collect _bindin` slot parse everything up front under one fixed grammar: a grammar
  change by one value reaches none of the others. `_eval` drives a live top level instead.
