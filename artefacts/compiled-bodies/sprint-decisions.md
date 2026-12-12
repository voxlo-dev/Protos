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
