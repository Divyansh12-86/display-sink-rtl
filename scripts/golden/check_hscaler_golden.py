#!/usr/bin/env python3
"""Usage (from sim/): python3 ../scripts/golden/check_hscaler_golden.py <STEP> <DW>
Also reports which of the 16 coefficient phases the chosen step/width exercised."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scaler_model import scale_horizontal_line
step, dw = int(sys.argv[1]), int(sys.argv[2])
inp = [int(l) for l in open('hs_in.txt') if l.strip()]
out = [int(l) for l in open('hs_out.txt') if l.strip()]
exp = scale_horizontal_line(inp, dw, step)
phases = sorted({((k * step) >> 12) & 0xF for k in range(dw)})
bad = [i for i, (a, b) in enumerate(zip(out, exp)) if a != b]
print(f"[HGOLDEN] step={step} dst={dw}: len rtl={len(out)} exp={len(exp)} mismatches={len(bad)} phases={phases}")
if len(out) != len(exp) or bad:
    print("[HGOLDEN] FAIL"); sys.exit(1)
print("[HGOLDEN] PASS")
