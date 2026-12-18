#!/usr/bin/env python3
"""
scripts/golden/frame_model.py
Bit-exact full subsystem frame scoreboard for display-sink-rtl.
Chains:
  1. 2D Spatial Scaler (Catmull-Rom 4-tap FIR + Vertical Bilinear via scaler_model.py)
  2. Color Space Conversion (BT.709 YCbCr -> RGB via check_color_golden.csc)
  3. Gamma LUT (Gamma 2.2 / sRGB / Bypass via check_color_golden.GAMMA)
  4. 2x2 Spatial Bayer + Temporal FRC Dithering (via check_color_golden.dither)
Compares golden output against crv_frame_out.txt dumped by tb_crv_top.
"""

import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scaler_model import scale_image_2d
from check_color_golden import csc, g22_10, srgb_10, dither

DIMS = {0: (640, 480), 1: (1280, 720), 2: (1920, 1080)}
STEPS = {
    (0, 0): (65536, 65536),   (1, 1): (65536, 65536),   (2, 2): (65536, 65536),
    (0, 1): (32768, 43691),   (0, 2): (21845, 29127),
    (1, 0): (131072, 98304),  (1, 2): (43691, 43691),
    (2, 0): (196608, 147456), (2, 1): (98304, 98304),
}

GAMMA_10 = {
    0: lambda v: v << 2,
    1: g22_10,
    2: srgb_10
}

def parse_rows(path):
    rows, cur = [], []
    with open(path) as f:
        for line in f:
            line = line.strip()
            if line == '--':
                rows.append(cur)
                cur = []
            elif line:
                cur.append(tuple(int(v) for v in line.split()))
    return rows

def parse_cfg(path):
    cfg = {}
    with open(path) as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            parts = line.split()
            if len(parts) >= 2:
                cfg[parts[0]] = int(parts[1])
    return cfg

def verify_single_config(cfg_path, in_path, out_path, prefix="[SCOREBOARD]"):
    if not os.path.exists(cfg_path) or not os.path.exists(in_path) or not os.path.exists(out_path):
        print(f"{prefix} Error: missing required files: {cfg_path}, {in_path}, {out_path}")
        return False

    cfg = parse_cfg(cfg_path)
    src_res   = cfg.get('src_res', 0)
    dst_res   = cfg.get('dst_res', 1)
    csc_en    = cfg.get('csc_enable', 1)
    gamma_m   = cfg.get('gamma_mode', 1)
    dither_en = cfg.get('dither_enable', 1)
    fc        = cfg.get('frame_count', 0)
    f0        = fc & 1

    sw, sh = DIMS[src_res]
    dw, dh = DIMS[dst_res]
    hs, vs = STEPS[(src_res, dst_res)]

    src_rows = parse_rows(in_path)
    rtl_rows = parse_rows(out_path)

    print(f"{prefix} Config: {sw}x{sh} -> {dw}x{dh} | csc={csc_en} gamma={gamma_m} dither={dither_en} fc={fc}")
    print(f"{prefix} Input frame: {len(src_rows)} rows | RTL output frame: {len(rtl_rows)} rows (expected {dh})")

    if len(src_rows) != sh:
        print(f"{prefix} FAIL: Expected {sh} input rows, got {len(src_rows)}")
        return False
    if len(rtl_rows) != dh:
        print(f"{prefix} FAIL: Expected {dh} RTL output rows, got {len(rtl_rows)}")
        return False

    # Step 1: 2D Spatial Scaling per channel
    scaled_channels = []
    if src_res == dst_res:
        # Passthrough
        for ch in range(3):
            scaled_channels.append([[p[ch] for p in row] for row in src_rows])
    else:
        for ch in range(3):
            plane = [[p[ch] for p in row] for row in src_rows]
            scaled = scale_image_2d(plane, sw, sh, dw, dh, hs, vs)
            scaled_channels.append(scaled)

    # Step 2, 3, 4: Pixel-level CSC -> Gamma -> Dither
    mismatches = 0
    first_mismatch = None

    for y in range(dh):
        if len(rtl_rows[y]) != dw:
            print(f"{prefix} FAIL: Row {y} has length {len(rtl_rows[y])}, expected {dw}")
            return False

        y0 = y & 1
        for x in range(dw):
            c0 = scaled_channels[0][y][x]
            c1 = scaled_channels[1][y][x]
            c2 = scaled_channels[2][y][x]

            # CSC
            if csc_en:
                r8, g8, b8 = csc(c0, c1, c2)
            else:
                r8, g8, b8 = c0, c1, c2

            # Gamma
            r10 = GAMMA_10[gamma_m](r8)
            g10 = GAMMA_10[gamma_m](g8)
            b10 = GAMMA_10[gamma_m](b8)

            # Dither
            x0 = x & 1
            if dither_en:
                exp_r = dither(r10, x0, y0, f0)
                exp_g = dither(g10, x0, y0, f0)
                exp_b = dither(b10, x0, y0, f0)
            else:
                exp_r = r10 >> 2
                exp_g = g10 >> 2
                exp_b = b10 >> 2

            rtl_pixel = rtl_rows[y][x]
            exp_pixel = (exp_r, exp_g, exp_b)

            if rtl_pixel != exp_pixel:
                mismatches += 1
                if first_mismatch is None:
                    first_mismatch = (y, x, exp_pixel, rtl_pixel)

    if mismatches > 0:
        y, x, exp_p, rtl_p = first_mismatch
        print(f"{prefix} FAIL: {mismatches} mismatching pixels! First at (y={y}, x={x}): expected {exp_p}, got {rtl_p}")
        return False

    print(f"{prefix} PASS: {dw * dh} pixels bit-exact across full subsystem pipeline!")
    return True

def main():
    if not os.path.exists('crv_cfg_0.txt') and not os.path.exists('crv_cfg.txt') and os.path.exists('sim/crv_cfg_0.txt'):
        os.chdir('sim')
    elif not os.path.exists('crv_cfg_0.txt') and not os.path.exists('crv_cfg.txt') and os.path.exists('sim/crv_cfg.txt'):
        os.chdir('sim')

    if len(sys.argv) > 1 and sys.argv[1] not in ('--all', 'all'):
        cfg_path = sys.argv[1]
        in_path  = sys.argv[2] if len(sys.argv) > 2 else 'crv_frame_in.txt'
        out_path = sys.argv[3] if len(sys.argv) > 3 else 'crv_frame_out.txt'
        ok = verify_single_config(cfg_path, in_path, out_path)
        sys.exit(0 if ok else 1)

    # Multi-config mode: check if crv_cfg_0.txt exists
    if os.path.exists('crv_cfg_0.txt'):
        idx = 0
        all_ok = True
        configs_checked = 0
        while os.path.exists(f"crv_cfg_{idx}.txt"):
            cfg_p = f"crv_cfg_{idx}.txt"
            in_p  = f"crv_frame_in_{idx}.txt"
            out_p = f"crv_frame_out_{idx}.txt"
            ok = verify_single_config(cfg_p, in_p, out_p, prefix=f"[SCOREBOARD #{idx}]")
            if not ok:
                all_ok = False
                break
            configs_checked += 1
            idx += 1
        if not all_ok:
            print(f"[SCOREBOARD] FAILURE detected at config #{idx}!")
            sys.exit(1)
        print(f"[SCOREBOARD] ALL {configs_checked} CONFIGURATIONS PASSED BIT-EXACT (covering distinct scaling pairs and gamma modes)!")
        sys.exit(0)

    # Default legacy single-frame mode
    cfg_path = 'crv_cfg.txt'
    in_path  = 'crv_frame_in.txt'
    out_path = 'crv_frame_out.txt'
    ok = verify_single_config(cfg_path, in_path, out_path)
    sys.exit(0 if ok else 1)

if __name__ == '__main__':
    main()
