# Timing Optimization Log

Target Device: Lattice ECP5-85F (CABGA381, speed grade 6: nextpnr default; run_timing.sh passes --speed 6)
Target Clock: 150.00 MHz
Toolchain: Yosys 0.33 + nextpnr-ecp5 0.6

| Iteration | Change Description | Fmax (Grade 6, Seed 1) | Timing Status | Worst Path Source -> Sink | Gate Status |
|:---:|---|:---:|:---:|---|:---:|
| 0 (Base) | Baseline (Round 2 start, 4 patches installed) | 35.38 MHz | FAIL at 150.00 MHz | `u_tcon_fsm.v_cnt` -> `u_csr.stat_pixel_x` carry chain | PASS |
| 1 | Register pattern generator boundaries & limits | 34.18 MHz | FAIL at 150.00 MHz | `u_tcon_fsm.h_active_reg` -> carry chain | REVERTED (no Fmax gain) |
| 2 | Register CSR telemetry coordinates (`reg_stat_pixel_x/y`) | 33.05 MHz | FAIL at 150.00 MHz | `u_tcon_fsm.h_cnt` -> `u_tcon_fsm.params` / `u_pattern_live` | PASS (Round 2 baseline) |
| 2-AB | 3-seed A/B of Iter 2 (post-Q4 RTL): Keep A (36.92/35.54/34.22, med 35.54) vs Revert B (36.19/34.42/36.93, med 36.19 MHz) | 36.19 MHz (med) | FAIL at 150.00 MHz | `u_tcon_fsm.params` -> `u_csr.stat_pixel_x` | REVERTED Iter 2 (Version B median 36.19 > 35.54 MHz) |
| 3 | Register `de`, `pixel_x`, `pixel_y` in `tcon_timing_fsm.sv` | 34.60 / 36.45 / 37.74 MHz (med 36.45) | FAIL at 150.00 MHz | `u_scaler.u_h_scale.gen_banks[0].u_bank_ping` -> `u_bank_pong` | PASS (lint, `tb_tcon`, `tb_top`, `run_golden.sh`) |
| 4 | Add Stage 1b tap/coeff register stage in `horizontal_scaler.sv` | 41.03 / 43.26 / 44.65 MHz (med 43.26) | FAIL at 150.00 MHz | `u_tcon_fsm.pixel_y` -> `u_pattern_live.diff_y` | PASS (+30.9% median vs 33.05 MHz; lint, `tb_scaler`, `run_golden.sh`) |
| 5 | Narrow `inside_ball` in `pattern_generator_live.sv` to bounded 6x6 | 43.24 / 43.03 / 45.34 MHz (med 43.24) | FAIL at 150.00 MHz | `u_tcon_fsm.pixel_x` -> `u_pattern_live.diff_x` | REVERTED (median 43.24 < 43.26 MHz) |
| 6 | Phase 4 final RTL (CSR/pattern/top/scaler/SVA fixes) | 42.38 / 44.11 / 43.01 MHz (med 43.01) | FAIL at 150.00 MHz | `u_pattern_live.ball_y` -> `u_pattern_live.diff_y` | PASS (+30.1% median vs 33.05 MHz; lint, regression, golden, mutations, coverage) |
| 7 | Pipeline `inside_ball` Y-distance (`in_y_band_q`/`abs_y_sq_q`) in `pattern_generator_live.sv` | 43.17 / 45.82 / 47.32 MHz (med 45.82) | FAIL at 150.00 MHz | `u_pattern_live.ball_x` -> `u_pattern_live.diff_x` | PASS (+6.5% vs 43.01 MHz / +38.6% vs 33.05 MHz; lint, regression, golden, mutations, coverage) |

---

## Timing Baseline Attribution (Seeds 1–3 Median, Grade 6)

| Baseline | Median Fmax | Final Median Fmax | Gain | Notes |
|:---|---:|---:|---:|:---|
| Round-3 headline | 33.05 MHz | 45.82 MHz | **+38.6%** | Old Round-3 baseline |
| Same code at start of Round 4 | 35.54 MHz | 45.82 MHz | **+28.9%** | Seeds 36.92 / 35.54 / 34.22 MHz |
| Post-revert of Iteration 2 | 36.19 MHz | 45.82 MHz | **+26.6%** | Seeds 36.19 / 34.42 / 36.93 MHz |
| Phase 4 pre-Y-pipeline | 43.01 MHz | 45.82 MHz | **+6.5%** | Seeds 42.38 / 44.11 / 43.01 MHz |

- **Q3 Criterion**: Met (**45.82 MHz** $\ge$ 39.7 MHz target).

---

## Timing Target Tiers (Measured with `scripts/run_timing_targets.sh "25.2 74.25 148.5 150" 1 6`)

| Target Frequency | Mode Supported | Measured Fmax | Result | Speed Grade | Seed |
|---:|:---|:---:|---:|:---:|:---:|
| **25.20 MHz** | **Tier A: 480p60 (1 px/clk with `fast_sim_en=1`) and all slower 480p rates (24, 30, 45 Hz)** | **43.17 MHz** | **PASS** | 6 | 1 |
| **74.25 MHz** | Tier B: 720p60 | 43.17 MHz | **FAIL** | 6 | 1 |
| **148.50 MHz** | Tier C: 1080p60 CTA-861 standard pixel clock | 43.17 MHz | **FAIL** | 6 | 1 |
| **150.00 MHz** | Tier C: 1080p60 system clock (CTA-861 rounded) | 43.17 MHz | **FAIL** | 6 | 1 |

### Hardware Implementation Note
- **Tier A (25.20 MHz)**: Fully closed and verified on Lattice ECP5-85F (-6 speed grade) at **43.17 MHz** (seed 1; median **45.82 MHz** across seeds 1–3; `LUT4: 6461, TRELLIS_FF: 2064, DP16KD: 17, MULT18X18D: 26`).
- **Optimization Attempts**: (1) A/B testing and reverting Iter 2 CSR telemetry registers (median 36.19 vs 35.54 MHz), (2) registering `de`/`pixel_x`/`pixel_y` in `tcon_timing_fsm.sv` (median 36.45 MHz), (3) adding Stage 1b tap/coefficient registers in `horizontal_scaler.sv` (median 43.26 MHz), (4) testing bounded 6x6 `inside_ball` arithmetic in `pattern_generator_live.sv` (median 43.24 MHz, reverted), and (5) pipelining `inside_ball` Y-distance (`in_y_band_q`/`abs_y_sq_q`) in `pattern_generator_live.sv` (median 45.82 MHz, +6.5% over 43.01 MHz, kept). Remaining critical path for Tiers B/C (74.25 / 148.5 / 150 MHz) is `u_pattern_live.ball_x -> u_pattern_live.diff_x` (and `u_tcon_fsm.pixel_x -> u_pattern_live.diff_x`).
