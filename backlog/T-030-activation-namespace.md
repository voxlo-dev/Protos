# T-030 — A rule activation has no namespace of its own

- **Summary:** Every key a rule body writes — its slots and its scratch keys alike — lives in the one global dict, so an inner activation clobbers the outer one; nested `while` silently runs once, nested `for` dies, and a recursive macro computes garbage
- **Category:** decision
- **Importance:** high
- **Effort:** M
- **Depends on:** none

## Why

The collision is not between two lexical blocks but between **two activations of the same
rule**. Measured on `main` (`7c5709b`), with ProScript loaded:

- **Nested `while`** runs the outer loop exactly once, with no error: the inner activation
  rebinds `EVAL_M`/`WBODY_M`, so the outer loop's next condition check runs the inner condition.
- **Nested `for`** dies with `sequence index 3 out of range`: the inner loop overwrites
  `ITID`/`ITREM`/`ITCUR`/`ITSEQ`.
- **A recursive macro** (`FAC_M` keeping `N` in a key `N_SAVE`) returns 16 for 5!: every frame
  shares the one `N_SAVE`.

ProScript works around it rather than fixing it: `if` and `for` drive `_whilenot0` directly
instead of building on `while`, `IF_M` copies its condition into `RUNIF` before the branch can
clobber `ACC`, post-increment rescues the old value into a global `TEMP`, `+` on sequences is
written in core ops only. `docs/proscript.md` keeps a table of the nestings that work.
`corpus/recursion` passes **because of** the globality: the expected trace depends on every
frame seeing the same `N`.

**What the measurement changes.** Most of the clobbered keys are not slots at all:
`ITID`/`ITREM`/`ITCUR`, `RUNIF`/`IFRES`, `RES`, `N_SAVE` are scratch keys a body writes. Making
only the slot names local would fix neither `for` nor recursion.

**What makes "everything local" wrong.** In ProScript every write a user sees goes through a rule
body: `x = 5` is the `=` rule doing `_store _get VAR VAL`, `for` writes the loop variable with
`_store _get ITVAR ITCUR`, the setter writes through `_get LIST_VAR`. And the code a rule runs
for its caller (a `macro`/`defer`/`body` slot, such as `for`'s `ITBODY` or `and`'s `OPD`) is
call-site code that runs inside the rule's activation. A namespace has to tell the rule's
**own** names from the names and code it handles **on behalf of the call site**. That is the
macro-hygiene problem, which konzept §5.4 names and leaves open.

Half the machinery exists: `Frame` has push/pop, a depth counter and an identity
(`lib/frame.ml`); what is missing is a binding table. The price is a commitment against
konzept §1.1: "frames carry no local variables, communication between bodies goes through the
dict only". A frame with bindings breaks that sentence, so the decision rewrites §1.1 and §5.4.

## What

Decide which activations get a namespace, which keys are local in it, and how a name resolves.
It is a core decision. ProScript only uses the mechanism, and the core must not know ProScript.

- **Which activation owns a namespace:** every macro activation · only a rule activation (a
  plain `_exec`/`run` of a macro value runs in its caller's namespace) · something declared.
  This also answers whether a `{ … }` handed to another rule is its own scope, so `T-031` starts
  here.
- **Which keys are local:** slot names only (refuted above) · every key the body writes, unless
  it arrives as a value (`_store _get VAR …` writes the caller's `x`) · hygiene by origin, where
  a name written in the rule's own body is local and anything delivered through a slot, whether
  key or code, belongs to the call site.
- **How it resolves:** dynamically, by walking the activation stack, which is cheap and fits
  since `cap` freezes grammar, not bindings · or lexically, where a macro value captures the
  namespace it was created in, the way `cap` captures the grammar. That means closures, and an
  escaping macro keeps its namespace alive. The hard test either way: `run OPD` inside `AND_M`,
  `run ITBODY` inside `FOR_M`, and a `{ … }` that writes a variable of the function it was
  written in while a `for` runs it.
- **What `out.dict` shows:** a corpus case dumps the global dict, so locals that drop out of
  the dumps are a visible effect.

**Acceptance (measured, not estimated):** nested `while`, nested `for`, a `for` inside a rule
body inside a `for`, and a recursive macro without a global rescue key all give the right
result. The probes above become corpus cases. Re-bless only after the cases are reviewed.
`corpus/recursion` has to be *rewritten*, not re-blessed, because it tests the globality itself.
The ProScript workarounds (`RUNIF`, `TEMP`, `_whilenot0` instead of `while`, the nesting table)
are either removed or kept with a stated reason.

**Not in scope:** visible scope syntax (a declaration, `global`, a block that shields on purpose)
is `T-031`'s surface. Function definition and call syntax is `T-032`.

## Links

`lib/frame.ml`, `examples/proscript.prs` (`WHILE_M`, `IF_M`/`IF_ELSE_M`, `FOR_M`, post-increment,
`PLUS_M`), `docs/proscript.md` ("Grenzen"), `corpus/recursion`, konzept §1.1, §5.4, §6.1. ADR 0073
(a macro yields its last unit), ADR 0090 (a bind step reads before it writes). Related: `T-031`
(surface), `T-032` (functions), `T-014` (which namespace a place resolves in), `T-036`.
