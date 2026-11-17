"""Price list of ProScript constructs on the instrumented build: activations, core ops and
namespace probes per execution, net of the measuring loop."""
import os
import re
import subprocess
from pathlib import Path

S = Path(__file__).resolve().parent
EXE = S / "spike" / "_build" / "default" / "bin" / "main.exe"
OUT = S / "base" / ".temp" / "bench"
K = 500

SETUP = """_read PRS _word ../../examples/proscript.prs
_exec PRS
a = 3
b = 4
c = 0
t = 1
f = 0
arr = [5, 6, 7, 8]
define inc X = { X + 1 }
define id X = { X }
"""

CONSTRUCTS = [
    ("(empty loop body)", ""),
    ("core: _add a b", "_add a b"),
    ("a - b", "a - b"),
    ("a * b", "a * b"),
    ("a + b  (PLUS_M)", "a + b"),
    ("a < b", "a < b"),
    ("a > b", "a > b"),
    ("a >= b", "a >= b"),
    ("a == b  (EQUAL_M)", "a == b"),
    ("not t", "not t"),
    ("t and t", "t and t"),
    ("f or t", "f or t"),
    ("c = a", "c = a"),
    ("local q = a", "local q = a"),
    ("++c", "++c"),
    ("c += a", "c += a"),
    ("arr[2]", "arr[2]"),
    ("arr[2] = a", "arr[2] = a"),
    ("lengthof arr", "lengthof arr"),
    ("{ a }  (block literal, not run)", "{ a }"),
    ("run { a }", "run { a }"),
    ("if t then { a }", "if t then { a }"),
    ("if f then { a }", "if f then { a }"),
    ("if t then { a } else { b }", "if t then { a } else { b }"),
    ("if f then { a } else { b }", "if f then { a } else { b }"),
    ("while f do { a }  (zero iterations)", "while f do { a }"),
    ("for x in arr do { a }  (4 iterations)", "for x in arr do { a }"),
    ("0 until 4", "0 until 4"),
    ("run id a  (define'd call)", "run id a"),
    ("run inc a  (call with a +)", "run inc a"),
]

PAT = re.compile(r"(\w+)=([\d.]+)")


def stats(construct):
    src = SETUP + f"N = {K}\n_whilenot0 N _macro\n    {construct}\n    _store N _sub N 1\n_end\n"
    f = OUT / "price.prs"
    f.write_text(src, encoding="utf-8", newline="\n")
    p = subprocess.run([str(EXE), str(f)], cwd=OUT, capture_output=True, text=True,
                       env=dict(os.environ, PROTOS_STATS="1"))
    if p.returncode != 0:
        return None, p.stderr.strip()[-200:]
    return {k: float(v) for k, v in PAT.findall(p.stderr)}, ""


base, err = stats("")
assert base, err
print("| construct | activations | core ops | ns probes |")
print("| --- | --- | --- | --- |")
for label, c in CONSTRUCTS[1:]:
    s, err = stats(c)
    if s is None:
        print(f"| `{label}` | FAILED: {err} | | |")
        continue
    d = lambda k: (s[k] - base[k]) / K
    print(f"| `{label}` | {d('activations'):.0f} | {d('core_ops'):.0f} | {d('probes'):.0f} |")
