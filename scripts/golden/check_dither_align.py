#!/usr/bin/env python3
"""Usage (from sim/): python3 ../scripts/golden/check_dither_align.py <frame_count>
Expected output = dither(gamma2.2_10bit(pixel), x0, y0, frame_count[0]) with the SAME pixel's own coordinates."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_color_golden import g22_10, dither
fc = int(sys.argv[1]) if len(sys.argv) > 1 else 0
rows = lambda p: [tuple(int(t) for t in l.split()) for l in open(p) if l.strip()]
ins, outs = rows('da_in.txt'), rows('da_out.txt')
exp = [tuple(dither(g22_10(v), x0, y0, fc & 1) for v in (a, b, c)) for (a, b, c, x0, y0) in ins]
bad = [i for i, (e, o) in enumerate(zip(exp, outs)) if e != o]
print(f"[DITHER_ALIGN] samples in={len(ins)} out={len(outs)} mismatches={len(bad)} ({100*len(bad)/max(1,len(ins)):.1f}%)")
if len(ins) != len(outs) or bad:
    print("[DITHER_ALIGN] FAIL"); sys.exit(1)
print("[DITHER_ALIGN] PASS")
