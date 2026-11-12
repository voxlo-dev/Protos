# Decisions — sprint minimal-kernel

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0153 — Kernel ops are judged by purpose, not only by count

- **Ticket:** none, settled in the sprint planning

The kernel line so far (ADR 0071, 0074, 0081, konzept §6.2's "no `_ifz`, because the surface can
build it") treated a smaller instruction set as better by default. `T-036` inherits that framing:
two instructions, a quote, everything else moved out. The last sprint already went the other way
once: splitting `_rule` from `_activate` (ADR 0152) added an op and made both readable, because
one op no longer built *and* installed.

Minimality stays a criterion, but it is weighed against usability and understandability. Every
kernel op has one unambiguous purpose, and an op that carries two meanings is a candidate for a
split even if that grows the kernel. A merge or move that removes an op is welcome when it
makes no remaining op harder to understand.

This sets the measure for `T-017` (whether the loop ops split into loop, branch and exit),
`T-066` (the review checks purpose and refactoring potential, not only what could move up) and
`T-036` (the layer model is chosen for clarity as well as size).

## 0154 — Non-local exit is one dynamic mechanism with tags as values

- **Ticket:** `T-017`

ADR 0027 dropped non-local exit, so `return` needs a flag and a nested `if`, and an error ends the
program with a key name as its message. `return`, `break` and a catchable error all unwind to an
enclosing activation and carry a value, so the mechanism is one. The open part was how a throw
finds its target. Purely dynamic tags (Lisp `catch`/`throw`) have the classic flaw: a block passed
to a user-defined `each` would `return` out of `each`. Lexical escapes in the kernel avoid it, but
they cost a second op pair. That fix does not need the kernel, though. A tag is any value, so
`define` can create a fresh one per activation and bind it in the function's scope. Under
ADR 0101 a slot body runs at its call site, sees that scope, and finds its own function's tag.

- **Kernel:** `_catch T M` activates `M` like `_exec` and yields its result, or the value of a
  `_throw T V` whose `T` equals its tag (the innermost match wins).
- **Kernel errors** (all four classes and the depth limit) are thrown to the dict default `ERROR`
  as `[KIND, MESSAGE, WHERE]`, three strings. `WHERE` holds the line, the source and the frame
  chain, formatted at the throw while the stack is intact. An uncaught one prints as today. A user
  may throw any value to `ERROR`; what a user error looks like is policy. Records are `T-061`'s.
- **ProScript policy:** `return`, `break` and `try` are built over fresh tags. `try` tells an
  error from a normal result with a flag set after the body, so `_catch` needs no handler.
- **Unwinding:** a throw pops every frame it leaves, which supersedes ADR 0032. Nothing rolls
  back: dict writes and `_activate`/`_deactivate` stay, and only frame-own grammar deltas go with
  their frames. Closing namespaces are read through, as for the result register. A throw passes
  through a `_exec`-driven string. Out of a parse-time action, it discards the half-parsed unit
  (no cache, no memo). A throw with no matching `_catch` on the stack becomes a catchable
  RunError at the throw site, and that covers a dead target such as a stored block's `return`.

Konzept §6.3 is amended, not dropped. There are still no labels, no instruction pointer and no
re-entry, and a throw goes outward once. No unit is reached twice. What changes is that unwinding
to an enclosing `_catch` is a second way to leave a frame. Correctness of `return` rests on the
fresh-tag convention. A library that uses a fixed tag gets the dynamic flaw back, which is a
library bug, not a kernel one. Where `_catch`/`_throw` live (kernel, primitive, `core.prs`) is
`T-036`'s call.

## 0155 — The loop ops split by purpose

- **Ticket:** `T-017`

`_whilenot0` was a loop, the conditional (the one-shot loop under `IF_M`/`IF_ELSE_M`) and
`break` (writing its key) in one op. `_whileneg` existed only so `ISNEG_M` could test a sign.
That is the minimality-over-clarity trade ADR 0026 made and ADR 0153 reopens. Three cuts were
weighed. Keeping both loops left `if` riding a loop. A bare `_loop M` with `_throw` as the only
exit would cost every `while` a `_catch` and a fresh tag. The middle cut was chosen:

- **`_while K M`** (renamed `_whilenot0`) loops while the key `K` reads non-zero, re-read before
  every iteration. Writing `K` still ends it, and `_throw` adds a non-local exit.
- **`_if V T E`** branches on a value with fixed arity 3: `V` true when non-zero (a non-number is
  a RunError), `T` activated when true, `E` when false, `E` may be `NIL`. It yields the branch's
  result, or Nil.
- **`_sign X`** returns −1, 0 or 1 and replaces `_whileneg`. `ISNEG_M` and the one-shot idiom
  disappear from ProScript.

Every op now does one thing: repeat, branch, compare, exit. The names are the working names;
`T-036` places them.
