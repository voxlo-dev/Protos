"""Count every parser-known kernel word as a whitespace-separated token in examples/*.prs and corpus/*/in.src."""
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(sys.argv[1])
CORE = ("_store _del _add _sub _mul _div _mod _and _or _xor _lshift _rshift _whilenot0 _whileneg "
        "_exec _print _input _read _write _len _nth _setnth _append _typeof _activate _deactivate "
        "_chars _notchars _notword _glued _cap _till _lexskip _lexrule _lexsplit _parse _get "
        "_scope _local _float _int _char").split()
FORMS = ("_macro _end _pattern _opt _rep _alt _word _bind _bindplace _bindmacro _bindchar "
         "_binddefer _bindbody _bindraw _bindin _collect _rule _ruleright").split()
DEFAULTS = "NIL NIL_KEY EOL BOL EMPTY_STRING EMPTY_LIST".split()
WORDS = CORE + FORMS + DEFAULTS
TOK = re.compile(r"[A-Za-z_][A-Za-z_0-9]*")


def count(files):
    c = Counter()
    for f in files:
        for t in TOK.findall(f.read_text(encoding="utf-8", errors="replace")):
            if t in WORDS:
                c[t] += 1
    return c


ex = {f.name: count([f]) for f in sorted((ROOT / "examples").glob("*.prs"))}
libs = ["proscript.prs", "ebnf.prs", "regex.prs", "numbers.prs"]
lib = sum((ex[n] for n in libs), Counter())
progs = sum((c for n, c in ex.items() if n not in libs), Counter())
corpus = count(sorted((ROOT / "corpus").glob("*/in.src")))
print(f"{len(CORE)} core ops, {len(FORMS)} special forms, {len(DEFAULTS)} dict defaults")
print("| word | proscript+ebnf+regex+numbers | other examples | corpus |")
print("| --- | --- | --- | --- |")
for w in WORDS:
    print(f"| `{w}` | {lib[w]} | {progs[w]} | {corpus[w]} |")
