"""timeit.py RUNS LABEL CWD EXE FILE [LABEL CWD EXE FILE ...] -> median/min wall clock and the stats line."""
import os
import statistics
import subprocess
import sys
import time

runs = int(sys.argv[1])
args = sys.argv[2:]
for i in range(0, len(args), 4):
    label, cwd, exe, f = args[i:i + 4]
    times = []
    for _ in range(runs):
        t0 = time.perf_counter()
        p = subprocess.run([exe, f], cwd=cwd, capture_output=True, text=True)
        times.append(time.perf_counter() - t0)
    env = dict(os.environ, PROTOS_STATS="1")
    p = subprocess.run([exe, f], cwd=cwd, capture_output=True, text=True, env=env)
    stats = " | ".join(p.stderr.strip().splitlines()[-3:])
    out = p.stdout.strip().splitlines()[-1][:40] if p.stdout.strip() else "<no output>"
    print(f"{label}: median {statistics.median(times):.3f} s, min {min(times):.3f} s, exit {p.returncode}, out={out}")
    if stats:
        print(f"    {stats}")
