# Behaviour — coreutils

`kernel/coreutils.prs`, the language-neutral layer below every language: list and string utilities,
rulesets, modules, delimiter pairs and token groups, printing and dumps. Index:
[`behaviour.md`](../behaviour.md).

## Loading

- A program loads coreutils with the prelude's `_coreutils`, once; the call yields the handle
  `"coreutils.prs"` (see [prelude](prelude.md#_coreutils)).
- Every word is a `_name`, so a language keeps the plain words. Every operand is a value: a word in
  kernel code is written `_word x`.
- Every rule activates on load and stays in force through any language's unload; `_unload` of the
  coreutils handle takes back all of them, `_eq` and `_each` included.
- After loading, the current ruleset is `main`.

## Utilities

- `_list A B …` — a list of its operands; `_text C …` — a string of the code points C. Both run to the end
  of the line, so either is the last operand there.
- `_each X L M` — runs M once per element of L, the element stored in the key X. It is a scope: an
  activation made in M ends with that iteration. M runs at its own site.
- `_cat A B` — B's elements after A's, of A's sequence type.
- `_slice L FROM TO` — the elements FROM to TO − 1: a string from a string, a list from anything else.
  `_init L` all but the last, `_last L` the last element.
- `_join L SEP` — the strings of L with SEP between them.
- `_not A` — 1 when A is 0, else 0.
- `_eq A B` — 1 when A and B are equal, else 0. Values of different type ids are unequal; sequences
  compare element by element, numbers and chars by value, anything else by its kernel form.
- `_prefix P S` — 1 when S starts with P; `_contains S T` — 1 when T occurs in S.
- The blanks by name, since no word can hold them: `_SPACE`, `_TAB`, `_CR` (one-char strings) and
  `_BLANKS`, all four with `EOL`.

## Rulesets

- A ruleset is a named list of rules. Its handle is the name, a string: what loading coreutils, a
  language or a module yields, and what `_unload` takes.
- One ruleset is current at a time. `_set RULE` activates RULE and files it in the current ruleset, which
  is created empty if an unload dropped it; it yields RULE.
- `_ruleset NAME` makes NAME current, created empty if missing; an existing ruleset keeps its rules.
- `_unload HANDLE` deactivates every rule of that ruleset and drops it.
- Activations follow the scope rule of the kernel: `_set` inside a scope files a rule that ends with that
  scope.

## Modules

- `_import PATH` loads the file PATH once as a module and yields its handle, the file name without
  directories. The path resolves like `_read`, against the importing file's directory; two files of one
  name count as one module.
- While a module loads, its ruleset is current; afterwards the importer's is current again.
- A module is read under the prelude, coreutils and its own imports alone: every filed rule of the
  importer is held back while it loads and active again after it, and the module's rules are made younger
  than everything before its import. A module written in a language therefore imports that language
  itself, before its own lines need it.
- Importing a module already loaded loads nothing: it activates again, for the importer, every rule of
  that module and, transitively, of the modules it imported that is not active.
- `_unload` of a module's handle makes it importable again.
- A module whose load fails is unloaded, the importer's rules come back, and the error passes on; a later
  import tries afresh.

## Delimiter pairs and token groups

Each yields its rule, filed in the current ruleset.

- `_comment O C` — trivia from O to the first C; `EOL` as C is the line-end anchor.
- `_tokengroup S` — a run of chars from S is one token.
- `_tokensingle S` — each char of S stands alone.

## Printing and dumps

- `_string V` — V as text: a string is itself; a list is `TYPE = [ E1 E2 … ]`, its elements bare — a
  string element as its text, a nested list as `[ … ]` — and TYPE its type name (`seq(int)`,
  `seq(seq(nil))`, a list of strings `seq(string)`); any other value the kernel's form.
- `_print V` — streams `_string V` and a line break, and yields V.
- `_keys` — every key the program and the layers wrote, sorted, without the pre-filled `__` keys.
- `_dump` — the dict as text, one `KEY : VALUE` line per key of `_keys`; a debug view.
