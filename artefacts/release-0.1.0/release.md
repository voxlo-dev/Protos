# Release 0.1.0

<!-- Template: ~/.agents/skills/release/templates/RELEASE_TEMPLATE.md -->

- **Version:** 0.1.0
- **Previous tag:** none, first release
- **Sprints in scope:** every sprint from `interpreter-init` to `docs-rewrite` (the whole history)
- **Targets:** GitHub release, source only

## State

| Step | Status | Evidence |
| --- | --- | --- |
| 0 preflight | done | `gh` as `voxlo-dev`, `main` clean, no tag, every sprint board done; runbook `docs/release.md` written in this run |
| 1 changelog | done | below |
| 2 version bump | done | `067d5649` |
| 3 security & data gate | done | see Gates |
| 4 release PR | done | https://github.com/voxlo-dev/Protos/pull/1 |
| 5 CI | n/a | no CI; `dune build` + `dune test` green on `main` |
| 6 audit | done | https://github.com/voxlo-dev/Protos/pull/1#issuecomment-7245565621, no blocking findings |
| 7 ship | done | https://github.com/voxlo-dev/Protos/releases/tag/v0.1.0 |
| 8 land | done | merge `c0badc7c` into `release`, tag `v0.1.0` |

## Decision 0192 — the first release is `0.1.0`

- **Ticket:** none — settled at the release; supersedes 0186

ADR 0186 named the `docs-rewrite` state Protos 1.0. Under SemVer `1.0.0` promises a stable public
interface, a break needing `2.0.0`, but the next steps (compiled bodies, lambdas, user types,
libraries) are expected to break programs. Decided: this release is `0.1.0`; while the major is `0`
any release may break, and `1.0.0` is kept for the release that promises compatibility. A
`1.0.0-alpha.N` line was rejected: it implies a stable `1.0.0` close ahead. The roadmap's 1.1+
becomes 0.2+.

## Changelog

The first release of Protos: a language whose parser knows one word, `__bootstrap__`, and which
grows every other form at runtime through rules. Pre-1.0: any release may break programs.

### Added

- **Kernel** — an OCaml interpreter over a dictionary and a frame stack: tokeniser, unit boundary,
  runtime-extensible grammar (Pratt parsing over patterns with slots, sub-patterns and lexical
  rules), post-order evaluation, macros as operatives with namespaces, non-local exit through
  `_catch`/`_throw`, and a few dozen natives for arithmetic, sequences, strings, types, files and I/O.
- **Prelude** (`kernel/prelude.prs`) — driven before every program: installs the reader forms through
  `__bootstrap__` and binds every kernel op as a `_name` rule; `--bare` runs a program without it.
- **coreutils** (`kernel/coreutils.prs`) — loaded with `_coreutils`: rulesets a language loads and
  drops as a unit, `_import` of modules read in isolation, comments and token groups, list and string
  utilities, value formatting for `_print`.
- **Notation modules** — `ebnf.prs` and `regex.prs` for writing patterns, `numbers.prs` for floats,
  exponents, hex, binary and `_` separators.
- **ProScript** (`examples/proscript.prs`) — a C-like surface language written in Protos: expressions
  and operators, strings and chars with escapes, lists, `if`/`while`/`for … in`/`for … of`/`for i in N`/
  `until … step`/`switch`, `break`, `return`, `try … catch`, functions of any shape with `define`, new
  syntax with `rule`, file I/O; a program drops it with `_unload PROSCRIPT`.
- **REPL** (`kernel/repl.prs`) and a **test framework** (`kernel/test.prs`) — both Protos programs.
- **Examples** — programs that each show one idea, from hello world on the bare kernel to sorting,
  matrices, a calculator language and a Brainfuck takeover.
- **Docs** — a tutorial that builds a small ProScript step by step (`docs/product/tutorials/`), a
  reference per layer (`docs/product/reference/`), and the language rulebook (`docs/behaviour/`).

## Gates

- **Dependency audit:** `grep -n libraries lib/dune bin/dune` — the build links only OCaml's
  standard library (`bin` → `protos`); `alcotest` is test-only. No advisory source exists for opam.
- **Secret scan:** `gitleaks git` over the whole history, 575 commits, no leaks found. GitHub secret
  scanning is disabled on the repository (404).
- **Backup:** n/a, no persistent state.
- **Migration test:** n/a, stateless.
- **Production go:** n/a, no production target.
- **Waivers applied:** none.
- **Audit findings:** the repository had no licence; MIT added before the tag (`LICENSE`, README). Version consistent (`dune-project` 0.1.0, tag `v0.1.0`), no secrets, debug output or temporary logging; the `eprintf`s in `bin/main.ml` are the CLI's error output.

## Outcome

`released` 2026-11-28 — `v0.1.0` on `release` (`c0badc7c`),
https://github.com/voxlo-dev/Protos/releases/tag/v0.1.0. The repository is private, so the release is too.
