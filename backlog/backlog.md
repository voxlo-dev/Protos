# Backlog — Protos

Ticket index · template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

**Next ticket: `T-104`**

**Ticket ID = old backlog item number.** `T-009` is what the ADRs and the frozen `artefacts/`
call "BACKLOG 9". Those documents are append-only and were not rewritten, so the mapping is
1:1 by construction and stays that way. `T-016`/`T-017` come from the old "Also open, tracked
elsewhere" section.

## Roadmap to v1.0

The tickets on this board are the v1.0 scope: no new feature tickets until it ships (bugs and
refinements still welcome). Sprints 1–9 (`pattern-elements`, `lexical-rules`, `grammar-values`,
`minimal-kernel`, `usable-speed`, `kernel-prep`, `kernel-build`, `kernel-refine`, `coreutils`) are
shipped; the kernel, coreutils and the Protos tests stand (ADR 0153–0183). Rule of the
order from here: what builds on the kernel's layer model or calling convention comes after the
layer it stands on.

| # | Sprint | Tickets | Why together |
| --- | --- | --- | --- |
| 10 | `docs-rewrite` | `T-071`, `T-049` | the comprehensive docs rewrite after the kernel is done — folding in `coreutils`' Behaviour context, which that sprint left to it — with the efficient ProScript and the demo split (ADR 0179) it documents; shaped at its `open-sprint` |
| 11 | `compiled-bodies` | `T-077` | the budget of ADR 0160 was missed after the kernel build; re-measured on the efficient ProScript, shaped at its `open-sprint` |
| 12 | `lambdas-types` | `T-050`, `T-061` | values that carry behaviour and user types, both hang on the calling convention |
| 13 | `libraries` | `T-055` | ProScript libraries in the programs layer, on coreutils and lambdas |

Unscheduled: `T-085` (`_glued` back?), once a surface need shows up; `T-095` (native concat) and `T-096` (`_end` bootstrappable), kernel refinements from `T-092`; `T-098` (benchmark in the test framework) and `T-099` (one output native), after `T-094`; `T-042` (diagnostics) placed once shaped; `T-103` (final kernel review) before v1.0.

## Draft

- [`T-103`](T-103-final-kernel-review.md) A final review of the minimal kernel: what can shrink, what can be faster — once coreutils, the Protos tests and the efficient ProScript stand, review the OCaml kernel and prelude as a whole (`oracle.ml`, `--trace`, natives, aliases, hot paths) and cut the findings into tickets · refactor · medium · L · depends on `T-097`, `T-071`
- [`T-099`](T-099-io-family-native.md) One native for the output family — `_print`, `_write` and `T-094`'s `_output` are three natives that each send text somewhere; decide whether they become one native with the destination as an operand (ADR 0175), the three words rules over it, `_CU_EMIT` gone, and whether `_input`/`_read` join · decision · low · M · depends on `T-094`
- [`T-042`](T-042-shadowing-warning.md) Diagnostics: warning channels and exception handling — The interpreter has no diagnostic channel: a younger rule silently shadows older ones (ADR 0093), and errors only abort; decide warning channels (shadowing their first user, others alongside) and how a program handles exceptions, then cut the build tickets · decision · medium · XL · depends on `T-053`
- [`T-085`](T-085-glued-return.md) Does `_glued` come back? — `_glued` left the kernel for the build in one revertible commit (ADR 0165); once the kernel stands, decide whether a surface need (`a[i]` against `f [list]`) brings it back, as a kernel word or through the lexical layer · decision · low · S · depends on `T-038`
- [`T-055`](T-055-proscript-libraries.md) ProScript libraries (Math, Collections, String, Set/Map) — Library functions like `until` become ordinary functions in importable ProScript libraries instead of fixed rules, in the programs layer (ADR 0161); Set and Map come here, hash-based · feature · low · M · depends on `T-053`, `T-050`
- [`T-061`](T-061-configurable-type-system.md) A configurable type system: types, objects, structs — A program cannot declare its own types; decide how it defines types, objects and real structs, and how they meet `_typeof`, slot sorts, `==` and `_print` · decision · medium · L · depends on `T-036`, `T-050`
- [`T-096`](T-096-end-terminal-bootstrappable.md) `_end` as a bootstrappable terminal — The interpreter knows `_end` and a fixed set of openers (`_macro`, `_pattern`, `_opt`, `_rep`, `_alt`) that the macro reader balances; a layer cannot add an `_end`-closed form like `_list … _end`, so make the block terminal bootstrappable and find a form that a layer can extend · decision · medium · M · depends on `T-092`
- [`T-077`](T-077-compiled-bodies.md) Compiled bodies: inline trivial rule bodies, resolve slots ahead of time — If the interpreter is still too slow after `T-069` and the kernel build, stop paying one activation per rule reduction: inline bodies that are a single op over their slots, and compile cached units to closures with slots resolved by index · feature · high · XL · depends on the kernel build

## Backlog

- [`T-071`](T-071-proscript-hot-paths.md) An optimised ProScript written in core Protos — Split ProScript in two (ADR 0179): `proscript.prs` becomes the efficient implementation programs load, hand-written on core ops with `_if` and `_sign`; today's source moves to `proscript-demo.prs`, kept simpler as the Protos tutorial that `docs/proscript.md` explains · refactor · high · L · depends on `T-076`, `T-053`
- [`T-049`](T-049-proscript-surface-completion.md) ProScript covers every core instruction — A ProScript program still has to drop to raw `_`-instructions for some loop shapes; the efficient `proscript.prs` gets the missing forms — flexible `for` (`of`, bare count) and `switch` — while the demo stays as it is (ADR 0179) · feature · medium · M · depends on `T-071`
- [`T-102`](T-102-slot-led-define-captures-run.md) A slot-led `define` captures `run K = 7` — once a slot-led function exists, `run K = 7` reads `K = 7` as `run`'s slot and fails; a define should not change how an unrelated `run` parses · bug · medium · S · depends on none
- [`T-101`](T-101-proscript-quote-pairs-across-unload.md) A ProScript `"` pairs with a later one across `_unload PROSCRIPT` — an unfinished `"` under ProScript pairs with any later `"` in the file, even after the unload, and swallows the lines between · bug · low · S · depends on none
- [`T-100`](T-100-coreutils-reload-isolation.md) A coreutils reload reads under the host's lexical rules — `_coreutils` after an unload evaluates coreutils under the host's active lexical rules, so a host `;` comment breaks the reload; make it see the prelude alone, like a first load · bug · low · S · depends on `T-093`
- [`T-098`](T-098-bench-in-tests.md) The benchmark as a group of the Protos test framework — `bench/bench.py` runs frozen copies of the example algorithms from Python; make the benchmark a group of `T-094`'s test framework that times the real examples and checks their results, so measuring is one command beside the tests · feature · low · S · depends on `T-094`
- [`T-095`](T-095-sequence-concat-native.md) Concatenating two sequences natively — coreutils' `_cat` joins two sequences element by element in Protos, and every `_print` pays for it; make concatenation native — a new `__CAT__`, or `__APPEND__` taking a second sequence · refactor · medium · S · depends on `T-092`
- [`T-050`](T-050-lambdas.md) Lambdas: functions as values — A function can only exist as a rule (ADR 0106); add a value form with parameters (`{ X Y -> X + Y }`) and an explicit way to apply it, so code can be passed, returned and called · feature · medium · L · depends on `T-032`
