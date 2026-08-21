#!/usr/bin/env bash
# Bubblesort-Perftest: generiert ein Array der Groesse N und misst die Laufzeit.
set -e
OUT="$1"; shift
EXE=_build/default/bin/main.exe

gen() { # $1 = N -> schreibt .prs
  n=$1; f=$2
  {
    printf '_read PRS _word examples/proscript.prs\n_exec PRS\n\narray = [ '
    awk -v n="$n" 'BEGIN{srand(42); for(i=0;i<n;i++) printf "%s%d", (i?" , ":""), int(rand()*10000); printf " "}'
    printf ']\n\n'
    cat <<'BODY'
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
BODY
  } > "$f"
}

for n in "$@"; do
  f="$OUT/bs_$n.prs"
  gen "$n" "$f"
  s=$(date +%s.%N)
  "$EXE" "$f" > "$OUT/bs_$n.out" 2>&1 || echo "FAILED n=$n"
  e=$(date +%s.%N)
  echo "n=$n  $(awk -v a="$s" -v b="$e" 'BEGIN{printf "%.2f s", b-a}')  -> $(tail -1 "$OUT/bs_$n.out")"
done
