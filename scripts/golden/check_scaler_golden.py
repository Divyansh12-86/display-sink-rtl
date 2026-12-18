#!/usr/bin/env python3
"""Compare RTL scaler output (scaler_out.txt) with scripts/golden/scaler_model.py for all 3 channels.
Usage (from sim/):  python3 ../scripts/golden/check_scaler_golden.py <src> <dst>     (0=480p 1=720p 2=1080p)
Exit code 0 = bit-exact, 1 = mismatch. Step constants mirror the table in rtl/scaler/scaler_top.sv."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scaler_model import scale_image_2d

DIMS = {0: (640, 480), 1: (1280, 720), 2: (1920, 1080)}
# (src, dst) -> (h_step, v_step), Q16, exactly as in scaler_top.sv
STEPS = {
    (0, 0): (65536, 65536),   (1, 1): (65536, 65536),   (2, 2): (65536, 65536),
    (0, 1): (32768, 43691),   (0, 2): (21845, 29127),
    (1, 0): (131072, 98304),  (1, 2): (43691, 43691),
    (2, 0): (196608, 147456), (2, 1): (98304, 98304),
}

def parse(path):
    rows, cur = [], []
    for line in open(path):
        line = line.strip()
        if line == '--':
            rows.append(cur); cur = []
        elif line:
            cur.append(tuple(int(v) for v in line.split()))
    return rows

def main():
    src_i, dst_i = (int(sys.argv[1]), int(sys.argv[2])) if len(sys.argv) >= 3 else (0, 2)
    sw, sh = DIMS[src_i]; dw, dh = DIMS[dst_i]; hs, vs = STEPS[(src_i, dst_i)]
    src = parse('scaler_in.txt'); out = parse('scaler_out.txt')
    ok = (len(src) == sh and len(out) == dh and all(len(r) == dw for r in out))
    total_bad = 0
    for ch, name in enumerate('RGB'):
        plane = [[p[ch] for p in row] for row in src]
        exp = scale_image_2d(plane, sw, sh, dw, dh, hs, vs)
        bad = [k for k in range(min(len(out), dh)) if [p[ch] for p in out[k]] != exp[k]]
        total_bad += len(bad)
        print(f"[GOLDEN] {name}: mismatching rows = {len(bad)}" + (f" (first: {bad[:6]})" if bad else ""))
    print(f"[GOLDEN] {sw}x{sh} -> {dw}x{dh}: src rows={len(src)} rtl rows={len(out)} expected rows={dh}")
    if not ok or total_bad:
        print("[GOLDEN] FAIL"); sys.exit(1)
    print("[GOLDEN] PASS: bit-exact on R, G and B over the full frame")

if __name__ == '__main__':
    main()
