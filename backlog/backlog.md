# Backlog — Protos

Ticket index · template: `~/.agents/skills/shape/templates/TICKET_TEMPLATE.md`

**Next ticket: `T-125`**

**Ticket ID = old backlog item number.** `T-009` is what the ADRs and the frozen `artefacts/`
call "BACKLOG 9". Those documents are append-only and were not rewritten, so the mapping is
1:1 by construction and stays that way. `T-016`/`T-017` come from the old "Also open, tracked
elsewhere" section.

## Roadmap

Sprints 1–9 (`pattern-elements`, `lexical-rules`, `grammar-values`, `minimal-kernel`,
`usable-speed`, `kernel-prep`, `kernel-build`, `kernel-refine`, `coreutils`) are shipped; the
kernel, coreutils and the Protos tests stand (ADR 0153–0183). **Sprint 10 shipped as `0.1.0`**, the first
release (ADR 0192); every sprint after it is 0.2 and later, and `1.0.0` comes once programs can
rely on compatibility. Rule of the order: what builds on
the kernel's layer model or calling convention comes after the layer it stands on.

| # | Sprint | Version | Tickets | Why together |
| --- | --- | --- | --- | --- |
| 10 | `docs-rewrite` | 0.1.0 | `T-071`, `T-049`, `T-101`, `T-102`, `T-104`–`T-108` | the efficient ProScript, clean programs and the docs on the workspace schema — rulebook, reference, tutorial, entry files (ADR 0184–0191); shipped, `artefacts/docs-rewrite/sprint.md` |
| 11 | `compiled-bodies` | 0.2+ | `T-077`, `T-103` | the budget of ADR 0160 was missed after the kernel build; re-measured on the efficient ProScript, with the final kernel review beside it; shaped at its `open-sprint` |
| 12 | `lambdas-types` | 0.2+ | `T-050`, `T-095`, `T-099`, `T-110`–`T-112`, `T-114`, `T-122`, `T-124` | lambdas, lexical forms and rulesets in ProScript, the output path cleaned, the examples reworked; runs before 11 (ADR 0193); shipped, `artefacts/lambdas-types/sprint.md` |
| 13 | `user-types` | 0.2+ | `T-061` + the build tickets it cuts | a program's own types, structs and objects, decided and built on lambdas (ADR 0201) |
| 14 | `libraries` | 0.2+ | `T-055` | ProScript libraries in the programs layer, on coreutils, lambdas and user types |

Unscheduled (0.2+): `T-085` (`_glued` back?), once a surface need shows up; `T-096` (`_end` bootstrappable), a kernel refinement from `T-092`; `T-098` (benchmark in the test framework); `T-042` (diagnostics) placed once shaped; `T-100` (coreutils reload isolation).

## Draft

- [`T-061`](T-061-configurable-type-system.md) A configurable type system: types, objects, structs — A program cannot declare its own types; decide how it defines types, objects and real structs, and how they meet `_typeof`, slot sorts, `==` and `_print` · decision · medium · L · depends on `T-036`, `T-050`
- [`T-103`](T-103-final-kernel-review.md) A final review of the minimal kernel: what can shrink, what can be faster — once coreutils, the Protos tests and the efficient ProScript stand, review the OCaml kernel and prelude as a whole (`oracle.ml`, `--trace`, natives, aliases, hot paths) and cut the findings into tickets · refactor · medium · L · depends on `T-097`, `T-071`
- [`T-042`](T-042-shadowing-warning.md) Diagnostics: warning channels and exception handling — The interpreter has no diagnostic channel: a younger rule silently shadows older ones (ADR 0093), and errors only abort; decide warning channels (shadowing their first user, others alongside) and how a program handles exceptions, then cut the build tickets · decision · medium · XL · depends on `T-053`
- [`T-085`](T-085-glued-return.md) Does `_glued` come back? — `_glued` left the kernel for the build in one revertible commit (ADR 0165); once the kernel stands, decide whether a surface need (`a[i]` against `f [list]`) brings it back, as a kernel word or through the lexical layer · decision · low · S · depends on `T-038`
- [`T-055`](T-055-proscript-libraries.md) ProScript libraries (Math, Collections, String, Set/Map) — Library functions like `until` become ordinary functions in importable ProScript libraries instead of fixed rules, in the programs layer (ADR 0161); Set and Map come here, hash-based · feature · low · M · depends on `T-053`, `T-050`
- [`T-096`](T-096-end-terminal-bootstrappable.md) `_end` as a bootstrappable terminal — The interpreter knows `_end` and a fixed set of openers (`_macro`, `_pattern`, `_opt`, `_rep`, `_alt`) that the macro reader balances; a layer cannot add an `_end`-closed form like `_list … _end`, so make the block terminal bootstrappable and find a form that a layer can extend · decision · medium · M · depends on `T-092`
- [`T-077`](T-077-compiled-bodies.md) Compiled bodies: inline trivial rule bodies, resolve slots ahead of time — If the interpreter is still too slow after `T-069` and the kernel build, stop paying one activation per rule reduction: inline bodies that are a single op over their slots, and compile cached units to closures with slots resolved by index · feature · high · XL · depends on the kernel build

## Backlog

- [`T-123`](T-123-define-vs-lambda-speed.md) Lambdas run faster than `define`: find out why, speed up `define`, settle the bench — The examples rewritten on lambdas sort faster than their frozen `define` copies (quicksort n=600: 0.147 s against 0.343 s); find where `define` loses the time, whether it can be cut by building on what makes lambdas fast, and decide which forms the benchmark runs · decision · medium · M
- [`T-121`](T-121-operator-ends-optional-slot.md) An operator word ends an optional trailing slot — A slot-led `_opt` gates negatively, so at a pattern's end it is taken by any next token; an operator word with no nud rule is then read as a bare word, so `+++ * 10` under `examples/brainfck-mixed.prs` binds `*` as the chain's next command; decide whether a word that only leads led rules may start a slot · decision · low · M
- [`T-116`](T-116-literal-led-rules.md) A rule led by a typed literal — A rule must start with a terminal (nud) or a slot and a terminal (led), so a token whose lexical action yields a value can never become a statement; let a rule be led by a literal of a given sort, so a line of another notation runs at run time without a keyword · feature · medium · L
- [`T-117`](T-117-define-through-set.md) `define` installs through `_set` — ProScript's `define` activates its call rule with `_activate` directly, so it ignores the current ruleset's on/off state (ADR 0199) and is never filed in the ruleset; route it through `_set` · bug · medium · S
- [`T-118`](T-118-rule-in-block-scope.md) A rule set in a block ends with the block — `rule` (and `define`) inside a ProScript block — a `for … do { }` body, a `ruleset … with { }` block on an on ruleset — activates in the block's scope, so the rule is gone when the block ends while it stays filed in its ruleset; decide which scope an installing form activates in · ux · medium · M
- [`T-119`](T-119-multiline-list-literal.md) A list literal may span lines — `[` … `]` across lines is a ParseError (`expected terminal "]"`), so a long list such as a grammar of rule values cannot be written one element per line · ux · low · S
- [`T-120`](T-120-ruleset-block-unwind.md) `ruleset … with` switches back on an error — An error unwinding through a `ruleset NAME with { … }` block leaves NAME the current ruleset, so every later `rule` lands there; switch back to the previous ruleset however the block ends · bug · low · S
- [`T-115`](T-115-rulesets-off-by-default.md) Rulesets start off by default — Every new ruleset starts off and is turned on with `_activate`; decide whether that replaces `_ruleset` creating on and `_deactivate` creating off, and who owns a ruleset created during a module load · decision · low · M
- [`T-113`](T-113-rule-install-cost.md) Installing a rule costs about 0.2 ms — Each `_set` rule a language installs adds about 0.2 ms to its load, so every new ProScript form makes every program start slower; find where the install time goes and cut it · refactor · low · M
- [`T-100`](T-100-coreutils-reload-isolation.md) A coreutils reload reads under the host's lexical rules — `_coreutils` after an unload evaluates coreutils under the host's active lexical rules, so a host `;` comment breaks the reload; make it see the prelude alone, like a first load · bug · low · S · depends on `T-093`
- [`T-098`](T-098-bench-in-tests.md) The benchmark as a group of the Protos test framework — `bench/bench.py` runs frozen copies of the example algorithms from Python; make the benchmark a group of `T-094`'s test framework that times the real examples and checks their results, so measuring is one command beside the tests · feature · low · S · depends on `T-094`
