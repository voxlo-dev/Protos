"""Reproducible performance baseline for the interpreter (T-067); usage in docs/dev.md.

Generates fixed-seed programs into .temp/bench/, runs each case several times against the built
exe, checks the printed result against a Python reference, and prints a Markdown table.
The algorithm bodies are frozen copies of examples/*.prs so an edit there cannot shift the baseline:
each in its `define` form and in its lambda form (`*_lambda` cases), the latter as the examples
read on 2026-12-12.
"""

import argparse
import random
import re
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / ".temp" / "bench"
EXE = ROOT / "_build" / "default" / "bin" / "main.exe"
SEED = 42

# Relative to OUT: _read resolves against the source file's directory.
PRELUDE = "_eval _read _word ../../examples/proscript.prs _word ../../examples/proscript.prs\n\n"

BUBBLESORT = """define bubblesort A = {
    local temp
    for i in 0 until lengthof A do {
        for j in 0 until (lengthof A - i - 1) do {
            if A[j] > A[j + 1] then {
                temp = A[j]
                A[j] = A[j + 1]
                A[j + 1] = temp
            }
        }
    }
    A
}
"""

QUICKSORT = """define quicksort A = {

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

MATRIX_MUL = """define M mul V = {
    local result = []
    local rows = lengthof M
    local cols = lengthof V
    for r in 0 until rows do {
        local sum = 0.0
        for c in 0 until cols do {
            sum = sum + M[r][c] * V[c]
        }
        result = result + sum
    }
    result
}
"""

QUICKSORT_LAMBDA = """quicksort = fun a {
    define swap I with J = {
        local temp = a[J]
        a[J] = a[I]
        a[I] = temp
    }

    local partition = fun (l, r) {
        local i = l
        local j = r - 1
        local pivot = a[r]
        while i < j do {
            while i < j and a[i] <= pivot do { ++i }
            while j > i and a[j] > pivot do { --j }
            if a[i] > a[j] then { run swap i with j }
        }
        if a[i] > pivot then { run swap i with r } else { i = r }
        i
    }

    local sort = fun (l, r) {
        if l < r then {
            local p = partition(l, r)
            sort(l, p - 1)
            sort(p + 1, r)
        }
    }

    sort(0, lengthof a - 1)
    a
}
"""

BUBBLESORT_LAMBDA = """bubblesort = fun a {
    for i in lengthof a do {
        for j in lengthof a - i - 1 do {
            if a[j] > a[j + 1] then {
                local temp = a[j]
                a[j] = a[j + 1]
                a[j + 1] = temp
            }
        }
    }
    a
}
"""

MATRIX_MUL_LAMBDA = """mul = fun (m, v) {
    local result = []
    for r of m do {
        local sum = 0.0
        for c of v do { sum += m[r][c] * v[c] }
        result = result + sum
    }
    result
}
"""


def lit(xs):
    return "[" + ", ".join(str(x) for x in xs) + "]"


def case_load(_n, rng):
    return PRELUDE + "print 1\n", [1]


# `call` is the statement applying the body's function to `array`.
def case_sort(body, call):
    def gen(n, rng):
        xs = [rng.randrange(10000) for _ in range(n)]
        src = PRELUDE + body + f"\narray = {lit(xs)}\narray = {call}\nprint array\n"
        return src, sorted(xs)
    return gen


# `call` is the expression applying the body's function to `matrix` and `vector`.
def case_matrix_mul(body, call):
    def gen(n, rng):
        m = [[rng.randint(-9, 9) for _ in range(n)] for _ in range(n)]
        v = [rng.randint(-9, 9) for _ in range(n)]
        src = (PRELUDE + f"matrix = [{', '.join(lit(row) for row in m)}]\nvector = {lit(v)}\n\n"
               + body + f"print {call}\n")
        return src, [sum(a * b for a, b in zip(row, v)) for row in m]
    return gen


# Distinct lines, each parsed and run once: the cost is segmentation, parsing and rule matching.
def case_parse(n, rng):
    lines, x = ["x0 = 0"], 0
    for i in range(1, n + 1):
        a, b, c = (rng.randrange(100) for _ in range(3))
        lines.append(f"x{i} = ({a} + {b}) * {c} - x{i - 1}")
        x = (a + b) * c - x
    return PRELUDE + "\n".join(lines) + f"\nprint x{n}\n", [x]


CASES = {
    "load": (case_load, [0]),
    "bubblesort": (case_sort(BUBBLESORT, "run bubblesort array"), [50, 100, 200]),
    "bubblesort_lambda": (case_sort(BUBBLESORT_LAMBDA, "bubblesort(array)"), [50, 100, 200]),
    "quicksort": (case_sort(QUICKSORT, "run quicksort array"), [100, 300, 600]),
    "quicksort_lambda": (case_sort(QUICKSORT_LAMBDA, "quicksort(array)"), [100, 300, 600]),
    "matrix_mul": (case_matrix_mul(MATRIX_MUL, "run matrix mul vector"), [30, 100]),
    "matrix_mul_lambda": (case_matrix_mul(MATRIX_MUL_LAMBDA, "mul(matrix, vector)"), [30, 100]),
    "parse": (case_parse, [1000, 3000]),
}

NUM = re.compile(r"-?\d+(?:\.\d+)?")


def check(out, expected):
    lines = out.strip().splitlines()
    got = [float(t) for t in NUM.findall(lines[-1])] if lines else []
    return got == [float(e) for e in expected]


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("-r", "--runs", type=int, default=5)
    ap.add_argument("-c", "--case", action="append", choices=CASES, help="repeatable; default all")
    ap.add_argument("--no-build", action="store_true")
    ap.add_argument("--exe", type=Path, help="bench this binary instead; implies --no-build")
    args = ap.parse_args()

    # A foreign binary runs over this tree's kernel files, as the programs read this tree's examples/.
    exe = args.exe.resolve() if args.exe else EXE
    flags = ["--prelude", str(ROOT / "kernel" / "prelude.prs")] if args.exe else []
    if not args.no_build and not args.exe:
        subprocess.run(["dune", "build"], cwd=ROOT, check=True)
    if not exe.exists():
        sys.exit(f"no exe at {exe} (a silent dune build failure? see docs/dev.md)")
    OUT.mkdir(parents=True, exist_ok=True)

    head = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT,
                          capture_output=True, text=True).stdout.strip()
    dirty = subprocess.run(["git", "status", "--porcelain", "--", "lib", "bin", "examples"],
                           cwd=ROOT, capture_output=True, text=True).stdout.strip()
    build = f"exe `{args.exe}`" if args.exe else f"commit `{head}`{' (dirty lib/bin/examples)' if dirty else ''}"
    print(f"{build}, {args.runs} runs, seed {SEED}\n")
    print("| case | n | median | min | max | band |")
    print("| --- | --- | --- | --- | --- | --- |")

    failed = False
    for name in args.case or CASES:
        gen, sizes = CASES[name]
        for n in sizes:
            src, expected = gen(n, random.Random(SEED))
            f = OUT / f"{name}_{n}.prs"
            f.write_text(src, encoding="utf-8", newline="\n")
            times = []
            for _ in range(args.runs):
                t0 = time.perf_counter()
                p = subprocess.run([str(exe), *flags, str(f)], capture_output=True, text=True)
                times.append(time.perf_counter() - t0)
                if p.returncode != 0 or not check(p.stdout, expected):
                    print(f"| {name} | {n} | FAILED | | | |")
                    sys.stderr.write(f"{f}: exit {p.returncode}\n{p.stdout[-500:]}{p.stderr[-500:]}\n")
                    failed = True
                    break
            else:
                med = statistics.median(times)
                print(f"| {name} | {n} | {med:.3f} s | {min(times):.3f} s | {max(times):.3f} s "
                      f"| {(max(times) - min(times)) / med * 100:.1f}% |", flush=True)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
