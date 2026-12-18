#!/usr/bin/env bash
# run_golden.sh -- one-command golden-model regression for scaler + color blocks (Verilator 5.x, Python 3).
# Usage (from the repo root):   bash scripts/run_golden.sh            # quick set (3 scaler pairs)
#                               ALL=1 bash scripts/run_golden.sh     # all 9 scaler resolution pairs (slow: minutes)
# Exit code 0 only if every check is bit-exact.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SIM="$ROOT/sim"; GOLD="$ROOT/scripts/golden"; OUT="$SIM/run_golden"; BLD="$SIM/build_golden"
VFLAGS="--binary --timing --assert -Wno-fatal -Wno-lint -Wno-style -f files.f"
mkdir -p "$OUT" "$BLD"; cd "$SIM" || exit 2
fail=0
build() { # <top> <tb file>
  verilator $VFLAGS --top-module "$1" -Mdir "$BLD/$1" "$2" > "$BLD/$1.log" 2>&1 || { echo "[BUILD FAIL] $1 (see $BLD/$1.log)"; exit 2; }
}
build tb_scaler_golden  ../tb/tb_scaler_golden.sv
build tb_hscaler_golden ../tb/tb_hscaler_golden.sv
build tb_color_golden   ../tb/tb_color_golden.sv

PAIRS="0,2 0,1 1,0"; [ "${ALL:-0}" = "1" ] && PAIRS="0,0 1,1 2,2 0,1 0,2 1,0 1,2 2,0 2,1"
cd "$OUT" || exit 2
for p in $PAIRS; do s=${p%,*}; d=${p#*,}
  "$BLD/tb_scaler_golden/Vtb_scaler_golden" +SRC=$s +DST=$d +SEED=7 > /dev/null 2>&1
  python3 "$GOLD/check_scaler_golden.py" $s $d | tail -1 | sed "s/^/scaler $s->$d: /" ; [ "${PIPESTATUS[0]}" = "0" ] || fail=1
done
# direct horizontal-scaler sweeps: W DW STEP (source line long enough: W >= (DW-1)*STEP/65536 + 4); steps exercise all 16 phases
for c in "1920 800 9000" "1500 800 22222" "800 800 47000" "1587 800 77777" "1520 760 130000" "1050 1900 36000" "1900 400 190000"; do
  set -- $c
  "$BLD/tb_hscaler_golden/Vtb_hscaler_golden" +W=$1 +DW=$2 +STEP=$3 +SEED=11 > /dev/null 2>&1
  python3 "$GOLD/check_hscaler_golden.py" $3 $2 | tail -1 | sed "s/^/hscaler step=$3: /"; [ "${PIPESTATUS[0]}" = "0" ] || fail=1
done
# color: CSC x gamma through color_top (dither off) + dither_frc standalone
for csc in 0 1; do for g in 0 1 2; do
  "$BLD/tb_color_golden/Vtb_color_golden" +MODE=0 +CSC=$csc +GAMMA=$g +N=200000 +SEED=3 > /dev/null 2>&1
  python3 "$GOLD/check_color_golden.py" 0 $csc $g | tail -1 | sed "s/^/color csc=$csc gamma=$g: /"; [ "${PIPESTATUS[0]}" = "0" ] || fail=1
done; done
"$BLD/tb_color_golden/Vtb_color_golden" +MODE=1 +N=200000 +SEED=5 > /dev/null 2>&1
python3 "$GOLD/check_color_golden.py" 1 | tail -1 | sed "s/^/dither: /"; [ "${PIPESTATUS[0]}" = "0" ] || fail=1
[ $fail = 0 ] && echo "[RUN_GOLDEN] ALL CHECKS PASSED" || { echo "[RUN_GOLDEN] FAILURES DETECTED"; exit 1; }
