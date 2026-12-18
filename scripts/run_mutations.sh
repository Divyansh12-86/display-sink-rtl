#!/usr/bin/env bash
# run_mutations.sh -- bug-injection quality gate ("do the tests have teeth?").
# Works ONLY on a scratch copy of the repo; the working tree is never modified.
# For each mutation: the unmutated copy must PASS its check (baseline), then the mutated copy must FAIL (caught).
# Usage (repo root):  bash scripts/run_mutations.sh              # all mutations (about 15-25 min)
#                     bash scripts/run_mutations.sh dither_align no_backpressure   # a subset
#                     KEEP=1 bash scripts/run_mutations.sh       # keep the scratch dir for debugging
# Exit 0 only if every selected mutation is CAUGHT and every baseline passes. Needs verilator 5.x, python3.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d /tmp/mutations.XXXXXX)"
[ "${KEEP:-0}" = "1" ] || trap 'rm -rf "$WORK"' EXIT
tar --exclude=.git --exclude='sim/obj_dir' --exclude='sim/work' --exclude='sim/build_*' --exclude='sim/run_*' \
    --exclude='synth/build_timing' -C "$ROOT" -cf - . | tar -xf - -C "$WORK"
S="$WORK/sim"; G="$WORK/scripts/golden"
VFLAGS="--binary --timing --assert -Wno-fatal -Wno-lint -Wno-style -f files.f"

# --- runners: executed inside a run directory with $B = build dir; exit code 0 = test passes ---
r_csc()     { "$B/Vtb_color_golden" +MODE=0 +CSC=1 +GAMMA=0 +N=200000 +SEED=3 >/dev/null 2>&1; python3 "$G/check_color_golden.py" 0 1 0 >/dev/null 2>&1; }
r_bayer()   { "$B/Vtb_color_golden" +MODE=1 +N=200000 +SEED=5 >/dev/null 2>&1; python3 "$G/check_color_golden.py" 1 >/dev/null 2>&1; }
r_scaler()  { "$B/Vtb_scaler_golden" +SRC=0 +DST=1 +SEED=7 >/dev/null 2>&1; python3 "$G/check_scaler_golden.py" 0 1 >/dev/null 2>&1; }
r_dither()  { "$B/Vtb_dither_align" +FC=0 +N=100000 +SEED=4 >/dev/null 2>&1; python3 "$G/check_dither_align.py" 0 >/dev/null 2>&1; }
r_axis()    { timeout 200 "$B/Vtb_axis_loss" +SEED=1 >/dev/null 2>&1; }
r_tcon()    { timeout 600 "$B/Vtb_tcon" >/dev/null 2>&1; }
r_synth()   { python3 "$G/check_synth_constants.py" >/dev/null 2>&1; }
r_crv()     { timeout 1800 "$B/Vtb_crv_top" >/dev/null 2>&1 && python3 "$G/frame_model.py" >/dev/null 2>&1; }
r_csr()     { timeout 60 "$B/Vtb_csr" >/dev/null 2>&1; }
r_bridge()  { timeout 60 "$B/Vtb_spark_bridge" >/dev/null 2>&1; }
r_poly()    { timeout 60 "$B/Vtb_poly_rom" >/dev/null 2>&1; }
r_corner()  { timeout 120 "$B/Vtb_axis_corner" >/dev/null 2>&1; }

M_NAME=(csc_coeff bayer_matrix scaler_coeff_phase8 dither_align no_backpressure refresh_1pct synth_constants
        scoreboard_csc rx_liveness tcon_hsync_width scaler_row_width apb_w1c
        scoreboard_srgb scoreboard_downscale_1080_480
        spark_bridge_addr poly_rom_coeff dither_fc_align
        spark_bridge_alias spark_bridge_error
        c1_unexpected_sof c2_backpressure_b2b c3_midframe_reset)
M_FILE=(rtl/color/csc_matrix.sv rtl/color/dither_frc.sv rtl/scaler/polyphase_coeff_rom.sv rtl/color/color_top.sv
        rtl/top/axis_video_rx.sv rtl/common/display_pkg.sv rtl/tcon/tcon_timing_fsm.sv
        rtl/color/csc_matrix.sv rtl/top/axis_video_rx.sv rtl/tcon/tcon_timing_fsm.sv rtl/scaler/vertical_scaler.sv rtl/csr/display_sink_csr.sv
        rtl/color/gamma_rom_data.vh rtl/scaler/scaler_top.sv
        rtl/bridge/spark_apb_bridge.sv rtl/scaler/polyphase_coeff_rom.sv rtl/color/color_top.sv
        rtl/bridge/spark_apb_bridge.sv rtl/bridge/spark_apb_bridge.sv
        rtl/top/axis_video_rx.sv rtl/scaler/scaler_top.sv rtl/top/axis_video_rx.sv)
M_SED=("s/C_R_CR     = 16'sd459/C_R_CR     = 16'sd470/"
       "s/2'b01: bayer_val = 2'd2;/2'b01: bayer_val = 2'd1;/"
       "s/4'd8:  begin coeff_0 = -10'sd16; coeff_1 = 10'sd144; coeff_2 = 10'sd144;/4'd8:  begin coeff_0 = -10'sd16; coeff_1 = 10'sd150; coeff_2 = 10'sd138;/"
       "s/(px_pipe\[3\])/(px_pipe[0])/; s/(py_pipe\[3\])/(py_pipe[0])/"
       "s/assign s_axis_tready = enable \&\& !fifo_full;/assign s_axis_tready = enable;/"
       "s/32'd721554506/32'd728770051/"
       "0,/32'd721554506/s//32'd720976776/"
       "s/C_R_CR     = 16'sd459/C_R_CR     = 16'sd470/"
       "s/assign rd_en = enable \&\& downstream_ready \&\& !fifo_empty/assign rd_en = 1'b0 \&\& enable \&\& downstream_ready \&\& !fifo_empty/"
       "s/hs_end     <= params.h_active + params.h_front + params.h_sync;/hs_end     <= params.h_active + params.h_front + params.h_sync + 12'd2;/"
       "s/if (out_x_cnt >= dst_width) begin/if (out_x_cnt >= (dst_width - 12'd1)) begin/"
       "s/if (pwdata\[0\]) reg_irq_stat_vsync     <= 1'b0;/if (!pwdata[0]) reg_irq_stat_vsync    <= 1'b0;/"
       "s/8'd50: lut_srgb = 10'd33;/8'd50: lut_srgb = 10'd40;/"
       "s/h_step = 20'd196608;/h_step = 20'd196600;/"
       "s/paddr       = spark_addr\[11:0\];/paddr       = spark_addr[11:0] + 12'd4;/"
       "s/4'd3:  begin coeff_0 = -10'sd16; coeff_1 = 10'sd236;/4'd3:  begin coeff_0 = -10'sd16; coeff_1 = 10'sd230;/"
       "s/(fc_pipe\[3\])/(fc_pipe[0])/"
       "s/wire addr_match = (spark_addr\[31:12\] == 20'hF000_0);/wire addr_match = (spark_addr[31:12] == 20'hF000_0) || (spark_addr[31:12] == 20'h0000_0);/"
       "s/assign spark_err   = (state == ST_ACCESS \&\& pready) ? pslverr : reg_err;/assign spark_err   = 1'b0;/"
       "s/if (downstream_ready \&\& !fifo_empty \&\& r_tuser \&\& !sof_expected) begin/if (1'b0 \&\& downstream_ready \&\& !fifo_empty \&\& r_tuser \&\& !sof_expected) begin/"
       "s/assign ready_out = is_passthrough ? 1'b1 : (h_ready_out \&\& v_ready_out);/assign ready_out = 1'b1;/"
       "s/de        <= 1'b0;/de        <= 1'b1;/")
M_TOP=(tb_color_golden tb_color_golden tb_scaler_golden tb_dither_align tb_axis_loss tb_tcon none
       tb_crv_top tb_crv_top tb_crv_top tb_crv_top tb_csr
       tb_crv_top tb_crv_top
       tb_spark_bridge tb_poly_rom tb_crv_top
       tb_spark_bridge tb_spark_bridge
       tb_axis_corner tb_axis_corner tb_axis_corner)
M_RUN=(r_csc r_bayer r_scaler r_dither r_axis r_tcon r_synth
       r_crv r_crv r_crv r_crv r_csr
       r_crv r_crv
       r_bridge r_poly r_crv
       r_bridge r_bridge
       r_corner r_corner r_corner)

sel=(); for i in "${!M_NAME[@]}"; do
  if [ $# -eq 0 ]; then sel+=($i); else for a in "$@"; do [ "$a" = "${M_NAME[$i]}" ] && sel+=($i); done; fi
done
[ ${#sel[@]} -gt 0 ] || { echo "no matching mutation names"; exit 2; }

build() { ( cd "$S" && verilator $VFLAGS --top-module "$2" -Mdir "$WORK/b_$1" "../tb/$2.sv" > "$WORK/b_$1.log" 2>&1 ); }
runit() { # runner build_dir tag
  mkdir -p "$WORK/run_$3"; ( cd "$WORK/run_$3" && B="$2" && $1 ) 2>/dev/null; }

fail=0; declare -A built
echo "== baseline (unmutated copy must pass) =="
for i in "${sel[@]}"; do
  top=${M_TOP[$i]}; B=""
  if [ "$top" != "none" ]; then
    if [ -z "${built[$top]:-}" ]; then build "base_$top" "$top" || { echo "[BUILD FAIL] $top"; exit 2; }; built[$top]=1; fi
    B="$WORK/b_base_$top"
  fi
  if runit "${M_RUN[$i]}" "$B" "base_${M_NAME[$i]}"; then echo "  baseline ${M_NAME[$i]}: pass"
  else echo "  baseline ${M_NAME[$i]}: FAIL (the check fails on unmutated code; fix that first)"; fail=1; fi
done

echo "== mutations (each must be caught) =="
declare -a result
for i in "${sel[@]}"; do
  name=${M_NAME[$i]}; f="$WORK/${M_FILE[$i]}"; top=${M_TOP[$i]}
  cp "$f" "$WORK/orig.bak"; sed -i "${M_SED[$i]}" "$f"
  if cmp -s "$f" "$WORK/orig.bak"; then echo "  $name: MUTATION DID NOT APPLY (pattern drifted; update M_SED)"; result[$i]="NOT-APPLIED"; fail=1; continue; fi
  B=""
  if [ "$top" != "none" ]; then
    build "mut_$name" "$top" || { echo "  $name: mutated build failed (counts as caught only if intended)"; cp "$WORK/orig.bak" "$f"; result[$i]="BUILD-FAIL"; fail=1; continue; }
    B="$WORK/b_mut_$name"
  fi
  if runit "${M_RUN[$i]}" "$B" "mut_$name"; then echo "  $name: ESCAPED (tests still pass with the bug)"; result[$i]="ESCAPED"; fail=1
  else echo "  $name: caught"; result[$i]="caught"; fi
  cp "$WORK/orig.bak" "$f"
done
echo "== summary =="; for i in "${sel[@]}"; do printf '  %-22s %s\n' "${M_NAME[$i]}" "${result[$i]:-?}"; done
[ $fail = 0 ] && echo "[RUN_MUTATIONS] ALL MUTATIONS CAUGHT" || { echo "[RUN_MUTATIONS] PROBLEMS FOUND"; exit 1; }
