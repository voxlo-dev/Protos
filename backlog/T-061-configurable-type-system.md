# T-061 — A configurable type system: types, objects, structs

- **Summary:** Protos has a fixed set of value forms and slot sorts; a program cannot declare its own types, so a struct is a set of field rules over a sequence and an object does not exist — decide how a program defines types, objects and structs of its own
- **Category:** decision
- **Importance:** medium
- **Effort:** L
- **Depends on:** `T-036`, `T-050`

## Why

The value forms (int, float, char, sequence, key, macro, pattern, rule …) and the slot sorts are
fixed in the interpreter. A program can name a type only as a `_typeof` id, and:

- **`struct` is no value type** (`docs/behaviour/machine.md`, Values and types): a field is a grammar rule name → index over a
  sequence. Two structs with a field of the same name collide, a struct has no identity a check
  could read, and `_typeof` says "sequence".
- **Objects do not exist** — no record with named fields and behaviour bound to it; with lambdas
  (`T-050`) the behaviour half becomes expressible, the type half stays missing.
- **Slot sorts are not extensible.** A rule can demand `key`, `macro`, `char`, but not "a point".
  The built-in sort checks stay native in the matcher (ADR 0156); how a user type hooks in beside
  them is this ticket's question.

A self-extending language should let a program grow its type system the way it grows its syntax.

## What

Decide whether and how a program declares types:

- How a type is declared and what it carries (fields, a checker, a printer), and whether it is a
  value like a rule.
- Structs as a real value form with named fields, and what that means for the field rules of today.
- Objects: whether they are structs plus lambdas, or a form of their own.
- How a user type meets the rest: `_typeof`, slot sorts (a rule demanding a type), `==`, `_print`.
- The rest of value formatting in Protos (T-092 / ADR 0181 left it at dispatch + lists): per-type
  `_string` hooks, and places, patterns, rules and macros spelled out in coreutils instead of `__STRING__`;
  with that, whether coreutils still needs its private kernel aliases `_CU_STR`/`_CU_EMIT`/`_CU_KEYS` (see `T-094`).

## Links

`docs/behaviour/machine.md` (value forms, `struct`), `docs/behaviour/parsing.md` (slot sorts), ADR 0065, ADR 0067. Related: `T-036`
(slot sorts as checker macros), `T-050` (lambdas), `T-014` (places: writing into a field).
