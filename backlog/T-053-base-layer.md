# T-053 — coreutils: the language-neutral layer below every language

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** The second sublayer of the Protos kernel (ADR 0161): a ruleset manager, `import` with a module manager, `quote`, `comment`, Set/Map, loaded after the prelude and before the notations, surviving any language's unload; `numbers.prs`, `ebnf.prs` and `regex.prs` become the notation layer, loaded as modules
- **Category:** feature
- **Importance:** medium
- **Effort:** L
- **Depends on:** `T-038`

## Why

ProScript is the only layer above the kernel today, so everything a language needs is either
kernel syntax or ProScript grammar. A DSL loaded after `UNLOAD_PROSCRIPT` starts from bare core
ops: no comments, no way to load or drop its own rules as a unit. `_register` and
`PROSCRIPT_RULES` are a hand-rolled ruleset every language would have to copy, and they break the
naming convention of ADR 0161 (a leading `_` in a program).

## What

Written in kernel-layer code (`_name`), imported only from below (the prelude):

- **Ruleset manager:** rules registered into named sets instead of one hand-kept list:
  `create_ruleset NAME`, `ruleset NAME`, `set RULE`, `unload_ruleset NAME`. ProScript's rules
  become one ruleset.
- **Module manager:** `import " src "`, `unload " src "` over `_eval _read`; a file's rules are
  a ruleset named after it, search paths and load-once live here.
- **`comment O C` and `quote O C`:** delimiter pairs, moved out of `proscript.prs`.
- **Set and Map.**
- **Notation layer:** `numbers.prs` rewritten in kernel-layer code, so a DSL gets `3.14` and
  `0xFF` without ProScript (reverses `T-039`'s "without `numbers.prs`, `3.14` is a word");
  `toint`/`tofloat` stay ProScript surface. `ebnf.prs` and `regex.prs` move beside it, loaded
  as modules.

The tools (formatting, REPL, corpus runner, dumps) are `T-092`.

## Links

ADR 0156, 0161. `T-038` (the kernel build), `T-092` (the tools on top), `T-055` (the libraries
above), `T-056` (token groups fall under the ruleset manager), `T-039`, `T-058` (number literals).
