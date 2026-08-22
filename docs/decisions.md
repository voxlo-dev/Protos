# Decisions — Protos

<!-- CONTRACT (binding):
  - The flat, append-only INDEX of every settled decision, newest on top — one line each, so
    "what is already settled here?" stays a single cheap read and nothing gets re-litigated.
    Follow the link for the reasoning: forces, options and rationale live in the sprint that
    settled it, `artefacts/{sprint}/sprint-decisions.md`.
  - NNNN is the decision's own number, the next free one at append time. It is what
    `superseded by` points at, and it works for decisions that never had a ticket.
  - Settled only. An open question is *work*: a `decision` ticket on a board.
  - Append-only. To overturn, append the new decision and mark the old line
    `superseded by NNNN`.
  - Writers: `open-sprint` (what the planning settled) · `maintain-docs` (settled inside a
    run) · `close-sprint` (any done `decision` ticket not yet recorded). Each writes the
    `sprint-decisions.md` section and this line in the same move.
  - SPLIT when long → one file per year/area under `decisions/`, this stays the index.
-->

<!-- Numbering is global and continuous; the sprint is filing, not a namespace.
     Next free number: 0088. Entries up to 0078 predate the ticket board, so none
     of them names a ticket — the reasoning is in the linked sprint file. -->

- **0087** Eine wertlose Unit überschreibt das Ergebnisregister eines Rumpfes nicht; wie Frame 0 gewinnt die letzte Unit MIT Wert (re-motivates 0073) · `accepted` 2026-08-22 · [unit-boundaries](../artefacts/unit-boundaries/sprint-decisions.md)
- **0086** `_unit` heisst Statement: eine markierte Nud-Regel betritt `led_loop` nicht, ein Statement ist kein Operand (completes 0082) · `accepted` 2026-08-22 · [unit-boundaries](../artefacts/unit-boundaries/sprint-decisions.md)
- **0085** `_bindbody`: ein Slot, dessen Ausdehnung Units sind statt Präzedenz; `body_floor` trennt FOLLOW-Vererbung von „etwas ist offen" (T-001, completes 0080) · `accepted` 2026-08-22 · [unit-boundaries](../artefacts/unit-boundaries/sprint-decisions.md)
- **0084** Ein Quote konsumiert einen schliessenden Zeilenumbruch nicht (T-008) · `accepted` 2026-08-22 · [unit-boundaries](../artefacts/unit-boundaries/sprint-decisions.md)
- **0083** Am Zeilenumbruch entscheiden drei Anwärter in fester Reihenfolge: Fortsetzung, erwartetes Terminal, EOL-Regel (T-002, refines 0079) · `accepted` 2026-08-22 · [unit-boundaries](../artefacts/unit-boundaries/sprint-decisions.md)
- **0082** `_unit` markiert eine Regel als Statement: Wrapper um den Pattern-Wert, nicht Kopf-Variante (T-002) · `accepted` 2026-08-22 · [unit-boundaries](../artefacts/unit-boundaries/sprint-decisions.md)
- **0081** Das Newline-Terminal ist `"\n"`, geschrieben als Dict-Default `EOL` (T-002) · `accepted` 2026-08-22 · [unit-boundaries](../artefacts/unit-boundaries/sprint-decisions.md)
- **0080** Blockdelimiter bleiben grammatikgetrieben; `_delim` wird nicht gebaut (T-001, closes 0028) · `accepted` 2026-08-22 · [unit-boundaries](../artefacts/unit-boundaries/sprint-decisions.md)
- **0079** Die Unit-Grenze entsteht im Parser; EOL ist ein Default, kein Gesetz (T-002, closes 0028, supersedes the EOL half of 0021) · `accepted` 2026-08-22 · [unit-boundaries](../artefacts/unit-boundaries/sprint-decisions.md)
- **0078** `_read` behält sein Ziel (ADR 0061); `_setnth`/`_append` spalten auf Mutation-vs-Konstruktion an der Oberfläche, nicht an der Implementierung (T-028) · `accepted` 2026-08-21 · [core-expressions](../artefacts/core-expressions/sprint-decisions.md)
- **0077** Ein Pattern-Element ist ein Ausdruck (T-007) · `accepted` 2026-08-20 · [core-expressions](../artefacts/core-expressions/sprint-decisions.md)
- **0076** Die Bootstrap-Zuweisung `KEY = <meta-block>` fällt; `_store NAME _macro … _end` bindet vor `=` · `accepted` 2026-08-20 · [core-expressions](../artefacts/core-expressions/sprint-decisions.md)
- **0075** Ein nebeneinandergestellter Operand ist ein Atom: eine Konstante (`tightest`) für Kern-Ops, `_pattern` und `_rule` (generalises 0069) · `accepted` 2026-08-20 · [core-expressions](../artefacts/core-expressions/sprint-decisions.md)
- **0074** Inline und benannt sind dasselbe: die Meta-Ebene ist die Ausdrucks-Ebene (generalises 0010) · `accepted` 2026-08-20 · [core-expressions](../artefacts/core-expressions/sprint-decisions.md)
- **0073** Ein Makro liefert den Wert seiner letzten Unit, ohne Nil-Sonderregel · `accepted` 2026-08-20 · [core-expressions](../artefacts/core-expressions/sprint-decisions.md)
- **0072** Kein Kern-Op schreibt implizit zurück; ein Effekt wird geschrieben · `accepted` 2026-08-20 · [core-expressions](../artefacts/core-expressions/sprint-decisions.md)
- **0071** Die Kategorie-Trennung fällt: ein Kern-Op ist ein Ausdruck (supersedes 0023) · `accepted` 2026-08-20 · [core-expressions](../artefacts/core-expressions/sprint-decisions.md)
- **0070** Rank is not a property of the language; the static guard judges only literals · `accepted` 2026-08-20 · [pattern-slots](../artefacts/pattern-slots/sprint-decisions.md)
- **0069** A `_rep` element's precedence comes from its separator, not from the rule · `accepted` 2026-08-20 · [pattern-slots](../artefacts/pattern-slots/sprint-decisions.md)
- **0068** The list grammar becomes strict; the comma is a mandatory separator, not optional sugar · `accepted` 2026-08-20 · [pattern-slots](../artefacts/pattern-slots/sprint-decisions.md)
- **0067** The sort becomes observable at runtime via `_typeof`, rather than buying backtracking · `accepted` 2026-08-19 · [pattern-slots](../artefacts/pattern-slots/sprint-decisions.md)
- **0066** `_opt` is gated on its own FOLLOW, not on a leading terminal · `accepted` 2026-08-19 · [pattern-slots](../artefacts/pattern-slots/sprint-decisions.md)
- **0065** Sort and arity are properties of the pattern, not of the key · `accepted` 2026-08-19 · [pattern-slots](../artefacts/pattern-slots/sprint-decisions.md)
- **0064** A rule expression is statically untyped; the guard stops judging it · `accepted` 2026-08-17 · [proscript-fixes](../artefacts/proscript-fixes/sprint-decisions.md)
- **0063** Reading a sequence does not coerce; building one does · `accepted` 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0062** One led rule per token; the youngest wins and the rest are unreachable · `accepted` 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0061** A string read from a file remembers which file, for error messages only · `accepted` 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0060** 0056's predicted dispatch adjustment was unnecessary · `accepted` 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0059** `_word` is an operand keyword; core instructions stay unnestable · `accepted`, superseded by 0071 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0058** ProScript is a program, not part of the interpreter · `accepted` 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0057** The source designation sits on the token, and paths resolve against cwd · `accepted` 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0056** A terminal is a string; the pattern element stays, and gains a nud · `accepted`, superseded by 0077 for the claim that a pattern body never sees the grammar (the rest — `PTerm` survives, `_word` is its nud — stands) 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0055** The core instruction names are renamed in one pass · `accepted` 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0054** A source has an identity, and errors name it · `accepted` 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0053** Import is `_exec` on a string, driven live · `accepted` 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0052** stdin becomes `_input` and yields a string · `accepted` 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0051** File I/O is two ops on whole files, not handles · `accepted` 2026-08-15 · [file-io-names](../artefacts/file-io-names/sprint-decisions.md)
- **0050** The frame chain names each macro's definition line · `accepted` 2026-08-15 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0049** An error points at its token, and says when it was parsed lazily · `accepted` 2026-08-15 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0048** Tokens carry their source line; the unit loop reports it · `accepted` 2026-08-15 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0047** The tokenizer's line comment moves from `;` to `//` · `accepted` 2026-08-15 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0046** A macro that activates foreign code needs its own loop key · `accepted` 2026-08-10 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0045** A list literal is an expression with a value · `accepted` 2026-08-10 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0044** `_quote`: literal syntax is bootstrapped, no character is pre-assigned · `accepted` 2026-08-10 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0043** `tok` carries its source text, not an offset · `accepted` 2026-08-10 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0042** `_float`/`_int` are operand keywords, not opcodes · `accepted`, superseded by 0071 (the semantics stand; they are opcodes now) 2026-08-08 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0041** `_quote`: literal syntax is bootstrapped; no character is pre-assigned · `accepted`, superseded by 0077 for the claim that a pattern body never sees the grammar (the rest — `_quote` stays grammar-driven, not lexical — stands) 2026-08-08 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0040** `_type` comes before sequence consumption · `accepted` 2026-08-08 · `superseded by 0065` · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0039** `string` is the char case of the sequence; zero string instructions · `accepted` 2026-08-08 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0038** The sequence core is four opcodes; iteration and allocation are derived · `accepted` 2026-08-08 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0037** Value semantics with structure sharing; a reference is a key · `accepted` 2026-08-08 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0036** An element-typed sequence, not pointers · `accepted` 2026-08-08 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0035** Arithmetic loses its type dimension · `accepted` 2026-08-08 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0034** Real `int`/`float`/`string` in the interpreter · `accepted` 2026-08-08 · [sequences-types](../artefacts/sequences-types/sprint-decisions.md)
- **0033** Top-level segmentation is a pull cursor (realises the top-level half of 0028) · `accepted` 2026-07-28 · [structured-control](../artefacts/structured-control/sprint-decisions.md)
- **0032** The frame stack pays for itself as the `RunError` context; no pop on the error path · `accepted` 2026-07-28 · [structured-control](../artefacts/structured-control/sprint-decisions.md)
- **0031** An inline macro's `cap` is its parse-time grammar, not its build-time grammar · `accepted` 2026-07-28 · [structured-control](../artefacts/structured-control/sprint-decisions.md)
- **0030** The top-level unit cache is dead code and is removed · `accepted` 2026-07-27 · [structured-control](../artefacts/structured-control/sprint-decisions.md)
- **0029** A core operand may be an inline `_macro … _end` (`AMacro`) · `accepted`, superseded by 0071 2026-07-27 · [structured-control](../artefacts/structured-control/sprint-decisions.md)
- **0028** Removing forward jumps unlocks lazy segmentation (follow-up sprint) · `proposed` 2026-07-27 · superseded by 0079/0080 · [structured-control](../artefacts/structured-control/sprint-decisions.md)
- **0027** Non-local exit is dropped without replacement; `break` comes from the condition key · `accepted` 2026-07-27 · [structured-control](../artefacts/structured-control/sprint-decisions.md)
- **0026** `if` stays derivable: no `_ifz`/`_ifnz` core instruction · `accepted` 2026-07-27 · [structured-control](../artefacts/structured-control/sprint-decisions.md)
- **0025** Loop polarity is positive: `_whilenz` / `_whilelz` · `accepted` 2026-07-27 · [structured-control](../artefacts/structured-control/sprint-decisions.md)
- **0024** The loop condition is a key, not a macro · `accepted` 2026-07-27 · [structured-control](../artefacts/structured-control/sprint-decisions.md)
- **0023** Quirk 3 is only half-solved: core ops are units, expressions are not (supersedes 0012) · `superseded by 0071` 2026-07-26 · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0022** List consumption and strings become their own sprint; the instruction set is not fixed · `superseded by 0036, 0038` 2026-07-26 · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0021** Statements are a grammar rule, not an engine feature: infix `:` at prec 0, `=`/`#jmp` moved to 10 · `accepted` 2026-07-26 · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0020** `slotPrec`'s terminal-followed floor is `loosest` (−1), not 0; `{ … }` is an expression block · `accepted` 2026-07-26 · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0019** `_ntdefer`: a deferred slot is a re-wrapped inline `_macro`, not a new value type · `accepted` 2026-07-26 · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0018** Capturing a macro's result via a surface `exec` operator, not a core change · `accepted` 2026-07-22 · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0017** Increment/Decrement: lvalue key-slot, immediate (non-deferred) write-back · `accepted` 2026-07-22 · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0016** Strict separated-list syntax stays in backlog (comma is optional-separator sugar) · `accepted` 2026-08-10 (proposed 2026-07-22) · `superseded by 0068` · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0015** `_exec` on Nil is a no-op · `accepted` 2026-07-22 · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0014** Pattern engine: `_opt`/`_rep`/`_ntcollect` go live · `accepted` 2026-07-22 (proposed 2026-07-20) · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0013** `listofvalue` value type (`VList`/`TList`), build + collection only · `accepted` 2026-07-22 (proposed 2026-07-20) · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0012** Quirk 3 (multiple expression-units per line) stays in backlog · `superseded by 0023` 2026-07-20 · [interpreter-init](../artefacts/interpreter-init/sprint-decisions.md)
- **0011** Dispatch revision: expression-with-macro-operand is UExpr (revises 0006) · `accepted` 2026-07-22 (proposed 2026-07-20) · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0010** Inline macros as a memoised NBuild node (deliberate §4.1 deviation) · `accepted` 2026-07-22 (proposed 2026-07-20) · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0009** `_opt` absence sets its slots to Nil · `accepted` 2026-07-22 (proposed 2026-07-20) · [patterns-inline](../artefacts/patterns-inline/sprint-decisions.md)
- **0008** Legacy corpus migration under v3 semantics · `accepted` 2026-07-17 · [interpreter-init](../artefacts/interpreter-init/sprint-decisions.md)
- **0007** Prelude reordered into self-extension dependency layers · `accepted` 2026-07-17 · [interpreter-init](../artefacts/interpreter-init/sprint-decisions.md)
- **0006** Meta-unit boundary and global-state placement · `accepted` 2026-07-17 · [interpreter-init](../artefacts/interpreter-init/sprint-decisions.md)
- **0005** `tok` gains a `TNL` newline pseudo-token · `accepted` 2026-07-17 · [interpreter-init](../artefacts/interpreter-init/sprint-decisions.md)
- **0004** Spec §1 ADT sketch reconciled with the §2/§4/§6 prose · `accepted` 2026-07-17 · [interpreter-init](../artefacts/interpreter-init/sprint-decisions.md)
- **0003** Test framework: Alcotest · `accepted` 2026-07-17 · [interpreter-init](../artefacts/interpreter-init/sprint-decisions.md)
- **0002** Interpreter #1 is a from-scratch rewrite, not a port · `accepted` 2026-07-17 · [interpreter-init](../artefacts/interpreter-init/sprint-decisions.md)
- **0001** v3 replaces the two-phase buffer model with a single-pass interpreter · `accepted` 2026-07-17 · [interpreter-init](../artefacts/interpreter-init/sprint-decisions.md)
