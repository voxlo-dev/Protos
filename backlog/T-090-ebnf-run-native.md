# T-090 — ebnf `run` takes a native body

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** `rule ebnf … run __ADD__` wraps the native in a macro, which cannot run, so ProScript spells native overloads as `_register _rule … __ADD__`; let `run` pass a native value through
- **Category:** feature
- **Importance:** low
- **Effort:** S
- **Depends on:** —

## Why

`T-080` made native bodies reachable from ProScript dispatch groups (`int A "+" int B` → `__ADD__`),
but the readable `rule … run BODY` surface cannot name a native: `run macro BODY` binds the body as
a macro slot, so a native arrives wrapped and raises "a native macro runs only as a rule body".

## What

`run` keeps a native value as it is (a sort that accepts macro or native), so every native
overload in `proscript.prs` reads `rule ebnf int A "+" int B end prec 60 run __ADD__`.
