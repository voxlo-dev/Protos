# T-069 — Key resolution rehashes the key for every namespace

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Every key access probes each namespace of the env with its own hash of the key and then hashes again to read; a spike without the rehash ran 27–30 % faster
- **Category:** refactor
- **Importance:** medium
- **Effort:** S
- **Depends on:** none

## Why

`Frame.find_ns` walks the env and asks each namespace `Hashtbl.mem`, which hashes the key string
anew, and `Eval.lookup`/`store`/`remove` then hash once more on the namespace found or on the
dict. The env is 10–14 namespaces deep in bubblesort and up to 50 in a recursive function, since
every rule body adds an `Act` and, being a `{ }` block, a `Scope` (ADR 0101, 0105). A namespace
holds a handful of keys. A throwaway spike that kept them as short association lists compared by
string equality cut run time by 27 % (bubblesort n=200, August shape), 30 % (bench form) and 28 %
(quicksort n=1000). It is the largest single mechanism cost found in `T-068`.

## What

- Resolving a key costs one comparison pass per namespace and no hash before the dict.
- Semantics unchanged: innermost-out resolution, a write lands where the key lives, `_local`
  writes the innermost `Scope` (ADR 0101).
- Measured with `python bench/bench.py` against the baseline, both sides in one session.

## Links

`artefacts/minimal-kernel/perf-diagnosis.md` (Factor 2), `T-068`, ADR 0101.
