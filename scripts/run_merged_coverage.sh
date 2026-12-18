#!/usr/bin/env bash
# run_merged_coverage.sh -- build & run full testbench suite with Verilator line coverage,
# merge coverage databases, and produce annotated reports.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SIM="$ROOT/sim"
BLD_REL="build_cov_merged"
BLD="$SIM/$BLD_REL"
RUN="$SIM/run_cov_merged"
VFLAGS="--cc --exe --build --timing --assert --coverage-line -Wno-fatal -Wno-lint -Wno-style -f files.f"

mkdir -p "$BLD" "$RUN"
cd "$SIM"

build_cov() {
  local top="$1"
  local tb="$2"
  local mdir="$BLD_REL/$top"
  mkdir -p "$mdir"

  cat << EOF > "$mdir/sim_main.cpp"
#include <memory>
#include <cstring>
#include "verilated.h"
#include "verilated_cov.h"
#include "V${top}.h"

int main(int argc, char** argv) {
  const std::unique_ptr<VerilatedContext> ctx{new VerilatedContext};
  ctx->commandArgs(argc, argv);
  const std::unique_ptr<V${top}> top{new V${top}{ctx.get()}};
  while (!ctx->gotFinish()) {
    top->eval();
    if (!top->eventsPending()) break;
    ctx->time(top->nextTimeSlot());
  }
  top->final();
  const char* out = "coverage.dat";
  for (int i = 1; i < argc; ++i) {
    if (std::strncmp(argv[i], "+COVFILE=", 9) == 0) {
      out = argv[i] + 9;
    }
  }
  ctx->coveragep()->write(out);
  return 0;
}
EOF

  echo "==> [BUILD COV] $top..."
  verilator $VFLAGS --top-module "$top" -Mdir "$mdir" "$tb" "$SIM/$mdir/sim_main.cpp" -o "V${top}" > "$mdir/build.log" 2>&1
}

# 1. Build all testbenches
build_cov tb_top            ../tb/tb_top.sv
build_cov tb_crv_top        ../tb/tb_crv_top.sv
build_cov tb_csr            ../tb/tb_csr.sv
build_cov tb_spark_bridge   ../tb/tb_spark_bridge.sv
build_cov tb_tcon           ../tb/tb_tcon.sv
build_cov tb_pattern        ../tb/tb_pattern.sv
build_cov tb_color          ../tb/tb_color.sv
build_cov tb_scaler         ../tb/tb_scaler.sv
build_cov tb_scaler_golden  ../tb/tb_scaler_golden.sv
build_cov tb_hscaler_golden ../tb/tb_hscaler_golden.sv
build_cov tb_color_golden   ../tb/tb_color_golden.sv
build_cov tb_poly_rom       ../tb/tb_poly_rom.sv
build_cov tb_axis_loss      ../tb/tb_axis_loss.sv
build_cov tb_dither_align   ../tb/tb_dither_align.sv
build_cov tb_axis_corner    ../tb/tb_axis_corner.sv

cd "$RUN"
rm -f cov_*.dat merged.dat

# 2. Run testbenches
echo "==> [RUN COV] tb_top..."
"$BLD/tb_top/Vtb_top" +COVFILE=cov_top.dat > /dev/null 2>&1

echo "==> [RUN COV] tb_csr..."
"$BLD/tb_csr/Vtb_csr" +COVFILE=cov_csr.dat > /dev/null 2>&1

echo "==> [RUN COV] tb_spark_bridge..."
"$BLD/tb_spark_bridge/Vtb_spark_bridge" +COVFILE=cov_spark_bridge.dat > /dev/null 2>&1

echo "==> [RUN COV] tb_poly_rom..."
"$BLD/tb_poly_rom/Vtb_poly_rom" +COVFILE=cov_poly_rom.dat > /dev/null 2>&1

echo "==> [RUN COV] tb_tcon..."
"$BLD/tb_tcon/Vtb_tcon" +COVFILE=cov_tcon.dat > /dev/null 2>&1

echo "==> [RUN COV] tb_pattern..."
"$BLD/tb_pattern/Vtb_pattern" +COVFILE=cov_pattern.dat > /dev/null 2>&1

echo "==> [RUN COV] tb_color..."
"$BLD/tb_color/Vtb_color" +COVFILE=cov_color.dat > /dev/null 2>&1

echo "==> [RUN COV] tb_scaler..."
"$BLD/tb_scaler/Vtb_scaler" +COVFILE=cov_scaler.dat > /dev/null 2>&1

echo "==> [RUN COV] tb_axis_loss..."
"$BLD/tb_axis_loss/Vtb_axis_loss" +SEED=1 +COVFILE=cov_axis_loss_1.dat > /dev/null 2>&1
"$BLD/tb_axis_loss/Vtb_axis_loss" +SEED=2 +COVFILE=cov_axis_loss_2.dat > /dev/null 2>&1

echo "==> [RUN COV] tb_dither_align..."
"$BLD/tb_dither_align/Vtb_dither_align" +FC=0 +COVFILE=cov_dither_align_0.dat > /dev/null 2>&1
"$BLD/tb_dither_align/Vtb_dither_align" +FC=1 +COVFILE=cov_dither_align_1.dat > /dev/null 2>&1

echo "==> [RUN COV] tb_axis_corner..."
"$BLD/tb_axis_corner/Vtb_axis_corner" +COVFILE=cov_axis_corner.dat > /dev/null 2>&1

echo "==> [RUN COV] tb_scaler_golden (all 9 resolution pairs)..."
for p in "0 0" "1 1" "2 2" "0 1" "0 2" "1 0" "1 2" "2 0" "2 1"; do
  set -- $p
  "$BLD/tb_scaler_golden/Vtb_scaler_golden" +SRC=$1 +DST=$2 +SEED=7 +COVFILE="cov_scaler_golden_${1}_${2}.dat" > /dev/null 2>&1
done

echo "==> [RUN COV] tb_hscaler_golden (all 16 polyphase phases)..."
i=0
for c in "1920 800 9000" "1500 800 22222" "800 800 47000" "1587 800 77777" "1520 760 130000" "1050 1900 36000" "1900 400 190000"; do
  set -- $c
  "$BLD/tb_hscaler_golden/Vtb_hscaler_golden" +W=$1 +DW=$2 +STEP=$3 +SEED=11 +COVFILE="cov_hscaler_${i}.dat" > /dev/null 2>&1
  i=$((i + 1))
done

echo "==> [RUN COV] tb_color_golden (CSC x Gamma)..."
for csc in 0 1; do
  for g in 0 1 2; do
    "$BLD/tb_color_golden/Vtb_color_golden" +MODE=0 +CSC=$csc +GAMMA=$g +N=200000 +SEED=3 +COVFILE="cov_color_golden_${csc}_${g}.dat" > /dev/null 2>&1
  done
done
"$BLD/tb_color_golden/Vtb_color_golden" +MODE=1 +N=200000 +SEED=5 +COVFILE="cov_color_dither.dat" > /dev/null 2>&1

echo "==> [RUN COV] tb_crv_top (CRV suite)..."
"$BLD/tb_crv_top/Vtb_crv_top" +COVFILE=cov_crv.dat > /dev/null 2>&1

echo "==> [NORMALIZE] Normalizing module hierarchy across testbenches..."
python3 -c "
import glob, re
for f in glob.glob('cov_*.dat'):
    with open(f, 'rb') as fp:
        s = fp.read()
    s = re.sub(b'\x01h\x02[^\']*', b'\x01h\x02TOP', s)
    with open(f, 'wb') as fp:
        fp.write(s)
"

echo "==> [MERGE COV] Merging all coverage databases into merged.dat..."
verilator_coverage --write merged.dat cov_*.dat

echo "==> [ANNOTATE] Generating annotated RTL sources in annot_merged/..."
cd "$SIM"
rm -rf "$SIM/annot_merged"
verilator_coverage --annotate-all --annotate-min 1 --annotate "$SIM/annot_merged" "$RUN/merged.dat"

echo "==> [SUMMARY] Running coverage_summary.py..."
python3 "$ROOT/scripts/golden/coverage_summary.py" "$SIM/annot_merged" --md
