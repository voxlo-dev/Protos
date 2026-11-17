"""Quicksort variants, same data as bench.py: nested defines (bench form) vs defines hoisted to
top level. Writes base/.temp/bench/qs_{nested,hoisted}_<n>.prs."""
import random
import sys
from pathlib import Path

S = Path(__file__).resolve().parent
OUT = S / "base" / ".temp" / "bench"
PRELUDE = "_read PRS _word ../../examples/proscript.prs\n_exec PRS\n\n"

NESTED = """define quicksort A = {

    define quicksort L to R = {

        define partition L to R = {

            define swap I with J = {
                local temp = A[J]
                A[J] = A[I]
                A[I] = temp
            }

            local i = L
            local j = R - 1
            local pivot = A[R]

            while i < j do {
                while i < j and A[i] <= pivot do { ++i }
                while j > i and A[j] > pivot do { --j }

                if A[i] > A[j] then { run swap i with j }
            }
            if A[i] > pivot then { run swap i with R }
            else { i = R }
            i
        }

        if L < R then {
            local part = run partition L to R
            run quicksort L to (part - 1)
            run quicksort (part + 1) to R
        }
    }

    run quicksort 0 to (lengthof A - 1)
    A
}
"""

# Same algorithm; the helpers are defined once and reach A through the caller's scope.
HOISTED = """define swap I with J = {
    local temp = A[J]
    A[J] = A[I]
    A[I] = temp
}

define partition L to R = {
    local i = L
    local j = R - 1
    local pivot = A[R]

    while i < j do {
        while i < j and A[i] <= pivot do { ++i }
        while j > i and A[j] > pivot do { --j }

        if A[i] > A[j] then { run swap i with j }
    }
    if A[i] > pivot then { run swap i with R }
    else { i = R }
    i
}

define qsrange L to R = {
    if L < R then {
        local part = run partition L to R
        run qsrange L to (part - 1)
        run qsrange (part + 1) to R
    }
}

define quicksort A = {
    run qsrange 0 to (lengthof A - 1)
    A
}
"""

for n in map(int, sys.argv[1:]):
    rng = random.Random(42)
    xs = [rng.randrange(10000) for _ in range(n)]
    lit = "[" + ", ".join(map(str, xs)) + "]"
    tail = f"\narray = {lit}\narray = run quicksort array\nprint array\n"
    (OUT / f"qs_nested_{n}.prs").write_text(PRELUDE + NESTED + tail, encoding="utf-8", newline="\n")
    (OUT / f"qs_hoisted_{n}.prs").write_text(PRELUDE + HOISTED + tail, encoding="utf-8", newline="\n")
