# Behaviour — the kernel machine

State, tokens, units, values, evaluation, macros and control: what the interpreter does before any
grammar exists. Index: [`behaviour.md`](../behaviour.md).

## State

- The dict `key → value` holds the lasting program state. Beside it runs a stack of frames, one per
  running macro activation plus frame 0 for the top level.
- A frame holds its body, its result register and its environment: a list of namespaces, innermost
  first. The stack itself is not addressable; a program sees a namespace only through the keys in it.
- Two kinds of namespace exist: the slot namespace of a rule or lambda activation holds its slots or
  parameters, a scope holds the `_local`s of a `_scope` macro. Both end with their activation; after a
  rule ran, none of its slots is in the dict.
- A lambda keeps every namespace of the environment it captured alive: reading and writing them after
  their activation ended is defined.
- Every key access — a read, `_store`, `_del`, any op with a target — resolves innermost-out: the
  innermost namespace holding the key, else the dict. An undeclared write lands in the dict, or in an
  outer local of that name.
- Resolution is dynamic: a stored helper sees the namespaces of whoever calls it. A computed key named
  like a slot of a running rule hits that slot.

## Execution

- The whole source is tokenized first, under the lexical rules in force when it is read. Then frame 0
  loops: parse the next unit under the current grammar, evaluate it at once.
- A unit cannot change its own parse: a grammar change takes effect from the next unit. Unit *i* may
  install the rule unit *i + 1* needs.
- A change to the lexical rules re-chunks the unread rest of every source text being driven on the
  stack; text already read, a captured macro body included, keeps its chunking.
- The top level reads each unit once, in reading order; no unit is reached twice.
- Whether a source parses depends only on the grammar version in force, never on the dict: a bare
  identifier parses as a place without a lookup, sorts are bind guards, rule bodies are captured when
  the rule is built.
- The interpreter never transforms code statically; macro operands are observable as data.

## Tokens

- Without a lexical rule, a token is a run of non-whitespace. A chunk is a number when it is `digit+`
  and fits an int, else a word — never an error. Every other literal form is grammar
  ([parsing](parsing.md#lexical-rules)); the tokenizer cannot fail.
- A line break between tokens is a token of its own (the newline token); a line break inside a token's
  text counts the lines of the following tokens on.
- Every token carries its exact raw text, the separator before it (whitespace and discarded trivia),
  its line and the name of its source. Error positions and `_cap` read them.
- A string driven by `_eval` and every REPL input are tokenized under the rules in force when they are
  read.

## Units

- A unit is a maximal parse, not a line. The line break ends it only by default:
  - something still open (a missing operand, a pattern waiting for its next terminal) → the unit runs
    on over the line break;
  - nothing open → a complete parse ends at the line end; `foo` and `- 1` on two lines are two units.
- A gate that may decline — a slot-led `_opt`, an adjacent `_rep` iteration — does not look across a
  line break; a terminal-led gate does. An adjacent `_rep` that a terminal must follow may cross it, and
  so may a slot-led `_opt` with a FOLLOW of its own: a terminal must still come, so the construct is
  open.
- Inside an open construct the next line resolves in this order: a continuing operator that binds
  here; the terminal an enclosing pattern waits for; a led rule on the newline head.
- The newline terminal of a pattern is the string `EOL`. The end of input counts as a line end: an
  `EOL` terminal matches there without consuming anything.
- No set of separator tokens exists: where a unit ends follows from precedence and from what each rule
  still needs. A comment is trivia and never reaches the parser; a line break inside one is no newline
  token.
- A unit holds one expression: a token left behind a complete parse on the same line is a ParseError,
  unless it is the stop terminal of the body the unit stands in.
- A body parses unit by unit with the same reader as frame 0, so a line break inside a body closes a
  unit exactly as on the top level.

## Values and types

- Every value is an ordinary dict value: storable, assignable, deletable.
- `_typeof V` yields a small int id per value form:

  | Id | Form | Note |
  | --- | --- | --- |
  | 0 | nil | the default value |
  | 1 | place | a key plus an index path |
  | 2 | macro | a token body plus its captured grammar |
  | 3 | pattern | first-class |
  | 4 | nonterminal | a slot value, what `_bind` yields |
  | 5 | int | 63-bit |
  | 6 | float | |
  | 7 | char | a Unicode scalar value |
  | 8 | rule | a syntax or lexical rule, active or not |
  | 9 | native | runs only as a rule body or through `_apply` |
  | 10 | lambda | parameter names, a body macro and a captured environment |
  | 16 + e | sequence | element id e; 16 any sequence, 23 a string |

- A string is no type of its own: it is a sequence of chars. A sequence is element-typed and
  recursive (a sequence of sequences is writable); the element type sits on the value, so the empty
  sequence and `[72 105]` versus `"Hi"` stay distinct.
- Value semantics: `_append` yields a new sequence and leaves its operand unchanged; `a = b` shares no
  mutable state. A shared, mutable sequence is a key holding a place.
- A place in value position reads through: the key's value, then the index along the path.
- A place does not outlive the namespace of its key: when a scope or rule activation ends with a place
  with a non-empty path into its own namespace, the result is read through first. A dict entry never
  holds a place with a path.
- `struct` is no value type: a field is a grammar rule from a name to an index over a sequence.

## Evaluation

- Each unit is first parsed completely, without side effects — no slot is written, nothing is
  evaluated, a discarded `_opt`/`_rep` path calls nothing — then evaluated.
- Evaluation is post-order: every bound slot's child is evaluated first, all of them are coerced
  (dereferenced) before any of them is stored, then the slots are bound in a fresh namespace and the
  rule body runs. `x + ACC` binds the old value of `ACC`; a rule with slots `A`/`B` swaps correctly on
  `B <+> A`.
- Two activations of one rule share nothing: a recursive call does not overwrite its caller's slots.
- Operands are evaluated left to right; an effect op's target before its value.

### Result register

- Every frame keeps a result register that each unit's value overwrites, unless that value is nil:
  the last unit that has a value wins. A body in which nothing yields a value reduces to nil.
- The rule holds in macro frames and in frame 0 alike. A comment forms no unit; a rule-building line
  has a value, the rule.

### Bind coercion

- A slot of sort `place` binds the place unread (lvalue); any other value is a RunError
  `expected a place, got a SORT`.
- A slot of sort `nil` (the default) reads the place through when it binds; an undefined key is a
  RunError.
- A rule expression has no static sort: it may yield any value, a place included, and the bind decides
  at run time. `1 + 1 = 5` is a RunError, not a ParseError.
- The static guard judges only a literal and an inline build, whose sorts are evident.

## Macros

- `_macro … _end` yields a macro: the raw, unevaluated token body plus the grammar version it captures.
- An inline literal — `_macro … _end` as an operand — captures the grammar its text was parsed under;
  it is built once, on first evaluation, and keeps its identity however often its site runs. An
  executed definition (`M = _macro … _end`) captures the grammar in force when it runs; each run makes
  a new value.
- A body parses while it runs, one unit after the other, like the top level. Unit *n* sees the capture
  plus every grammar change made since this activation began — by the body itself or anything it
  called. A rule installed elsewhere after the capture stays invisible for the whole activation.
- A parse error in a body surfaces at its first activation, after the units before it ran; a body
  never activated reports none.
- Parses are cached per macro value and position; a unit parsed after a grammar change of its own
  activation is not cached and parses again on every activation.

### Activation

- Activating a macro (by `_exec`, as a loop or branch body, or as a rule body) pushes a frame, runs the
  body's units in order and pops it; the result register is the value. `_exec` is a call, not a splice.
- The new frame's environment:

  | Activation | Environment |
  | --- | --- |
  | as a rule body | the activation's slot namespace in front of the body's call site, else the caller's environment |
  | a lambda, by `_apply` | a fresh parameter namespace in front of the captured environment |
  | a macro with a call site | the environment of that site |
  | a macro without one | the caller's environment |
  | `_eval` of a string | empty — a nested top level |

- A macro gets a call site when it binds through a slot that is not raw: the caller's environment at
  that moment. It keeps its first site when passed on; `_store`, `_local` and `_rule` drop it. A stored
  macro is therefore a helper that runs in the activation calling it; a rule body runs in its own.
- A `_scope` macro opens a fresh scope for its `_local`s on every activation, on top of that
  environment.
- A rule whose body is a native reduces without activation: its slots bind, then the native runs on
  their values — no frame, no namespace, no depth count. A native outside a rule body and `_apply` is a RunError.
- A rule or lambda body of exactly one unit, without a scope, reduces without a frame: its slots bind in
  a fresh namespace, then the unit runs in the caller's frame with that namespace in front of the body's
  site or the caller's environment. Resolution, capture, places and the depth count are those of a frame
  of its own; the frame chain of a RunError names none for it.
- Frames carry no instruction pointer and no labels; nothing can be jumped to. Recursion is an ordinary
  call: a rule body sees its own rule, a stored macro calls itself through its key by `_exec`.
- The depth limit counts activations, frameless single-unit ones included; a RunError names the frame chain (`in macro#1 (line 197) <-
  macro#2 <- top-level`).

## Control

- `_while K M` activates M while the key K holds a non-zero number; K is read again before every
  iteration, so the body ends the loop by writing it. Each iteration is one activation; the loop
  yields nil.
- `_if V M1 M2` activates M1 when the number V is non-zero, else M2; M2 may be `NIL`, which yields nil.
  A non-number V is a RunError. The branch's result is the result.
- `_sign N` yields −1, 0 or 1; NaN is a RunError. Every comparison of a surface layer stands on it.
- Recursion with a stop condition sits in a branch: the recursive `_exec` in the first macro of an
  `_if`.

### Non-local exit

- `_catch T M` activates M like `_exec` and yields its result; when a `_throw` to an equal tag unwinds
  to it, it yields the thrown value instead. The innermost matching `_catch` wins.
- `_throw T V` unwinds to the innermost `_catch` with an equal tag, popping every frame it leaves;
  their scopes close, dict writes and activations made in them stay. Without a matching `_catch` it is
  a RunError at the throw.
- `_catching K M` yields M as a catching macro: each activation opens a fresh scope, declares K in it
  with a fresh tag (`"catch#1"`, `"catch#2"`, …) and yields a throw to exactly that tag as its result.
- Tag equality: numbers and chars by value, strings and lists element by element, `NIL` equal to
  `NIL`, a place by key and path, a macro by body identity, a rule and a lambda by identity, patterns and
  nonterminals physically. Values of different sorts are never equal.
- A throw leaves frames only upwards and reaches no unit twice.

### Errors are throws

- Every kernel error — RunError, ParseError, BuildError, LexError, the depth limit included — is
  thrown to `ERROR` as `[KIND, MESSAGE, WHERE]`: three strings; WHERE is ` (line N in SRC)`, for a
  RunError followed by the frame chain.
- N and SRC are those of the running unit of the innermost frame 0 — the user's line, also when the
  error comes from a rule body; a ParseError at a known token takes that token's line.
- A throw to `ERROR` nobody catches ends the run through the fallback printer: a triple prints as
  `KIND: MESSAGE WHERE`, any other value as `RunError: uncaught throw to ERROR: VALUE`.
- After a caught error the program runs on at the catching frame.

## Driving text

- `_exec M` activates a macro; nil is a no-op, so a rule may `_exec` an absent optional slot; any other
  value is a RunError.
- `_eval TEXT NAME` drives TEXT as a nested top level: tokenized, then parsed and evaluated unit by
  unit under the current grammar; its value is the stream's result register. It has no capture and no
  namespaces: the text sees only the dict, also from inside a rule, and writes to it. NAME names the
  stream; relative paths in it resolve against its directory.
- Dict, grammar and identity counters are shared, not stacked: what driven text installs holds for the
  following units of the caller. Driving a text twice runs it twice.
- A relative path resolves against the directory of the file whose stream is being driven; without a
  file behind the stream (the REPL), against the working directory.
