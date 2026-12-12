# Decisions — sprint compiled-bodies

Template: `~/.agents/skills/shape/templates/SPRINT_DECISIONS_TEMPLATE.md`

## 0202 — `compiled-bodies` runs without a speed target

- **Ticket:** none, settled in the sprint planning; amends 0160

ADR 0160 scheduled `T-077` for the case that the kernel build missed the August speed (bubblesort
n=200 ≈ 0.47 s). That case did not happen: `0.2.0` runs it in about 0.19 s. The sprint is still
wanted, so it needs a reason other than the budget, and either a new target or none.

Decided: the sprint lowers the cost floor of a rule reduction without a numeric target. Each
performance run is measured with `bench/bench.py` in one session against the build before it, no
case may get slower, and the gain is recorded. A fixed target (2x) was rejected because which steps
pay is itself open; a target set after a first measurement was rejected as one more gate before any
build.

`T-077` leaves Draft as a decision ticket (which step, what invalidates, the fallback cost) with its
two steps cut as build tickets, `T-125` (inline single-op bodies) and `T-126` (closures over cached
units); the decision may drop either. `T-123` and `T-113` join as the known slow spots. The kernel
review `T-103` and the benchmark in the test framework `T-098` stay out.

## 0203 — `define` keeps its semantics; the bench runs both forms

- **Ticket:** `T-123`; spec `spec_define-and-lex-speed.md`

Measured (quicksort n=600, one session): a `define` call costs what a lambda call costs (0.153 s
with every function at top level, lambda 0.148 s); the nested bench copy takes 0.364 s because each
call installs and withdraws its inner `define`s, and each change is applied to every frame on the
stack (`Frame.propagate`, ~127 ms of the ~210 ms gap); `DEFINE_M`'s pattern cutting, coreutils
filing and fresh parses make most of the rest.

Decided: `define` stays as it is — an inner `define` is installed per call, in the caller's scope.
Installing it once would change when the rule is visible and what it closes over, a language change
for speed that the sprint excludes. The cost is cut beneath it instead: the deferred propagation of
ADR 0204 and a `DEFINE_M` that builds each pattern once. The benchmark keeps the frozen `define`
copies, so it stays comparable with `0.1.0`, and adds frozen lambda copies of today's examples as
cases of their own, so it measures the current idiom too; timing the live examples stays `T-098`.
The two forms stay pure: a `define` case uses no lambda, a lambda case no `define` (its
`quicksort` takes `swap` as a local lambda where the example defines it), so each measures one
calling convention.

## 0204 — Grammar changes reach a suspended frame when it resumes

- **Ticket:** `T-123`; spec `spec_define-and-lex-speed.md`; amends 0112

ADR 0112 applies each global grammar change to every frame on the stack at once. A suspended frame
cannot parse, so it only needs the net change when it runs again; a rule installed and withdrawn
while its caller waits — every inner `define` and every scoped rule — then never touches the caller,
whose delta stays empty and whose body cache stays in use.

Decided: a change applies at once to the live grammar and the running frame and is kept there as
pending for the frames below; a pop (also an unwinding one) hands the pending list to the frame
below, an add and a remove of the same rule cancelling; a frame applies its pending list before its
next parse. No parse changes. The `--parse-dump` gv of a unit is still the version of the grammar it
was parsed under, which may now be older for a frame whose changes cancelled.

## 0205 — `_set` files only a permanent activation

- **Ticket:** `T-127`; relates to `T-118`

`_set` filed every rule in the current ruleset and in `_CU_ORDER`, so a function that defines a helper
filed one entry per call in each list (quicksort n=600 on nested `define`s: 1 201), entries for rules
its scope had long withdrawn; `_unload` and an import's suspend walk both lists.

Decided: filing means the ruleset owns the rule. A rule whose activation a scope owns is the scope's:
it is activated as before and filed nowhere, so neither list grows with calls. A permanent
activation (no scope open) is filed as before; a rule filed into an off ruleset stays filed, since the
list is all that ruleset is. Rejected: unfiling on scope close (a kernel hook back into Protos, a
removal per call) and pruning withdrawn entries now and then (bounds the growth, keeps the lists
holding rules nobody owns). The check needs no native: `_local` binds in the scope an activation goes
to, so `_CU_SET_M` probes it with a `_local` and two `_del`s. The rule follows whatever scope
`T-118` later has an installing form activate in, and already removes its "filed but inactive" case;
a module imported inside a function does not suspend that function's live helpers.

Measured against the build before, one session, alternating: quicksort on nested `define`s
0.176 → 0.164 s at n=600 (≈ −7 %), every other case within noise.

## 0206 — Inline single-unit bodies; closures retargeted at per-node work

- **Ticket:** `T-077`; builds `T-125`, retargets `T-126`; spec `spec_inline-bodies.md`

`T-077` assumed a rule reduction costs about one activation, ~0.5 µs, and asked whether inlining
single-op bodies or compiling cached units to closures pays. A spike on `202c39fe` measured it: a
prototype running every unscoped single-unit body in its caller's frame removed 205k of 280k frames
from bubblesort n=200 and saved ~8 % of its compute time (0.175 → 0.167 s wall), quicksort 1–3 %,
no case slower. A frame costs ~0.04 µs. `Gc.Memprof` sampling places the cost of a reduction in the
dynamic work per node: closures and lists built on every evaluation, a hashtable per bind, a closure
per key lookup, a place record per key read, and name resolution (3.5 M cells walked for 1.1 M
lookups). Fixing three of those allocations saved another 1–3 % with no observable change.

Decided:

- **Build `T-125` in a wider form:** not "a single op over slots" but any unscoped rule or lambda
  body of exactly one unit runs in its caller's frame, its slot namespace put in front of the
  environment for that unit's evaluation. One unit is parsed under the macro's capture alone, so its
  cached parse is final: nothing invalidates it. Resolution, capture and scoping stay exactly those
  of a frame of its own; the depth limit keeps counting the reduction. Observable: a RunError's
  frame chain has no entry for such a reduction, as for a native body (behaviour/machine.md,
  Activation). The allocation fixes ride along.
- **Keep `T-126`, retargeted:** compiling cached units pays only if it removes the per-node work —
  decisions made once per node instead of per evaluation (slot shapes, operand sorts, arity),
  allocation, and slot access by index. Compiled code hangs off the parse cache: only units cached
  under the macro's capture with an empty delta compile, so grammar versions invalidate nothing a
  cache entry does not already cover. A slot is reached by index only while no namespace in front of
  the slot namespace holds the key; otherwise by name. `T-126` starts with a spike of its own and is
  dropped if it does not pay.

Rejected: the literal single-op form (needs an op whitelist, misses comparisons, assignment, calls,
`if` and `return`, which are single units over several ops); substituting slot values instead of
swapping the environment (computed keys, lambdas and sites would stop seeing the slots); dropping
both steps (the inline step is cheap and measured, the per-node work is real).

## 0207 — Compiled units without slot indices

- **Ticket:** `T-126`; amends 0206; spec `spec_compiled-units.md`

ADR 0206 kept `T-126` for the per-node work of a reduction and planned slot access by index with a
by-name fallback. A spike on `b5a68910` compiled every unit cached under its macro's capture to
closures that decide slot shapes, operand sorts, arity and the callee's shape once, with a key's
place made once and a key in value position read directly: bubblesort n=200 158 → 128 ms wall
(about a third of its compute), its lambda twin −16 %, quicksort −7 %, quicksort_lambda −10 %,
matrix_mul −3 %, load and parse unchanged, no observable difference. A lookup histogram on
bubblesort n=200 (960k lookups, 4.5 M cells) shows the running activation's slots found within 1–2
cells; the cost is in the program's outer keys (mean depth 1.5–2.5 namespaces) and dict keys that
cross the whole environment, which an index into the running activation does not reach.

Decided:

- **Build compiled units:** code hangs off the parse-cache entry and is made at the entry's first
  run; it reads only the node, so every copy sharing the cache shares it, and grammar versions
  invalidate nothing a cache entry does not already cover. Uncached units (frame 0, a non-empty
  delta) and the shapes not worth specialising stay with the interpreter. No observable change.
- **Drop slot access by index:** it saves nothing measurable; resolution stays by name everywhere.

Rejected: an inline cache for outer keys (namespaces gain keys at run time, so a cached cell needs
a guard on every namespace in front of it; about 5 % at most); frameless `_exec` of single-unit
blocks (changes RunError frame chains for about a quarter of bubblesort's activations).
