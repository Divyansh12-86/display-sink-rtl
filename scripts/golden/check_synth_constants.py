#!/usr/bin/env python3
"""Guards against simulation/synthesis divergence in tcon_timing_fsm.sv.
Compares, for all 3 resolutions x 4 rates: (1) every timing field in the `ifdef YOSYS branch vs display_pkg.sv,
(2) every rate_step in BOTH code paths vs the exact value round(Hz*h_total*v_total/150e6*2^32).
Usage (repo root):  python3 scripts/golden/check_synth_constants.py        Exit 1 on any mismatch."""
import re, sys, os
root = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
tcon = open(os.path.join(root, 'rtl/tcon/tcon_timing_fsm.sv')).read().splitlines()
pkg = open(os.path.join(root, 'rtl/common/display_pkg.sv')).read()
FIELDS = ('h_active','h_front','h_sync','h_back','h_total','v_active','v_front','v_sync','v_back','v_total')
TOT = {'480P': (800, 525), '720P': (1650, 750), '1080P': (2200, 1125)}

syn_f, syn_r, res, in_y = {}, {}, None, False
for line in tcon:
    if '`ifdef YOSYS' in line: in_y = True
    if '`else' in line: in_y = False
    m = re.search(r'RES_(\d+P): begin', line)
    if in_y and m: res = m.group(1)
    if in_y and res:
        for f, v in re.findall(r"params\.(%s)\s*<=\s*12'd(\d+)" % '|'.join(FIELDS), line): syn_f.setdefault(res, {})[f] = int(v)
        m = re.search(r"RATE_(\d+)HZ: params\.rate_step <= 32'd(\d+);", line)
        if m: syn_r[(res, int(m.group(1)))] = int(m.group(2))

pk_f, pk_r = {}, {}
for m in re.finditer(r"RES_(\d+)P: begin(.*?)(?=RES_\d+P: begin|default:|endcase)", pkg, re.S):
    r = m.group(1) + 'P'
    for f, v in re.findall(r"p\.(%s)\s*=\s*12'd(\d+)" % '|'.join(FIELDS), m.group(2)): pk_f.setdefault(r, {})[f] = int(v)
    for hz, v in re.findall(r"RATE_(\d+)HZ: p\.rate_step = 32'd(\d+);", m.group(2)): pk_r[(r, int(hz))] = int(v)

bad = 0
for r in TOT:
    for f in FIELDS:
        if syn_f.get(r, {}).get(f) != pk_f.get(r, {}).get(f):
            bad += 1; print(f"[SYNTH-CONST] field mismatch {r}.{f}: synth={syn_f.get(r,{}).get(f)} package={pk_f.get(r,{}).get(f)}")
    for hz in (24, 30, 45, 60):
        ideal = round(hz * TOT[r][0] * TOT[r][1] / 150e6 * 2**32)
        for name, tab in (('synth', syn_r), ('package', pk_r)):
            v = tab.get((r, hz))
            if v != ideal:
                bad += 1; print(f"[SYNTH-CONST] {name} rate_step {r}@{hz}Hz = {v}, exact = {ideal} ({100*((v or 0)-ideal)/ideal:+.4f}%)")
print(f"[SYNTH-CONST] checked {len(TOT)*(len(FIELDS)+8)} items, mismatches = {bad}")
sys.exit(1 if bad else 0)
