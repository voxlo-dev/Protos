# Spec — No unit role, `_unit` out of the kernel

Date: 2026-11-07 · Status: done · Tickets: `T-043`

Feature spec for `dynamic-workflow` (template: `~/.agents/skills/spec-design/templates/SPEC_TEMPLATE.md`).

## Goal / problem

`T-043` asked for a third rule role that owns a whole unit, so a program section could switch into
another language. `_bindin` (ADR 0146) already does that: a section with a head and a closing
terminal parses under its own grammar only, and `_collect _bindin` hands the rule every
expression as a list. A probe ran `examples/brainfck.prs` as a `bf … end` block this way, with the
host untouched before and after. Once brainfck moves there, `_unit` has no consumer in
`examples/` left, so it leaves the kernel.

## Scope

- **In:** the decision (ADR 0150, 0151). `brainfck.prs` on `bf … end`. `_unit` removed from the
  kernel, from ProScript (`unit` sugar), from tests and corpus.
- **Out:** a way to build a grammar value without installing its rules (new ticket). A whole-file
  mode without a closing terminal. `T-036`'s other kernel candidates.

## Approach

brainfck compiles: every BF rule yields a macro, `[ … ]` collects its contents (`_collect
_bindbody`) into a loop macro, and `bf … end` collects the program (`_collect _bindin BF_G`) and
runs the list in order. `_collect` parses a dense sequence of expressions, so `++++.` needs no
statement mark. The grammar's rules are created with `_rule` and `_unrule`d at once, as
`ebnf.prs` does, so no BF rule is live in the host.

Without `_unit`, a unit holds exactly one expression on body level: a leftover token on the line
is a trailing-token ParseError unless it is the body's own stop terminal. Every nud may fold into
a led.

## Behaviour delta

- konzept §3 (law, ADR 0094): the BuildError for a headless pattern names one way out — a head
  terminal before a `_bindbody`/`_bindin`.
- konzept `_unit` (ADR 0082/0086): gone. `_unit` is an undefined key. No rule is a statement;
  two expressions on one line are a ParseError at top level and in a body.
- A section in another language is a `_bindin` slot; a dense sequence of commands is that
  grammar's `_collect` list.
- ProScript: the `unit` prefix is gone. `brainfck.prs` reads `bf … end`.

## Components

- `lib/types.ml`: `pattern` loses `unitlevel` (record becomes `{ els }`), `rule` loses `is_unit`,
  the `Unitmark` core op goes.
- `lib/eval.ml`: the `_unit` op and both `unitlevel` BuildErrors (splice, `_lexrule`) go.
- `lib/parse.ml`: `unit_head` and the statement short-cut in `parse`; `body_unit` loses its
  `is_unit` exception. Comments citing ADR 0082/0086 follow.
- `lib/grammar.ml`: the nud conflict on differing `is_unit` goes.
- `lib/build.ml`: the head-terminal BuildError text; `is_unit` field.
- `lib/oracle.ml`: the `_unit` dump forms.
- `lib/lex.ml`: the mention.
- `examples/proscript.prs`: the `unit` rule. `examples/brainfck.prs`: rewritten.
- `test/*`: tests of `_unit` go, tests using it for something else drop the mark.
- `corpus/`: `statement-not-operand` keeps part 2 as `valueless-trailing-unit`;
  `pattern-one-value`, `notword-alt-slot`, `notword-quote`, `token-groups-unrule` drop the mark;
  `multiline-units` loses the `_unit` remark. The existing `brainfck` case covers the new form.

## Strategy

- **Testing:** core · **e2e:** no
- **Test scope:** `test_parse` (two expressions on a line → trailing token), `test_eval`/
  `test_build` (`_unit` gone), corpus brainfck case.
- **Smoke script:** —
- **Delegation:** inline
- **e2e test case:** —

## Implement packages

1. **brainfck on `_bindin`** — rewrite `examples/brainfck.prs` per the approach; extend corpus case
   `brainfck` (nested loop, a host line after the block) · ticket: `T-043` · files: `examples/brainfck.prs`, `corpus/brainfck/`
   - [x] `brainfck.prs` prints `4 1 3 3 5 7 4` with no BF rule installed outside `bf … end`, no
     `UNLOAD_PROSCRIPT`, no `rule unit`
   - [x] a host line after the block (`print 1 + 1`) still parses under ProScript
2. **`_unit` out** — remove it per Components · ticket: `T-043` · files: see Components
   - [x] `grep -rn "_unit\b\|unitlevel\|is_unit\|Unitmark\|unit_head" lib examples` finds nothing
   - [x] `x y` on one line is a trailing-token ParseError at top level and in a `{ … }` body
   - [x] each touched corpus case reblessed on its own, its diff only the expected one

## Acceptance criteria

- [x] `dune test` green, every example runs
- [x] brainfck as `bf … end`, host untouched
- [x] `_unit` is no kernel word; the headless-pattern BuildError names `_bindbody`/`_bindin`

## Deviations in the run

- The loop rule returns its collected list, not a closure: a closure over a shared key broke for
  nested loops, so `bfrun` (a `define`) walks the list recursively.
- `token-groups-unrule` probed chunking with `_unit` rules opening a second unit on the line; its
  probe rules are now leds that take the line tail (`_bind X` before the head), output unchanged.
