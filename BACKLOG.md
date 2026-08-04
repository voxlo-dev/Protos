# Backlog — Protos

Known, understood, deliberately deferred work. One entry per item: what it is, why it is not done,
and what it is entangled with. Not a wishlist — an entry earns its place by being *decided to wait*.

Distinct from the neighbouring docs: `docs/decisions.md` records what was decided, `AGENTS.md`
records the current sprint, `artefacts/{sprint}/` holds one sprint's working papers. This file is
the cross-sprint carry-over.

**Ordering note:** items 1–3 are one knot, not three independent tickets. ADR 0028 and 0023 both say
so explicitly ("should be decided together, not piecemeal"). Item 1 is the entry point; deciding it
alone and building it would prejudge 2 and 3.

---

## 1 — Runtime block delimiters (`_delim { }`), multi-line `{ … }`

- **Effort:** M · **Blocked on:** a design decision, not on code
- **State:** the mechanism is ready. `Lex.cursor`/`next_unit` (ADR 0033) pull one unit at a time, so
  a delimiter registered by the prelude now arrives *before* later units are segmented — the exact
  circularity ADR 0020 named as its limit (iii). What is missing is only the table itself:
  `is_block_opener`/`is_end_opener`/`core_arity` are still hardcoded lists in `lib/lex.ml`.
- **Why deferred:** three viable mechanisms, none obviously right, and the choice writes new
  *language surface* into a core whose whole thesis is minimality (ADR 0026):
  - `_delim OPEN CLOSE` as a meta head — explicit, but grows the core and adds a third piece of
    global runtime state next to the dict and the grammar.
  - derive it from the grammar (any `_t { … _t }` rule is a block) — no new syntax, but ADR 0020
    already called this "too magic", and rules with an accidentally matching shape become blocks.
  - parser-driven continuation (pull the next line when a parse ends incomplete) — no new syntax at
    all, but segmentation becomes deeply grammar-dependent and every real syntax error swallows the
    rest of the file before it is reported.
- **Entangled with:** ADR 0020 (limit iii), ADR 0028, and — the reason it was parked rather than
  decided — the **future function syntax**. Whatever shape a function body takes will lean on block
  delimiters, so committing to a delimiter mechanism now would silently commit to a function shape
  later. Decide the two together.

## 2 — EOL loses its privileged status

- **Effort:** M–L · **Blocked on:** item 1, and a language decision
- **State:** ADR 0021 justified EOL-as-instruction-boundary with `Lbl` holding unit indices and
  `_brz`/`#jmp` setting the instruction pointer. That mechanism is gone (ADR 0027 says so in its own
  consequences). Nothing structural defends EOL any more; a grammar-aware segmenter would make "runs
  to end of line" a *default* rather than a law, allowing multi-line expressions and rule definitions.
- **Why deferred:** the open question is not how, but *what terminates a unit instead*. Answering it
  before item 1 fixes how blocks are recognised would be answering it twice.
- **Knock-on:** `tok`'s `TNL` pseudo-token (ADR 0005) exists only to keep line boundaries alive
  through raw macro bodies. If EOL stops being load-bearing, TNL can shrink or go.

## 3 — The rest of Quirk 3: core ops are units, expressions are expressions

- **Effort:** M · **Blocked on:** nothing technically — see the ordering note
- **State:** ADR 0023 (`proposed`) restated the residue after the statement separator shipped:
  `x = 1 : print 5` works, but `i = i - 1 : _print i` is still a ParseError, because `_print i` is
  dispatched by `Lex.core_arity` self-segmentation and never reaches the Pratt parser. Two routes:
  - **(a)** via item 1 — a `{ … }` block that may span lines can hold *units*, covering half the gap
    without touching the category split.
  - **(b)** tear the category boundary down: `nud` falls back to `parse_core` on a core-op head and
    `node` gains an `NCore` form. This one was **never blocked by the jumps** and is independently
    doable; it is held back only to avoid deciding the knot piecemeal.
- **Entangled with:** ADR 0023, ADR 0020, item 1.

## 4 — Macro bodies parse live (drop the body-parse freeze)

- **Effort:** L · **Blocked on:** an ADR; deliberately closed for now
- **State:** the top level parses live — unit *i* sees the grammar unit *i−1* installed. A macro body
  does not: `ensure_body` segments and parses the **whole** body at first activation under the
  macro's frozen `cap`, and caches it in `macro.parse` forever. Making bodies live means dropping
  both the freeze and the unconditional cache.
- **Why deferred:** it is not a refactor. Dropping the freeze without the cache gives *first
  activation* freeze — order-dependent and strictly worse. Doing it properly needs a gv-versioned
  per-macro cache, i.e. reinstating the invalidation machinery ADR 0030 just deleted, plus
  `--parse-dump` coverage for body parses (otherwise the new surface has no regression net).
- **Decided against, for now:** ADR 0031 kept the `cap` freeze precisely because it is what allows
  `macro.parse` to be one cache with no invalidation. Reopening this is a sprint, not a cleanup.

## 5 — Collapse the `body` record (housekeeping)

- **Effort:** XS · **Blocked on:** item 4
- `type body = { units : unit_parse array }` is a one-field record. Collapsing it to the bare array
  is trivial — and pointless to do now: if item 4 ever lands, `body` becomes a cursor with more
  fields and the collapse is undone. Listed so nobody "cleans it up" in isolation.

## 6 — `_pack` / `_unpack` / `_unpackmacro` (Token-Quotation und Splicing)

- **Effort:** `_unpackmacro` S, `_unpack` L · **Blocked on:** the sequence/string type; `_unpack`
  additionally on an ADR of its own
- **State:** sketched during the arrays/strings concept round, not designed. Three related ideas:
  `_pack … _end` collects quoted tokens into a string sequence, `_unpack <key>` feeds a token
  sequence back into the parser, `_unpackmacro <key>` turns one into a macro value. Together they
  close the loop between the sequence type and `macro` — a program could compute its own syntax,
  the self-extension thesis taken to its end.
- **Why deferred:** the two halves have very different costs and must not be taken as one item.
  - `_unpackmacro` becomes **nearly free** once strings and the planned `_t` → `_word` unification
    exist: a macro already *is* a `tok list`, so this is a conversion, not a mechanism. One opcode,
    after the sequence type lands.
  - `_unpack` re-enters the **parser** at runtime and is the risky half: which grammar version
    applies, and §1.2 forbids a unit from influencing its own parse. Own ADR, not a feature.
- **Not a replacement for `_ntdefer`:** `_ntdefer` works at *parse* time on a **precedence-delimited**
  slice — exactly what a raw token scan cannot do (konzept §3.4b: `a and b or c`). `_unpackmacro`
  works at run time on a finished sequence. Different problems.
- **Entangled with:** the `_t` → `_word` unification, the sequence type, and §7.2 (Wand) — computed
  syntax is precisely the observability the triviality result is about.

---

## Also open, tracked elsewhere

Not restated here — see the ADRs:

- **Lists & strings** — list consumption is unbuilt and lists stay inert; strings are missing from
  the value model entirely. Their instruction set is deliberately left open so the two get designed
  against one another (ADR 0022). Strict separated-list syntax folds in (ADR 0016).
- **Non-local exit** — `return`/`break` across frame boundaries went away with the labels and has no
  replacement; the one-shot-loop idiom covers it at the cost of readability in `IF_ELSE_M`
  (ADR 0027, ADR 0026). Revisit if the prelude's control-flow section becomes unmaintainable.
- **`:` separates, it does not terminate** — `a : b :` is a ParseError; fixing it needs a led rule to
  accept `_opt` after its lead slot, a real (small) engine change (ADR 0021). Guarded by
  `corpus/stmt-sequence-trailing`.
