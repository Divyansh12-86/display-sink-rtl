#!/usr/bin/env bash
# run_timing_targets.sh -- PASS/FAIL table for several target frequencies from ONE synthesis (same netlist, seed, speed grade).
# Usage (repo root): bash scripts/run_timing_targets.sh "25.2 74.25 148.5 150" [seed=1] [speed=6]
# Re-uses synth/build_timing/top.json if it exists (run scripts/run_timing.sh first), otherwise synthesizes it.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; TARGETS=${1:-"25.2 74.25 148.5 150"}; SEED=${2:-1}; SPEED=${3:-6}
B="$ROOT/synth/build_timing"; [ -f "$B/top.json" ] || bash "$ROOT/scripts/run_timing.sh" 150 "$SEED" "$SPEED" > /dev/null 2>&1
[ -f "$B/top.json" ] || { echo "[TARGETS] no netlist; run scripts/run_timing.sh first"; exit 2; }
echo "| target MHz | result | Fmax MHz | speed grade | seed |"; echo "|---:|:---|---:|:---:|:---:|"
rc=0
for f in $TARGETS; do
  nextpnr-ecp5 --85k --package CABGA381 --speed "$SPEED" --json "$B/top.json" --freq "$f" --seed "$SEED" --lpf-allow-unconstrained --timing-allow-fail > "$B/pnr_$f.log" 2>&1
  l=$(grep 'Max frequency' "$B/pnr_$f.log" | tail -1); fm=$(echo "$l" | grep -oE '[0-9]+\.[0-9]+ MHz' | head -1 | cut -d' ' -f1)
  if echo "$l" | grep -q PASS; then r=PASS; else r=FAIL; rc=1; fi
  echo "| $f | $r | $fm | $SPEED | $SEED |"
done
exit $rc
