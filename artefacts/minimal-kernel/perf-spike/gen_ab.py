"""Write the August-shape bubblesort for both builds, same data: aug/ab_<n>.prs and base/.temp/bench/ab_<n>.prs."""
import random
import sys
from pathlib import Path

S = Path(__file__).resolve().parent
OLD_BODY = r"""
for i in 0 until lengthof array do _macro
    j = 0
    while j < lengthof array - i - 1 do _macro
        if array [ j ] > array [ j + 1 ] then _macro
            temp = array [ j ]
            array ( j ) = array [ j + 1 ]
            array ( j + 1 ) = temp
        _end
        ++ j
    _end
_end

print lengthof array
"""
NEW_BODY = r"""
for i in 0 until lengthof array do {
    j = 0
    while j < lengthof array - i - 1 do {
        if array[j] > array[j + 1] then {
            temp = array[j]
            array[j] = array[j + 1]
            array[j + 1] = temp
        }
        ++j
    }
}

print lengthof array
"""
for n in map(int, sys.argv[1:]):
    xs = [random.Random(42 + k).randrange(10000) for k in range(n)]
    old = ("_read PRS _word examples/proscript.prs\n_exec PRS\n\narray = [ "
           + " , ".join(map(str, xs)) + " ]\n" + OLD_BODY)
    new = ("_read PRS _word ../../examples/proscript.prs\n_exec PRS\n\narray = ["
           + ", ".join(map(str, xs)) + "]\n" + NEW_BODY)
    (S / "aug" / f"ab_{n}.prs").write_text(old, encoding="utf-8", newline="\n")
    (S / "base" / ".temp" / "bench" / f"ab_{n}.prs").write_text(new, encoding="utf-8", newline="\n")
