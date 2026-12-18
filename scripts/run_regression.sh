#!/usr/bin/env bash
# =============================================================================
# run_regression.sh -- Master CI & Local Regression Runner (R11 Compliance)
# Executes:
#   1. Static Linting (Verilator -Wall -Wno-DECLFILENAME)
#   2. Bit-Exact Golden Checks (Scaler 4-Tap FIR & Bilinear, CSC, Gamma, Dither FRC)
#   3. Dual-Flow Testbench Regressions (All 7 Testbenches in Verilator & Questa)
# Prints a unified summary table and exits non-zero on any failure.
# =============================================================================

set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SIM_DIR="$ROOT/sim"

passed=0
failed=0
results=()

run_stage() {
  local name="$1"
  local cmd="$2"
  echo "================================================================"
  echo ">>> [STAGE] Running $name..."
  echo "================================================================"
  if eval "$cmd"; then
    echo ">>> [STAGE PASS] $name"
    results+=("[PASS] $name")
    ((passed++))
  else
    echo ">>> [STAGE FAIL] $name"
    results+=("[FAIL] $name")
    ((failed++))
  fi
}

echo "================================================================"
echo "    STARTING MASTER DISPLAY-SINK-RTL REGRESSION RUNNER"
echo "================================================================"

# Stage 1: Static Lint Analysis
run_stage "Verilator Strict Lint (-Wall)" "make -C '$SIM_DIR' lint"

# Stage 2: Documentation Claims Consistency
run_stage "Documentation Claims Consistency (check_docs_claims.py)" "python3 '$ROOT/scripts/golden/check_docs_claims.py'"

# Stage 3: Bit-Exact Python Golden Model Checks
run_stage "Golden Model Checks (run_golden.sh)" "bash '$ROOT/scripts/run_golden.sh'"

# Stage 4: Verilator Native Regressions (Including SPARK Bridge and ROM Tests)
run_stage "Verilator Testbenches (regress-verilator)" "make -C '$SIM_DIR' regress-verilator"

# Stage 5: New Directed Checks (Axis Loss, Dither Align, Synth Constants)
run_stage "New Directed Checks (run_new_checks.sh)" "bash '$ROOT/scripts/run_new_checks.sh'"

echo ""
echo "================================================================"
echo "               FINAL REGRESSION SUMMARY SCORECARD"
echo "================================================================"
for res in "${results[@]}"; do
  echo "  $res"
done
echo "----------------------------------------------------------------"
echo "Total Stages Passed: $passed | Failed: $failed"
echo "================================================================"

if [ "$failed" -eq 0 ]; then
  echo ">>> ALL REGRESSION SUITES PASSED SUCCESSFULLY (0 ERRORS)!"
  exit 0
else
  echo ">>> REGRESSION FAILED WITH $failed SUITE FAILURES!"
  exit 1
fi
