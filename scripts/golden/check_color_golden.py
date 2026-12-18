#!/usr/bin/env python3
"""Bit-exact golden check for csc_matrix + gamma_lut (via color_top) and dither_frc.
Usage (from sim/):
  python3 ../scripts/golden/check_color_golden.py 0 <csc 0|1> <gamma 0|1|2>    # color_top, dither off
  python3 ../scripts/golden/check_color_golden.py 1                              # dither_frc standalone
Gamma curves are computed from the formulas (independent of the RTL ROM file), so a wrong LUT entry fails."""
import sys

def clamp8(v):
    return 0 if v < 0 else 255 if v > 255 else v

def csc(c0, c1, c2):                      # BT.709-style limited range, Q8, floor shift (matches >>> 8)
    y, cb, cr = c0 - 16, c1 - 128, c2 - 128
    return (clamp8((y * 299 + cr * 459) >> 8),
            clamp8((y * 299 - cr * 137 - cb * 55) >> 8),
            clamp8((y * 299 + cb * 541) >> 8))

def g22_10(i):  return round(1023 * (i / 255) ** 2.2)
def srgb_10(i):
    x = i / 255
    return round(1023 * (x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4))
GAMMA = {0: lambda i: i, 1: lambda i: g22_10(i) >> 2, 2: lambda i: srgb_10(i) >> 2}

BAYER = {(0, 0): 0, (0, 1): 2, (1, 0): 3, (1, 1): 1}      # (y[0], x[0])
def dither(v10, x0, y0, f0):
    th = BAYER[(y0, x0)] ^ (3 if f0 else 0)
    base8 = v10 >> 2
    if base8 >= 255: return 255
    return (base8 + 1) if (v10 & 3) > th else base8

def rows(path):
    return [tuple(int(t) for t in l.split()) for l in open(path) if l.strip()]

def main():
    mode = int(sys.argv[1])
    ins, outs = rows('color_in.txt'), rows('color_out.txt')
    if mode == 0:
        c, g = int(sys.argv[2]), int(sys.argv[3])
        exp = []
        for (a, b, d) in ins:
            r, gg, bb = csc(a, b, d) if c else (a, b, d)
            exp.append((GAMMA[g](r), GAMMA[g](gg), GAMMA[g](bb)))
        label = f"color_top csc={c} gamma={g}"
    else:
        exp = [tuple(dither(v, x0, y0, f0) for v in (a, b, d)) for (a, b, d, x0, y0, f0) in ins]
        label = "dither_frc"
    bad = [i for i, (e, o) in enumerate(zip(exp, outs)) if e != o]
    print(f"[GOLDEN] {label}: samples in={len(ins)} out={len(outs)} mismatches={len(bad)}"
          + (f" first={[(ins[i], exp[i], outs[i]) for i in bad[:2]]}" if bad else ""))
    if len(ins) != len(outs) or bad:
        print("[GOLDEN] FAIL"); sys.exit(1)
    print("[GOLDEN] PASS")

if __name__ == '__main__':
    main()
