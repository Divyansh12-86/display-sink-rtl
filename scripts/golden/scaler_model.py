#!/usr/bin/env python3
"""
scripts/golden/scaler_model.py
Bit-exact Python golden reference model for 2D Spatial Scaler.
Implements:
  1. Horizontal 4-tap Polyphase FIR filter with Catmull-Rom Q8 spline coefficients.
  2. Vertical Bilinear Interpolator with Q8 fractional phase.
Used to generate and verify test vectors against RTL simulation.
"""

import sys
import numpy as np

# 16-phase 4-tap Catmull-Rom spline coefficients (Q8 format, sum = 256 for all phases)
# c0 = tap(x-1), c1 = tap(x), c2 = tap(x+1), c3 = tap(x+2)
CATMULL_ROM_Q8 = [
    (  0, 256,   0,   0), # phase  0 (u = 0/16)
    ( -7, 254,  10,  -1), # phase  1 (u = 1/16)
    (-12, 247,  23,  -2), # phase  2 (u = 2/16)
    (-16, 236,  39,  -3), # phase  3 (u = 3/16)
    (-18, 222,  58,  -6), # phase  4 (u = 4/16)
    (-19, 205,  78,  -8), # phase  5 (u = 5/16)
    (-19, 186, 100, -11), # phase  6 (u = 6/16)
    (-18, 166, 122, -14), # phase  7 (u = 7/16)
    (-16, 144, 144, -16), # phase  8 (u = 8/16)
    (-14, 122, 166, -18), # phase  9 (u = 9/16)
    (-11, 100, 186, -19), # phase 10 (u = 10/16)
    ( -8,  78, 205, -19), # phase 11 (u = 11/16)
    ( -6,  58, 222, -18), # phase 12 (u = 12/16)
    ( -3,  39, 236, -16), # phase 13 (u = 13/16)
    ( -2,  23, 247, -12), # phase 14 (u = 14/16)
    ( -1,  10, 254,  -7), # phase 15 (u = 15/16)
]

def clamp(val, low=0, high=255):
    return max(low, min(high, val))

def scale_horizontal_line(in_line, dst_width, phase_step):
    """
    Horizontally scales a single 1D row of pixels using 4-tap Catmull-Rom FIR.
    in_line: list or 1D array of integers [0..255]
    dst_width: target line length
    phase_step: 20-bit fixed-point step (Q16)
    """
    src_width = len(in_line)
    out_line = []
    phase_acc = 0

    for out_x in range(dst_width):
        int_x = (phase_acc >> 16)
        sub_phase = (phase_acc >> 12) & 0x0F

        c0, c1, c2, c3 = CATMULL_ROM_Q8[sub_phase]

        # 4 taps with boundary clamping
        t0 = in_line[clamp(int_x - 1, 0, src_width - 1)]
        t1 = in_line[clamp(int_x,     0, src_width - 1)]
        t2 = in_line[clamp(int_x + 1, 0, src_width - 1)]
        t3 = in_line[clamp(int_x + 2, 0, src_width - 1)]

        # Multiply-accumulate in signed 20-bit arithmetic
        acc = (c0 * t0) + (c1 * t1) + (c2 * t2) + (c3 * t3)
        # Q8 division with symmetric rounding: (acc + 128) >> 8
        rounded = (acc + 128) >> 8
        out_line.append(clamp(rounded, 0, 255))

        phase_acc += phase_step

    return out_line

def scale_vertical_bilinear(top_line, bot_line, v_phase_q8):
    """
    Bilinearly interpolates between two horizontally-scaled scanlines.
    top_line: list of pixels from line Y
    bot_line: list of pixels from line Y+1
    v_phase_q8: 8-bit vertical fractional phase [0..255]
    """
    out_line = []
    w0 = 256 - v_phase_q8
    w1 = v_phase_q8
    for p0, p1 in zip(top_line, bot_line):
        acc = (w0 * p0) + (w1 * p1)
        val = (acc + 128) >> 8
        out_line.append(clamp(val, 0, 255))
    return out_line

def scale_image_2d(in_img, src_w, src_h, dst_w, dst_h, h_step, v_step):
    """
    Full 2D spatial scaling (horizontal 4-tap FIR + vertical bilinear).
    in_img: 2D array of shape (src_h, src_w)
    Returns: 2D array of shape (dst_h, dst_w)
    """
    # Step 1: Scale all source rows horizontally
    h_scaled_rows = []
    for y in range(src_h):
        h_scaled_rows.append(scale_horizontal_line(in_img[y], dst_w, h_step))

    # Step 2: Scale vertically across destination rows
    out_img = []
    v_phase_acc = 0
    for out_y in range(dst_h):
        int_y = (v_phase_acc >> 16)
        v_sub = (v_phase_acc >> 8) & 0xFF # Q8 fraction

        y0 = clamp(int_y, 0, src_h - 1)
        y1 = clamp(int_y + 1, 0, src_h - 1)

        row = scale_vertical_bilinear(h_scaled_rows[y0], h_scaled_rows[y1], v_sub)
        out_img.append(row)

        v_phase_acc += v_step

    return out_img

if __name__ == '__main__':
    print("[GOLDEN] Scaler Model self-test...")
    # Quick test: 4x4 -> 8x8 ramp
    test_in = [[x * 60 + y * 10 for x in range(4)] for y in range(4)]
    h_step = int((4 / 8) * 65536)
    v_step = int((4 / 8) * 65536)
    out = scale_image_2d(test_in, 4, 4, 8, 8, h_step, v_step)
    print(f"[GOLDEN] Scaled 4x4 -> 8x8 successfully. Out[0][0]={out[0][0]}, Out[7][7]={out[7][7]}")
