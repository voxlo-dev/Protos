# Sprint — grammar-values

Date: 2026-11-04 · template: `~/.agents/skills/shape/templates/SPRINT_TEMPLATE.md`

## Goal

**A grammar becomes a value.** Today there is one global grammar. Every sub-language
(`ebnf … end`, `regex … end`, comments, strings) captures raw text with `_quote`, then drives it
through `_exec` while its rules shadow the host's and `_unrule`s them afterwards. That cannot
nest, lets host leds fold into the scope, reports errors against a synthesised stream, and makes
`//` need a space. This sprint makes a grammar something a program holds and names. A slot parses
its contents under exactly that grammar (`_bindin`), and `_parse` does the same for a runtime
string, absorbing `_lexmatch`. Strings and comments become lexical rules. Comments use a new
trivia mode, a match the lexer discards like whitespace. That leaves `_quote` without a user, so it
leaves the kernel. `_glued` (`T-057`, carried over) adds adjacency to patterns. This is roadmap
sprint 3 because the kernel that `T-036` cuts must know whether grammars are values and whether
`_quote` is kernel.

**Acceptance signal:**
- `ebnf … end` and `regex … end` parse their notation through `_bindin` under their own grammar
  only. A host operator no longer folds inside, and a sub-language nests inside itself.
- `_parse L S` reads a string under a rule or grammar value and replaces `_lexmatch` everywhere
  (`toint`/`tofloat` included).
- ProScript's strings, chars and comments are lexical rules, and `//note` is a comment.
- `_quote` is gone from the kernel. ProScript offers a raw-text quote as an ordinary rule.
- A pattern can require two tokens to touch (`_glued`), so `f(x)` and `f (x)` are told apart.
- `T-043` is decided: implemented, or closed as covered by `_bindin`.
- The whole corpus and every example are green.

## Non-goals

- **The kernel cut** (`T-036`). This sprint settles what it inherits (grammar values, no
  `_quote`). Which layer owns them is not decided here.
- **Grammar values as first-class data beyond parsing.** Comparing, printing or iterating a
  grammar's rules is out of scope, beyond what the dump needs.
- **Errors as values / `_try`** (`T-017`). `_parse` declines the way `_lexmatch` does today. It
  adds no error channel.
- **Escaping inside string literals** as kernel knowledge. Escaping stays a grammar question
  (konzept §3.4a).

## Behaviour context

No `behaviour.md`. `konzept.md` is the slice. What holds today:

- §3.1 / ADR 0109, 0112: the grammar is one persistent, versioned map. A change is global and
  reaches every frame on the stack. "There is no grammar scope." A rule is a value (ADR 0089).
- §3.2 / ADR 0113: a rule's body parses under its macro's capture plus the rule itself. Captures
  are grammar snapshots already.
- §3.4a / ADR 0119, 0084: `_quote` binds the exact source text between two grammar-given
  delimiters, ends at the first closing token, may close on `EOL` without consuming it, and has no
  escaping. Comments are `_quote` rules whose macro discards the slot.
- §3.4d / ADR 0129–0134: lexical rules (`_lexrule`/`_lexsplit`) match characters by longest
  match. A rule may name whitespace (ADR 0130). Actions run at parse time and can decline.
  `_lexmatch R S` matches a whole string and returns S on failure.
- §3.4 / ADR 0093, 0131: rule groups parse in lockstep. `_glued` is decided but not built.
- §6.5 / ADR 0053: `_exec` on a string is a nested top level under the current grammar.
- §9: `ebnf.prs` and `regex.prs` scope their notation by `_quote` + `_exec` + `_unrule`. ProScript
  comments are `_quote` rules (`//` needs a trailing space).

What shall change:

- §3.1: grammars become values a program can build and hold. "There is no grammar scope" gives
  way to a scope per slot (ADR 0141).
- §3.4: a slot sort `_bindin G X` (ADR 0141), and `_glued` (ADR 0131).
- §1.3a: a slot-led `_rep` with a closed anchor behind it runs across line ends (ADR 0147).
- §3.4a: `_quote` leaves the kernel (ADR 0143).
- §3.4d: `_parse` replaces `_lexmatch` (ADR 0142). Lexical rules get a trivia mode (ADR 0144).
- §9: `ebnf.prs`/`regex.prs` on `_bindin`, strings and comments as lexical rules, a ProScript
  quote rule.

## Decisions

- [0141](sprint-decisions.md#0141--grammars-are-values-and-a-slot-can-parse-under-one) A grammar is a value, and a slot `_bindin G X` parses its contents under exactly G, with no host rules (`T-045`)
- [0142](sprint-decisions.md#0142--_parse-reads-a-string-under-a-rule-or-grammar-and-replaces-_lexmatch) `_parse L S` reads a string under a rule or grammar value and replaces `_lexmatch` (`T-045`)
- [0143](sprint-decisions.md#0143--_quote-leaves-the-kernel) `_quote` leaves the kernel. ProScript offers a raw-text quote as an ordinary rule (`T-062`)
- [0144](sprint-decisions.md#0144--trivia-lexical-rules-strings-and-comments-move-to-the-lexer) Lexical rules get a trivia mode. ProScript's comments become trivia rules, its strings and chars lexical rules (`T-062`)
- [0145](sprint-decisions.md#0145--_glued-is-a-zero-width-assertion-before-a-terminal-or-a-slot) `_glued` is a zero-width assertion before a terminal or a slot (`T-057`)
- [0146](sprint-decisions.md#0146--_bindin-is-a-body-slot-under-g-plus-its-own-rule-and-a-grammar-is-a-list-of-rules) `_bindin` joins the `_bindbody` family (balance extent, re-chunk under G, G plus its own rule); `_collect` binds the list of values; a grammar is a rule value or a list of them; `_parse` yields that list (`T-045`)
- [0147](sprint-decisions.md#0147--a-slot-led-_rep-a-terminal-must-follow-continues-across-a-line-end) A slot-led `_rep` a terminal must follow continues across a line end; `regex.prs` groups are a rule again (`T-064`)
- [0148](sprint-decisions.md#0148--_till-p-and-line-anchors-in-lexical-patterns) Lexical `_till P` and the `BOL`/`EOL` anchors; the two-delimiter form is ProScript sugar (`T-062`)
- [0149](sprint-decisions.md#0149--trivia-rules-are-tried-first-live-in-sep-and-never-fail-the-tokenizer) Trivia rules are tried first, live in `sep`, and never fail the tokenizer; strings are exact text (`T-062`)
- [0150](sprint-decisions.md#0150--no-unit-role-a-section-in-another-language-is-a-_bindin-slot) No unit role: a section in another language is a `_bindin` slot (`T-043`)
- [0151](sprint-decisions.md#0151--_unit-leaves-the-kernel) `_unit` leaves the kernel (`T-043`)
- [0152](sprint-decisions.md#0152--rule-constructors-build-values-_activate-and-_deactivate-install-and-withdraw) Rule constructors build values; `_activate`/`_deactivate` install and withdraw (`T-065`)

---

## Board

### Tickets

- [`T-057`](../../backlog/T-057-glued-pattern-element.md) An adjacency pattern element (`_glued`) — A pattern cannot ask whether two tokens touch; `_glued` matches only when the next token has no whitespace before it, so `a.b`, `f(x)` vs `f (x)` or `x++` vs `x ++` become distinguishable · to test · [spec](spec_glued.md)
- [`T-045`](../../backlog/T-045-grammar-scoped-slot.md) A slot parsed under another grammar — A sub-language (EBNF, a DSL) can only be scoped today by capturing raw text with `_quote` and driving it through `_exec` while its rules shadow the host's — decide whether a slot can name the grammar its contents parse under (`_bindin G X`) · to test · [spec](spec_bindin.md)
- [`T-064`](../../backlog/T-064-slot-led-rep-across-newline.md) A slot-led `_rep` inside closed delimiters stops at a line end — `( _rep _collect _bind X _end )` stops at a newline although `)` must still follow, so a group cannot span lines; `regex.prs` folds groups by hand to get around it · to test
- [`T-062`](../../backlog/T-062-strings-comments-lexical.md) Strings and comments as lexical rules — ProScript's strings and comments are `_quote` rules at parse level with known quirks (`//` needs a space, `/* */` ends via tokens); with lexical rules crossing whitespace explicitly (ADR 0130) they could be regular rules — decide the move and what `_quote` is for afterwards · to test · [spec](spec_lexical_literals.md)
- [`T-043`](../../backlog/T-043-unit-rule-role.md) A rule role that owns a whole unit — A third role beside nud/led, tried at the start of every unit before the Pratt loop, so a headless pattern like `_rep _collect _binddefer LINE _end` can receive a whole line as one list — deferred by ADR 0094 until a program needs it · to test · [spec](spec_unit_out.md)
- [`T-065`](../../backlog/T-065-grammar-without-install.md) Building a grammar value without installing its rules — `_rule` installs at once, so a grammar for `_bindin` is built rule by rule with an `_unrule` behind each, and the rule is live in the host meanwhile · to test · [spec](spec_activate.md)
