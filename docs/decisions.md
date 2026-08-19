# Decisions — Protos

<!-- CONTRACT (binding):
  - PURPOSE: the append-only INDEX of settled decisions. One line each, grouped by the
    sprint that took them, newest on top. Agents read it to see what is settled and NOT
    re-litigate it; when they need the reasoning, they follow the link.
  - INDEX ONLY — never copy content here. Context, options and rationale live in the
    per-sprint file under `decisions/`, one `## NNNN` section per decision.
  - APPEND-ONLY: never rewrite or delete an entry, here or there. To change a decision,
    add the new one and mark the old `superseded by NNNN`.
  - SETTLED ONLY, from now on. An open question is *work*: it lives as a `decision` ticket
    in `tickets/` and is indexed on the board (`backlog.md`), not here. The two `proposed`
    entries below predate that rule and are kept as history; their open half is carried by
    the ticket named on the line.
  - NUMBERING is global and continuous across sprints — the sprint grouping is filing, not
    a namespace. Next free number: 0065.
  - WHO WRITES: `close-sprint` (distilling Done decision tickets), `maintain-docs` (a
    decision settled inside a run), `open-sprint` (what the planning settled).
-->

## maintenance

- **0064** A rule expression is statically untyped; the guard stops judging it · `accepted` 2026-08-17 · [maintenance](decisions/maintenance.md#0064--a-rule-expression-is-statically-untyped-the-guard-stops-judging-it)

## file-io-names

- **0063** Reading a sequence does not coerce; building one does · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0063--reading-a-sequence-does-not-coerce-building-one-does)
- **0062** One led rule per token; the youngest wins and the rest are unreachable · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0062--one-led-rule-per-token-the-youngest-wins-and-the-rest-are-unreachable)
- **0061** A string read from a file remembers which file, for error messages only · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0061--a-string-read-from-a-file-remembers-which-file-for-error-messages-only)
- **0060** 0056's predicted dispatch adjustment was unnecessary · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0060--0056s-predicted-dispatch-adjustment-was-unnecessary)
- **0059** `_word` is an operand keyword; core instructions stay unnestable · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0059--_word-is-an-operand-keyword-core-instructions-stay-unnestable)
- **0058** ProScript is a program, not part of the interpreter · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0058--proscript-is-a-program-not-part-of-the-interpreter)
- **0057** The source designation sits on the token, and paths resolve against cwd · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0057--the-source-designation-sits-on-the-token-and-paths-resolve-against-cwd)
- **0056** A terminal is a string; the pattern element stays, and gains a nud · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0056--a-terminal-is-a-string-the-pattern-element-stays-and-gains-a-nud)
- **0055** The core instruction names are renamed in one pass · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0055--the-core-instruction-names-are-renamed-in-one-pass)
- **0054** A source has an identity, and errors name it · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0054--a-source-has-an-identity-and-errors-name-it)
- **0053** Import is `_exec` on a string, driven live · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0053--import-is-_exec-on-a-string-driven-live)
- **0052** stdin becomes `_input` and yields a string · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0052--stdin-becomes-_input-and-yields-a-string)
- **0051** File I/O is two ops on whole files, not handles · `accepted` 2026-08-15 · [file-io-names](decisions/file-io-names.md#0051--file-io-is-two-ops-on-whole-files-not-handles)

## sequences-types

- **0050** The frame chain names each macro's definition line · `accepted` 2026-08-15 · [sequences-types](decisions/sequences-types.md#0050--the-frame-chain-names-each-macros-definition-line)
- **0049** An error points at its token, and says when it was parsed lazily · `accepted` 2026-08-15 · [sequences-types](decisions/sequences-types.md#0049--an-error-points-at-its-token-and-says-when-it-was-parsed-lazily)
- **0048** Tokens carry their source line; the unit loop reports it · `accepted` 2026-08-15 · [sequences-types](decisions/sequences-types.md#0048--tokens-carry-their-source-line-the-unit-loop-reports-it)
- **0047** The tokenizer's line comment moves from `;` to `//` · `accepted` 2026-08-15 · [sequences-types](decisions/sequences-types.md#0047--the-tokenizers-line-comment-moves-from--to-)
- **0046** A macro that activates foreign code needs its own loop key · `accepted` 2026-08-10 · [sequences-types](decisions/sequences-types.md#0046--a-macro-that-activates-foreign-code-needs-its-own-loop-key)
- **0045** A list literal is an expression with a value · `accepted` 2026-08-10 · [sequences-types](decisions/sequences-types.md#0045--a-list-literal-is-an-expression-with-a-value)
- **0044** `_quote`: literal syntax is bootstrapped, no character is pre-assigned · `accepted` 2026-08-10 · [sequences-types](decisions/sequences-types.md#0044--_quote-literal-syntax-is-bootstrapped-no-character-is-pre-assigned)
- **0043** `tok` carries its source text, not an offset · `accepted` 2026-08-10 · [sequences-types](decisions/sequences-types.md#0043--tok-carries-its-source-text-not-an-offset)
- **0042** `_float`/`_int` are operand keywords, not opcodes · `accepted` 2026-08-08 · [sequences-types](decisions/sequences-types.md#0042--_float_int-are-operand-keywords-not-opcodes)
- **0041** `_quote`: literal syntax is bootstrapped; no character is pre-assigned · `accepted` 2026-08-08 · [sequences-types](decisions/sequences-types.md#0041--_quote-literal-syntax-is-bootstrapped-no-character-is-pre-assigned)
- **0040** `_type` comes before sequence consumption · `accepted` 2026-08-08 · [sequences-types](decisions/sequences-types.md#0040--_type-comes-before-sequence-consumption)
- **0039** `string` is the char case of the sequence; zero string instructions · `accepted` 2026-08-08 · [sequences-types](decisions/sequences-types.md#0039--string-is-the-char-case-of-the-sequence-zero-string-instructions)
- **0038** The sequence core is four opcodes; iteration and allocation are derived · `accepted` 2026-08-08 · [sequences-types](decisions/sequences-types.md#0038--the-sequence-core-is-four-opcodes-iteration-and-allocation-are-derived)
- **0037** Value semantics with structure sharing; a reference is a key · `accepted` 2026-08-08 · [sequences-types](decisions/sequences-types.md#0037--value-semantics-with-structure-sharing-a-reference-is-a-key)
- **0036** An element-typed sequence, not pointers · `accepted` 2026-08-08 · [sequences-types](decisions/sequences-types.md#0036--an-element-typed-sequence-not-pointers)
- **0035** Arithmetic loses its type dimension · `accepted` 2026-08-08 · [sequences-types](decisions/sequences-types.md#0035--arithmetic-loses-its-type-dimension)
- **0034** Real `int`/`float`/`string` in the interpreter · `accepted` 2026-08-08 · [sequences-types](decisions/sequences-types.md#0034--real-intfloatstring-in-the-interpreter)

## structured-control

- **0033** Top-level segmentation is a pull cursor (realises the top-level half of 0028) · `accepted` 2026-07-28 · [structured-control](decisions/structured-control.md#0033--top-level-segmentation-is-a-pull-cursor-realises-the-top-level-half-of-0028)
- **0032** The frame stack pays for itself as the `RunError` context; no pop on the error path · `accepted` 2026-07-28 · [structured-control](decisions/structured-control.md#0032--the-frame-stack-pays-for-itself-as-the-runerror-context-no-pop-on-the-error-path)
- **0031** An inline macro's `cap` is its parse-time grammar, not its build-time grammar · `accepted` 2026-07-28 · [structured-control](decisions/structured-control.md#0031--an-inline-macros-cap-is-its-parse-time-grammar-not-its-build-time-grammar)
- **0030** The top-level unit cache is dead code and is removed · `accepted` 2026-07-27 · [structured-control](decisions/structured-control.md#0030--the-top-level-unit-cache-is-dead-code-and-is-removed)
- **0029** A core operand may be an inline `_macro … _end` (`AMacro`) · `accepted` 2026-07-27 · [structured-control](decisions/structured-control.md#0029--a-core-operand-may-be-an-inline-_macro--_end-amacro)
- **0028** Removing forward jumps unlocks lazy segmentation (follow-up sprint) · `proposed` 2026-07-27 · open as [`T-001`](../tickets/T-001-runtime-block-delimiters.md)/[`T-002`](../tickets/T-002-eol-loses-privilege.md) · [structured-control](decisions/structured-control.md#0028--removing-forward-jumps-unlocks-lazy-segmentation-follow-up-sprint)
- **0027** Non-local exit is dropped without replacement; `break` comes from the condition key · `accepted` 2026-07-27 · [structured-control](decisions/structured-control.md#0027--non-local-exit-is-dropped-without-replacement-break-comes-from-the-condition-key)
- **0026** `if` stays derivable: no `_ifz`/`_ifnz` core instruction · `accepted` 2026-07-27 · [structured-control](decisions/structured-control.md#0026--if-stays-derivable-no-_ifz_ifnz-core-instruction)
- **0025** Loop polarity is positive: `_whilenz` / `_whilelz` · `accepted` 2026-07-27 · [structured-control](decisions/structured-control.md#0025--loop-polarity-is-positive-_whilenz--_whilelz)
- **0024** The loop condition is a key, not a macro · `accepted` 2026-07-27 · [structured-control](decisions/structured-control.md#0024--the-loop-condition-is-a-key-not-a-macro)

## patterns-inline

- **0023** Quirk 3 is only half-solved: core ops are units, expressions are not (supersedes 0012) · `proposed` 2026-07-26 · open as [`T-003`](../tickets/T-003-quirk3-core-ops-are-units.md) · [patterns-inline](decisions/patterns-inline.md#0023--quirk-3-is-only-half-solved-core-ops-are-units-expressions-are-not-supersedes-0012)
- **0022** List consumption and strings become their own sprint; the instruction set is not fixed · `superseded by 0036, 0038` 2026-07-26 · [patterns-inline](decisions/patterns-inline.md#0022--list-consumption-and-strings-become-their-own-sprint-the-instruction-set-is-not-fixed)
- **0021** Statements are a grammar rule, not an engine feature: infix `:` at prec 0, `=`/`#jmp` moved to 10 · `accepted` 2026-07-26 · [patterns-inline](decisions/patterns-inline.md#0021--statements-are-a-grammar-rule-not-an-engine-feature-infix--at-prec-0-jmp-moved-to-10)
- **0020** `slotPrec`'s terminal-followed floor is `loosest` (−1), not 0; `{ … }` is an expression block · `accepted` 2026-07-26 · [patterns-inline](decisions/patterns-inline.md#0020--slotprecs-terminal-followed-floor-is-loosest-1-not-0----is-an-expression-block)
- **0019** `_ntdefer`: a deferred slot is a re-wrapped inline `_macro`, not a new value type · `accepted` 2026-07-26 · [patterns-inline](decisions/patterns-inline.md#0019--_ntdefer-a-deferred-slot-is-a-re-wrapped-inline-_macro-not-a-new-value-type)
- **0018** Capturing a macro's result via a surface `exec` operator, not a core change · `accepted` 2026-07-22 · [patterns-inline](decisions/patterns-inline.md#0018--capturing-a-macros-result-via-a-surface-exec-operator-not-a-core-change)
- **0017** Increment/Decrement: lvalue key-slot, immediate (non-deferred) write-back · `accepted` 2026-07-22 · [patterns-inline](decisions/patterns-inline.md#0017--incrementdecrement-lvalue-key-slot-immediate-non-deferred-write-back)
- **0016** Strict separated-list syntax stays in backlog (comma is optional-separator sugar) · `accepted` 2026-08-10 (proposed 2026-07-22) · [patterns-inline](decisions/patterns-inline.md#0016--strict-separated-list-syntax-stays-in-backlog-comma-is-optional-separator-sugar)
- **0015** `_exec` on Nil is a no-op · `accepted` 2026-07-22 · [patterns-inline](decisions/patterns-inline.md#0015--_exec-on-nil-is-a-no-op)
- **0014** Pattern engine: `_opt`/`_rep`/`_ntcollect` go live · `accepted` 2026-07-22 (proposed 2026-07-20) · [patterns-inline](decisions/patterns-inline.md#0014--pattern-engine-_opt_rep_ntcollect-go-live)
- **0013** `listofvalue` value type (`VList`/`TList`), build + collection only · `accepted` 2026-07-22 (proposed 2026-07-20) · [patterns-inline](decisions/patterns-inline.md#0013--listofvalue-value-type-vlisttlist-build--collection-only)
- **0011** Dispatch revision: expression-with-macro-operand is UExpr (revises 0006) · `accepted` 2026-07-22 (proposed 2026-07-20) · [patterns-inline](decisions/patterns-inline.md#0011--dispatch-revision-expression-with-macro-operand-is-uexpr-revises-0006)
- **0010** Inline macros as a memoised NBuild node (deliberate §4.1 deviation) · `accepted` 2026-07-22 (proposed 2026-07-20) · [patterns-inline](decisions/patterns-inline.md#0010--inline-macros-as-a-memoised-nbuild-node-deliberate-41-deviation)
- **0009** `_opt` absence sets its slots to Nil · `accepted` 2026-07-22 (proposed 2026-07-20) · [patterns-inline](decisions/patterns-inline.md#0009--_opt-absence-sets-its-slots-to-nil)

## bootstrap

- **0012** Quirk 3 (multiple expression-units per line) stays in backlog · `superseded by 0023` 2026-07-20 · [bootstrap](decisions/bootstrap.md#0012--quirk-3-multiple-expression-units-per-line-stays-in-backlog)
- **0008** Legacy corpus migration under v3 semantics · `accepted` 2026-07-17 · [bootstrap](decisions/bootstrap.md#0008--legacy-corpus-migration-under-v3-semantics)
- **0007** Prelude reordered into self-extension dependency layers · `accepted` 2026-07-17 · [bootstrap](decisions/bootstrap.md#0007--prelude-reordered-into-self-extension-dependency-layers)
- **0006** Meta-unit boundary and global-state placement · `accepted` 2026-07-17 · [bootstrap](decisions/bootstrap.md#0006--meta-unit-boundary-and-global-state-placement)
- **0005** `tok` gains a `TNL` newline pseudo-token · `accepted` 2026-07-17 · [bootstrap](decisions/bootstrap.md#0005--tok-gains-a-tnl-newline-pseudo-token)
- **0004** Spec §1 ADT sketch reconciled with the §2/§4/§6 prose · `accepted` 2026-07-17 · [bootstrap](decisions/bootstrap.md#0004--spec-1-adt-sketch-reconciled-with-the-246-prose)
- **0003** Test framework: Alcotest · `accepted` 2026-07-17 · [bootstrap](decisions/bootstrap.md#0003--test-framework-alcotest)
- **0002** Interpreter #1 is a from-scratch rewrite, not a port · `accepted` 2026-07-17 · [bootstrap](decisions/bootstrap.md#0002--interpreter-1-is-a-from-scratch-rewrite-not-a-port)
- **0001** v3 replaces the two-phase buffer model with a single-pass interpreter · `accepted` 2026-07-17 · [bootstrap](decisions/bootstrap.md#0001--v3-replaces-the-two-phase-buffer-model-with-a-single-pass-interpreter)

