# Release 0.2.0

<!-- Template: ~/.agents/skills/release/templates/RELEASE_TEMPLATE.md -->

- **Version:** 0.2.0
- **Previous tag:** v0.1.0
- **Sprints in scope:** lambdas-types, plus the commits on `main` between `v0.1.0` and it
- **Targets:** GitHub release, source only

## State

| Step | Status | Evidence |
| --- | --- | --- |
| 0 preflight | done | `gh` as `voxlo-dev`; `main` 36 ahead of `origin/main`, pushed in step 4; only untracked `bench/__pycache__/`; tag `v0.1.0`; `lambdas-types` board all done |
| 1 changelog | done | below |
| 2 version bump | done | `753031f7`, `dune-project` the one carrier |
| 3 security & data gate | done | see Gates |
| 4 release PR | done | https://github.com/voxlo-dev/Protos/pull/2 |
| 5 CI | n/a | no CI; `dune build` + `dune test` locally on `main` |
| 6 audit | done | https://github.com/voxlo-dev/Protos/pull/2#issuecomment-7650579186, no blocking findings |
| 7 ship | done | https://github.com/voxlo-dev/Protos/releases/tag/v0.2.0 |
| 8 land | done | merge `7409f67d` into `release`, tag `v0.2.0` |

## Changelog

Functions become values: ProScript gets lambdas with closures, `continue`, its own forms for lexical
rules, and rulesets that hold a grammar without activating it. The kernel's output and sequence ops
are folded into fewer natives. Pre-1.0: this release breaks programs, see below.

**Breaking changes**

- ProScript loops (`while`, `for … in`, `for … of`, `for i in N`) yield 1 when they end by themselves
  and 0 after `break`; `for` no longer yields its sequence or count. Code that used a loop's value
  reads the sequence directly.
- `run M` applies M with no argument; `run NIL` is a RunError (it was a no-op).
- `fun` is a reserved ProScript word, `S[I]` binds at 96 like a call, and a `define` pattern in which
  `(` follows a parameter directly (`define A(B)`) reads as an application.
- Kernel natives: `__APPEND__`, `__PRINT__`, `__WRITE__`, `__INPUT__` and `__OUTPUT__` are replaced by
  `__SEQ__`, `__EMIT__` and `__READ__`. The prelude words `_append`, `_print`, `_write`, `_input`,
  `_read` keep their meaning; only `--bare` programs that bootstrap the natives by name change.
- `_output M` moved from the prelude to the test framework `kernel/test.prs`. `_write` of a non-string
  writes its text instead of failing.
- coreutils rulesets: `_ruleset NAME` yields the handle current before; `_set` into an off ruleset
  files without activating; `_unload` of a missing ruleset is a RunError.
- Examples: `examples/calc.prs` is `examples/calcscript.prs`.

### Added

- **Lambdas** — a lambda is a kernel value (type id 10) that captures the environment it is made in.
  ProScript writes `fun (a, b) { a + b }`, `fun x { … }`, `fun () { … }` and calls them `f(a, b)`,
  `run f with (a, b)`, `f(x) { block }` or `f { block }`; a block is a function without parameters.
  The prelude has `_lambda` and `_apply`, which applies lambdas, macros and natives alike.
- **`continue`** in every ProScript loop, at no cost to loops that do not use it.
- **Lexical rules in ProScript** — `rule token P [run { … }]`, `rule split P [run { … }]`, `rule skip P`
  for literals, token splits and comments, without the core `_lexrule` ops.
- **Rulesets on and off** — a ruleset can be written without activating it and turned on later:
  coreutils' `_activate`/`_deactivate` on a handle, `_rules NAME` as a grammar value for `_bindin`;
  ProScript's `ruleset NAME with { … }`, `activate`, `deactivate`. EBNF reads a sub-language with
  `in G X`.
- **`_cat`** is a prelude word, native and usable without coreutils; **`_emit V T`** sends text to stdout
  or a string key, and `_SINK` redirects `_print`.
- **Examples** — `factorial.prs`, `words.prs`, `brainfck-mixed.prs` (a ruleset that turns ProScript
  into Brainfuck and back); `functions.prs` shows lambdas and closures.

### Changed

- Every example uses today's ProScript; `brainfck.prs` writes its grammar with ProScript rules.
- Printing a list is faster: concatenation is native. Loading ProScript takes a few milliseconds more
  for its new forms.
- The product reference and the rulebook cover every new form; README shows the factorial REPL session.

## Gates

- **Dependency audit:** `grep -n libraries lib/dune bin/dune` — only `bin/dune` names `protos` itself; no third-party library. Pass
- **Secret scan:** `gitleaks detect --log-opts="v0.1.0..main"` (gitleaks 8.18 from apt names the subcommand `detect`, not `git`): 40 commits, no leaks. GitHub secret scanning is disabled on the repository (404)
- **Backup:** n/a, no persistent state
- **Migration test:** n/a, stateless
