#!/usr/bin/env python3
"""coverage_summary.py -- honest per-file coverage POINTS (Verilator line + toggle points attributed to source lines) from `verilator_coverage --annotate <dir> coverage.dat` output.
Usage (from sim/):   python3 ../scripts/golden/coverage_summary.py annot [--md] [--min-total 85] [--min-file 70]
   (prints a table; --md prints Markdown; --min-* make it exit 1 when the RTL total / any RTL file is below the percentage)
Only RTL files are counted (testbench and SVA files are listed separately). A source line is "covered" if its count > 0;
lines marked %000000 have a never-hit point (declaration lines show up here when a signal never toggles). Use this to fill docs/coverage_report.md -- never hand-write the numbers."""
import re, glob, os, sys
d = sys.argv[1] if len(sys.argv) > 1 and not sys.argv[1].startswith('--') else 'annot'
md = '--md' in sys.argv
arg = lambda k: float(sys.argv[sys.argv.index(k)+1]) if k in sys.argv else None
MIN_TOTAL, MIN_FILE = arg('--min-total'), arg('--min-file')
SKIP = ('tb_', 'display_sva')
rows, holes = [], {}
for f in sorted(glob.glob(os.path.join(d, '*.sv'))):
    n = os.path.basename(f); cov = tot = 0; miss = []
    for i, line in enumerate(open(f, errors='replace'), 1):
        m = re.match(r'^([% ])(\d{6})\s', line)
        if m:
            tot += 1
            if m.group(1) != '%' and int(m.group(2)) > 0: cov += 1
            else: miss.append(i)
    kind = 'other' if n.startswith(SKIP) else 'rtl'
    rows.append((kind, n, cov, tot)); holes[n] = miss
rtl = [r for r in rows if r[0] == 'rtl']
if not rtl or not sum(r[3] for r in rtl):
    print("[COVERAGE] no annotated RTL source with coverage points found in '%s'.\n  Run `verilator_coverage --annotate <dir> coverage.dat` FROM THE sim/ DIRECTORY (source paths in coverage.dat are relative to it)." % d); sys.exit(2)
C = sum(r[2] for r in rtl); T = sum(r[3] for r in rtl)
if md:
    print("| File | Covered / Total | % |\n|---|---:|---:|")
    for _, n, c, t in rtl: print(f"| `{n}` | {c} / {t} | {100*c/t:.2f}% |")
    print(f"| **RTL total** | **{C} / {T}** | **{100*C/T:.2f}%** |")
else:
    for _, n, c, t in rtl: print(f"{n:30s} {c:5d}/{t:<5d} {100*c/t:6.2f}%   never-executed lines: {holes[n][:8]}{'...' if len(holes[n])>8 else ''}")
    print(f"{'RTL TOTAL':30s} {C:5d}/{T:<5d} {100*C/T:6.2f}%")
    for k, n, c, t in rows:
        if k == 'other': print(f"(not counted) {n}: {c}/{t}")

bad = []
if MIN_TOTAL is not None and T and 100*C/T < MIN_TOTAL: bad.append(f"RTL total {100*C/T:.2f}% < required {MIN_TOTAL}%")
if MIN_FILE is not None:
    for _, n, c, t in rtl:
        if t and 100*c/t < MIN_FILE: bad.append(f"{n} {100*c/t:.1f}% < required {MIN_FILE}%")
for b in bad: print("[COVERAGE] BELOW THRESHOLD:", b)
if bad: sys.exit(1)
