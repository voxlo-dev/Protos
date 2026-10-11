# Spec — EBNF pattern layer

Date: 2026-10-11 · Status: done · Tickets: —

Template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`

## Goal / problem

Patterns should be writable in an EBNF-like notation defined **in Protos itself**, as a step
towards ProScript without `_insts` on the pattern side:

```
rule ebnf ACC " + " OP end prec 60 run { _add ACC OP }
rule ebnf " while " defer EVAL_M " do " macro WBODY_M end prec 100 run WHILE_M
rule ebnf " [ " [ collect LIST { " , " collect LIST } ] " ] " end prec 90 run { LIST }
```

The experiment (`examples/ebnf.prs`, first version) failed on a headless rule and, behind it,
on a collected list that cannot become a pattern again. Five small core extensions plus a scope
written in Protos close the gap — alternation excepted (`T-044`).

## Scope

- **In:** list splice and key-as-slot in pattern elements · `_bindraw` · runtime slot from a key
  (`_bind* _get X`) · `_rep` with a terminal-only body · `examples/ebnf.prs` rewritten as a
  core-only library providing the `ebnf … end` scope · a ProScript demo · a corpus case.
- **Out:** alternation `|` (`T-044`) · grammar-scoped slots / nesting scopes (`T-045`) ·
  `::=` and named fragments inside the notation · `collect` combined with another sort ·
  rewriting `examples/proscript.prs` (the user's WIP stays untouched).

## Approach

The scope `ebnf … end` is a nud `_quote` rule: it captures the source text, installs the EBNF
rules on top of the current grammar (younger shadows, ADR 0093), wraps the text in an internal
sequence rule, drives it through `_exec` (live parse, §6.5) and `_unrule`s the EBNF rules again.
Its value is the built `Pat`, so it sits wherever a pattern operand goes (`_rule P …`,
ProScript's `rule P prec … run …`).

Inside the scope every bracket rule collects its elements through `_rep _collect _bindraw E`
(slot-led, so each element is one atom), and builds `_pattern E _end` / `_opt E _end` /
`_rep E _end` from the list. A bare word arrives as a `Key` and becomes a slot; a string becomes a
terminal; a nested group arrives as a `Pat` and splices.

## Behaviour delta

- **A sequence as pattern element splices** its elements in order; each element obeys the
  existing rules (string → terminal, `NT` → slot, `Pat` → splice, recursively a sequence). The
  empty sequence contributes nothing. A string stays one terminal.
- **A `Key` value as pattern element is a slot** `_bind <name>` (sort nil, plain). A bare key
  *node* in a pattern block still derefs once first (ADR 0077 unchanged) — only a key that is
  the element's *value* becomes a slot.
- **`_bindraw X`** binds without deref: a bare word binds as its `Key`, any other operand as its
  value. Sort nil, read like `_bind` (one expression); composes with `_collect`, where the
  collected sequence's element tag is nil.
- **`_bind* _get X`** (every bind keyword, also behind `_collect`) builds the slot at eval time,
  named by the key `_get X` yields; anything but a key is a RunError. Without `_get` the name is
  still the literal next token.
- **`_rep` may be slot-free:** a body of terminals only (optionally with terminal-only `_opt`)
  is valid; it binds nothing. An empty body stays a BuildError. A terminal-led body iterates
  only when its lead terminal comes next (ADR 0097).

## Components

- `lib/types.ml` — `bindmode` gets `Raw`; `opcode` gets `Mkslot` (args: an `NLit (NT template)`
  and the key node).
- `lib/build.ml` — `_bindraw` → `(TNil, Raw)` in `bind_kws`.
- `lib/parse.ml` — after a `_bind*` keyword (and after the `_collect` chain) a `_get` token
  makes the name an operand: `NCore (Mkslot, [NLit (NT template); parse tightest])`. `Raw`
  joins `Plain` wherever the mode decides the extent.
- `lib/eval.ml` — `pelem_of_value` gains the sequence and key arms; `Mkslot` evaluation; rule
  activation skips the coercion for a `Raw` slot (collect: element tag `TNil`); the `_rep`
  check accepts a terminal-only body.
- `examples/ebnf.prs` — the library: quote rule, bracket rules, modifiers
  (`key`/`macro`/`char`/`defer`/`collect` + bare word), the scope rule.
- `examples/ebnf-demo.prs` — ProScript + `import " examples/ebnf.prs "`, the three rules above
  in EBNF form, used.
- `corpus/ebnf/` — core-only case (no ProScript), loads `examples/ebnf.prs`.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `pelem_of_value` (splice, key), `_bindraw`, `Mkslot`, terminal-only `_rep` →
  `test/test_protos.ml`; the EBNF layer end-to-end → `corpus/ebnf`.
- **Smoke script:** —
- **Delegation:** inline
- **Green gate:** the user's ProScript WIP leaves the corpus red independently of this run; the
  gate is `dune test` units green plus the corpus run in a scratch copy against ProScript as of
  `9e6cb84` (71/71 + the new case), and an unchanged failure set on the real tree.

## Implement packages

1. **Core extensions** — splice, key-as-slot, `_bindraw`, `_bind* _get X`, slot-free `_rep`, with
   unit tests · files: `lib/types.ml`, `lib/build.ml`, `lib/parse.ml`, `lib/eval.ml`,
   `test/test_protos.ml`
   - [x] each Behaviour-delta rule has a unit test, all green
   - [x] corpus against the `9e6cb84` ProScript still 71/71
2. **EBNF library + demo** — `examples/ebnf.prs`, `examples/ebnf-demo.prs` · files: those two
   - [x] the three goal rules install through `ebnf … end` under ProScript and compute
   - [x] after the scope, ProScript's `( )`, `[ ]`, `{ }` and `"` behave as before
3. **Corpus case** — `corpus/ebnf/` core-only, blessed · files: `corpus/ebnf/*`
   - [x] the case passes and its `out.dict` shows the built patterns

## Acceptance criteria

- [x] `_pattern E _end` with a collected list of strings/keys/patterns builds the spliced pattern
- [x] `ebnf ACC " + " OP end` yields `[ _bind nil@ACC _word + _bind nil@OP ]`
- [x] `defer X`, `macro X`, `key X`, `char X`, `collect X` inside the scope yield the matching slot sorts
- [x] `{ " a " }` inside the scope builds a terminal-only `_rep`, and a rule using it matches `a a a`
- [x] the EBNF rules are gone after the scope (`_unrule`), the host grammar unchanged
- [x] `dune test` units green; scratch corpus 72/72 (decisions 0095–0098)
