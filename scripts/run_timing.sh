#!/usr/bin/env bash
# run_timing.sh -- repeatable FPGA timing measurement (open-source): Yosys synth_ecp5 + nextpnr-ecp5.
# Usage (repo root): bash scripts/run_timing.sh [freq_MHz=150] [seed=1]
# Prints resources, Max frequency, and the critical path Source/Sink. Numbers are comparative (ECP5-85F,
# no pin constraints, one seed), not signoff. Needs: yosys, nextpnr-ecp5, python3.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; FREQ=${1:-150}; SEED=${2:-1}; SPEED=${3:-6}
B="$ROOT/synth/build_timing"; mkdir -p "$B"; cd "$ROOT/synth" || exit 2
sed "s#^synth_ecp5 -top display_sink_top#synth_ecp5 -top display_sink_top -json $B/top.json#; s#tee -o ppa_report_ecp5.txt stat#tee -o $B/stat.txt stat#" synth_ecp5.ys > "$B/_run.ys"
cp "$B/_run.ys" ./_run_timing.ys; yosys -q _run_timing.ys > "$B/yosys.log" 2>&1; rc=$?; rm -f _run_timing.ys
[ $rc = 0 ] || { echo "[TIMING] yosys failed, see $B/yosys.log"; exit 2; }
nextpnr-ecp5 --85k --package CABGA381 --speed "$SPEED" --json "$B/top.json" --freq "$FREQ" --seed "$SEED" --lpf-allow-unconstrained --timing-allow-fail > "$B/pnr.log" 2>&1
python3 - "$B/top.json" <<'PY'
import json, sys, collections
top = json.load(open(sys.argv[1]))['modules']['display_sink_top']
c = collections.Counter(x['type'] for x in top['cells'].values())
print("[TIMING] resources:", {k: c[k] for k in ('LUT4', 'TRELLIS_FF', 'DP16KD', 'MULT18X18D') if c[k]})
PY
grep -E 'Max frequency' "$B/pnr.log" | tail -1 | sed 's/^Warning: /[TIMING] /; s/^Info: /[TIMING] /'
grep -E 'Source|Sink' "$B/pnr.log" | head -2 | sed 's/^Info: */[TIMING] path /' | cut -c1-200
