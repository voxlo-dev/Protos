# Decisions — sprint live-bodies

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0108 — A body parses unit by unit under its snapshot plus its own changes (T-004)

- **Ticket:** `T-004`, settled in the sprint planning

**Forces.** A body is parsed whole at first activation under its frozen `cap` (ADR 0031, konzept
§5.2), so a rule installed inside a body never reaches the body's later lines. The ticket
originally proposed a dynamic grammar: the current grammar at activation, held in a cache keyed by
the global grammar version. That would bring back the invalidation machinery ADR 0030 removed. It
would also let a later user rule silently change what a library body means.

**Decided.** Variant A. A body starts from its `cap`, the snapshot at its definition, and parses
one unit at a time. Each unit sees `cap` plus every grammar change that the body's own activation
has made so far, including changes made by callees. A rule installed elsewhere after the snapshot
stays invisible. The grammar stays lexical, so no global invalidation is needed. A body that changes
no grammar parses exactly as it does today, and its parse can be cached as today.

**Consequences.** Parse and eval interleave inside a body: a parse error in unit *n* surfaces
after units 1…*n*−1 have run, as at the top level. A body that changes the grammar on every
activation needs a cache keyed by what those changes are, not by a version number alone.

## 0109 — Grammar changes stay global; local functions clean up with `_unrule` (T-052)

- **Ticket:** `T-052`, settled in the sprint planning

**Forces.** "A change applies only inside this body" cannot be taken literally. Rules are installed
by helper macros (`DEFINE_M` → `_register _rule`), which are bodies themselves, so a per-body rule
would trap every `define` inside `DEFINE_M`. A grammar scope marker, analogous to `_scope`, would
fix that at the cost of new frame state.

**Decided.** There is no grammar scope. `_rule`/`_unrule` keep writing the one global grammar, and
a function that defines a local helper removes it with `_unrule`. Under ADR 0108 the leak is
nearly invisible. Callees parse under older snapshots and never see the helper. A recursive outer
call shadows the helper and removes exactly its own rule. The helper keeps its rule through its own
recaptured snapshot. Only driven text and macros built while the outer function runs can see it.

**Consequences.** Cleanup is manual, and a RunError leaves the rule installed. `define` must yield
its rule, and ProScript's `PROSCRIPT_RULES` bookkeeping must not keep a rule that was already
removed.

## 0110 — A `_bindbody` slot ends at a token balance, never at a parse (T-004, revisits 0085)

- **Ticket:** `T-004`, settled in the sprint planning

**Forces.** `read_body` finds a block's closing terminal by parsing its units under the enclosing
grammar (ADR 0085). Once bodies parse live, a unit may use syntax the enclosing grammar does not
know yet, for example a call to a helper defined two lines above. Its extent can no longer come from
a parse.

**Decided.** A body slot's extent is a token balance. An inner occurrence of the rule's own opening
terminal raises the depth, a stop terminal above depth 0 lowers it, and the stop at depth 0 ends the
slot. This is the same kind of scan as `_end` for `_macro`. The units inside are parsed lazily
under ADR 0108. Making only `_macro … _end` bodies live was rejected: ProScript's functions are
`{ … }` blocks, so it would miss the goal.

**Consequences.** The nesting logic of ADR 0107 moves from `_quote` into `_bindbody`. A stop
terminal inside a string in a block (`" } "`) breaks the balance, which is the same limit
`define` has today. Parse errors in a block move from the line that reads it to its first
activation, so some corpus traces change.

## 0111 — Recapturing a macro onto the current grammar (T-051, refines 0103)

- **Ticket:** `T-051`, settled in the sprint planning

**Forces.** If `define` binds its body through `_bindbody`, the body's `cap` is the grammar of
the `define` line, from before the function's own rule exists. A self-call would then not parse.
ADR 0103's "rule first, then the body" is today achieved by driven text.

**Decided.** A core primitive yields a copy of a macro whose `cap` is the current grammar, in the
same way `_scope M` yields a scoped copy. `define` installs the rule, then recaptures the body. The
snapshot is still taken at definition time, and the definition is the moment `define` runs, as
konzept §5.1 already says for executed definitions. The alternative was to re-snapshot on every
`_store`. It was rejected because it would silently change the semantics of every stored macro.

## 0112 — Frame grammars by propagation; the body cache holds only change-free units (T-004)

- **Ticket:** `T-004`, settled in `spec_live-bodies.md`

**Forces.** ADR 0108 says what a body unit sees, not how to compute it. Under ADR 0109 the
grammar change itself stays global, so a body's grammar is `cap` plus the changes made while it
runs. The ticket also wants the cache kept, and asks that it not re-parse needlessly when the
changes are the same. A local helper gets a new rule, and so a new `rv`, on every activation.
A cache keyed by the changes would therefore never hit for exactly the case that motivates the
sprint, and it would grow with every activation.

**Decided.** Every macro frame owns a grammar, starting at `cap`. A `_rule`/`_unrule` updates
`Grammar.current`, and the same change is then applied to every frame on the stack that owns a
grammar. The rule keeps its `rv`, and the frame grammar takes the global version as its `v`.
Frame 0 keeps reading `Grammar.current`. A frame tracks its net delta against `cap`. Only units
parsed under an empty delta go into the macro's cache. Units after a change are parsed fresh
every time.

**Consequences.** A body that changes no grammar caches exactly as today, and its version numbers
do not move. A body that defines a helper re-parses the units after the definition on every
activation. That costs no more than today's driven-text `define`. Once `_unrule` cancels the
change, the delta is empty again and the cache serves the following units. `body` becomes the
cursor record, which closes `T-005`.

## 0113 — Every rule's body sees the rule itself (T-051, supersedes 0111)

- **Ticket:** `T-051`, settled in `spec_define-on-blocks.md`

**Forces.** A rule holds its macro as a value snapshot (§3.2). For a self-call to parse, the
body's `cap` must contain the rule, and the rule must hold that body. ADR 0111's recapture copy
does not break this cycle: the rule still holds the old body, so the second level of a recursion
does not parse. The only indirection left would be the `FN_…` trampoline. Its keys outlive local
helpers, and every recursion level shares them.

**Decided.** `_rule`/`_ruleright` give every rule a private copy of its macro, with the source's id and a fresh
cache, whose `cap` is the macro's `cap` plus the rule itself. It is not `Grammar.current`, so
rules installed elsewhere after the snapshot stay invisible (ADR 0108). The cycle is tied inside
the install, and no language operation can change it afterwards. ADR 0103's "rule first, then
the body" becomes core semantics instead of a ProScript trick. To build a call pattern without
source text, `_get` also takes a string and yields the key of that name.

The alternatives:

- A `_self M` mark that opts in per rule. It was rejected as a niche feature: one more opcode
  for what nearly every rule tolerates.
- A recapture of a rule's body in place. It makes a rule's grammar mutable.
- Keeping the trampoline. It leaves keys and shared state per recursion level.

**Consequences.**

- A rule body can no longer reach an older rule of its own head through surface syntax. It
  needs a core op, or a macro defined before the install. Measured with self-sight on for every
  rule: 2 of 109 corpus cases failed, both through ProScript's `+` overload (`PLUS_M`'s numeric
  `A + B`), which becomes `_add`.
- A body that uses its own head by accident recurses into the stack depth limit instead of
  failing to parse.
- A macro installed in several rules parses once per rule, because each rule has its own cache.

## 0114 — User functions are not ProScript's rules (T-052)

- **Ticket:** `T-052`, settled in `spec_define-on-blocks.md`

**Forces.** `_register` appends every rule to `PROSCRIPT_RULES`, which `UNLOAD_PROSCRIPT`
`_unrule`s one by one. A local helper removed with `_unrule` would stay in the list, and unloading
would then fail with a RunError.

**Decided.** `define` installs with `_rule`. `PROSCRIPT_RULES` holds only ProScript's own syntax.
Unloading leaves user functions installed, and their bodies keep running on their `cap`.

The alternatives:

- A tolerant `_unrule`. It would loosen core semantics.
- An `undefine` surface that keeps the list in step. Cleanup would then not go through
  `_unrule`.

## 0115 — `declare` goes; mutual recursion uses stored blocks (T-051, revisits T-032)

- **Ticket:** `T-051`, settled in `spec_define-on-blocks.md`

**Forces.** With self-sight (0113), plain recursion needs no forward declaration. `declare` was
left with only mutual recursion, and only through a trampoline that `_exec`s a `FN_…` key. That
means one more code path in `define`, the last source text ProScript builds, and a rule that is
hard to explain.

**Decided.** `declare` is removed. Two functions that call each other cyclically are written as
stored blocks (`ISEVEN_M = { … run ISODD_M … }`), because `run KEY` reads the key at call time.
`define` stays a single path with no keys. The alternative was keeping `declare` as the one
trampoline. It was rejected because it would keep the keys and a second `define` path alive for
a rare case that has a plain idiom.
