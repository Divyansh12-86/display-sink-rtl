#!/usr/bin/env bash
# run_new_checks.sh -- builds and runs the extra checks: stream pixel-loss test, dither-alignment test,
# synthesis-vs-simulation constant check. Usage (repo root): bash scripts/run_new_checks.sh   Exit 0 = all pass.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; SIM="$ROOT/sim"; GOLD="$ROOT/scripts/golden"
OUT="$SIM/run_new_checks"; BLD="$SIM/build_new_checks"; mkdir -p "$OUT" "$BLD"; cd "$SIM" || exit 2
VFLAGS="--binary --timing --assert -Wno-fatal -Wno-lint -Wno-style -f files.f"; fail=0
for t in tb_axis_loss tb_dither_align tb_axis_corner; do
  verilator $VFLAGS --top-module $t -Mdir "$BLD/$t" ../tb/$t.sv > "$BLD/$t.log" 2>&1 || { echo "[BUILD FAIL] $t (see $BLD/$t.log)"; exit 2; }
done
cd "$OUT" || exit 2
for sd in 1 2 3; do
  "$BLD/tb_axis_loss/Vtb_axis_loss" +SEED=$sd > axis_$sd.log 2>&1; rc=$?
  r=$(grep 'TB_AXIS_LOSS' axis_$sd.log | tail -1); echo "axis_loss seed=$sd rc=$rc: ${r:-no result line}"; [ $rc = 0 ] || fail=1
done
for fc in 0 1; do
  "$BLD/tb_dither_align/Vtb_dither_align" +FC=$fc +N=100000 +SEED=4 > /dev/null 2>&1
  python3 "$GOLD/check_dither_align.py" $fc | tail -1 | sed "s/^/dither_align fc=$fc: /"; [ "${PIPESTATUS[0]}" = "0" ] || fail=1
done
python3 "$GOLD/check_synth_constants.py" | tail -1; [ "${PIPESTATUS[0]}" = "0" ] || fail=1
"$BLD/tb_axis_corner/Vtb_axis_corner" > axis_corner.log 2>&1; rc=$?
r=$(grep 'TB_AXIS_CORNER' axis_corner.log | tail -1); echo "axis_corner rc=$rc: ${r:-no result line}"; [ $rc = 0 ] || fail=1
[ $fail = 0 ] && echo "[RUN_NEW_CHECKS] ALL CHECKS PASSED" || { echo "[RUN_NEW_CHECKS] FAILURES DETECTED"; exit 1; }
