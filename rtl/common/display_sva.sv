// =============================================================================
// File: display_sva.sv
// Description: Comprehensive SystemVerilog Assertions (SVA) and Protocol
//              Monitors for Display Sink Controller Subsystems:
//              1. Receiver Liveness & Backpressure Handshake Protocol
//              2. Synchronous FIFO Safety (Overflow / Underflow Prevention)
//              3. T-CON Timing Protocol & Glass Physical Strobes (STV, CPV, TP_LOAD, POL)
//              4. 2D Spatial Scaler Geometry & Raster Slot Timing
//              5. SoC APB CSR Bus Protocol & W1C Clearing Integrity
// =============================================================================

`timescale 1ns / 1ps

module display_sva
  import display_pkg::*;
(
  input logic        clk,
  input logic        rst_n,
  input logic        enable,

  // T-CON & Timing Signals
  input res_mode_e   res_mode,
  input res_mode_e   src_res_mode,
  input rate_mode_e  rate_mode,
  input logic        tcon_de,
  input logic        tcon_hsync,
  input logic        tcon_vsync,
  input logic        stv,
  input logic        cpv,
  input logic        tp_load,
  input logic        pol,

  // AXI4-Stream Video Slave Signals
  input logic [23:0] s_axis_tdata,
  input logic        s_axis_tvalid,
  input logic        s_axis_tready,
  input logic        s_axis_tuser,
  input logic        s_axis_tlast,

  // Scaled & Panel Video Output Signals
  input logic [7:0]  panel_r,
  input logic [7:0]  panel_g,
  input logic [7:0]  panel_b,
  input logic        panel_de,
  input logic        panel_hsync,
  input logic        panel_vsync,

  // --- Extended Signals for T9 Assertions ---
  // 1. Receiver & FIFO
  input logic        rx_de,
  input logic [1:0]  rx_state,
  input logic        rx_fifo_empty,
  input logic        rx_downstream_ready,
  input logic        fifo_wr_en,
  input logic        fifo_full,
  input logic        fifo_rd_en,

  // 2. T-CON Timing parameters
  input logic [11:0] tcon_h_sync_width,
  input logic [11:0] tcon_v_sync_lines,
  input logic [11:0] tcon_v_cnt,

  // 3. Scaler stream & geometry
  input logic        scaler_out_de,
  input logic        scaler_out_hsync,
  input logic        scaler_out_vsync,
  input logic [11:0] scaler_target_w,
  input logic [11:0] scaler_target_h,
  input logic [3:0]  v_slot_delta,

  // 4. APB CSR
  input logic        psel,
  input logic        penable,
  input logic        pwrite,
  input logic        pready,
  input logic [11:0] paddr,
  input logic [31:0] pwdata,
  input logic [31:0] irq_stat,

  // 5. Error Telemetry
  output int         sva_errors
);

`ifndef VERILATOR
  // ===========================================================================
  // 1. Concurrent SVA Properties (Formal Tools / QuestaSim / VCS)
  // ===========================================================================

  // Property 1: When reset is low, panel strobes and DE must remain inactive
  property p_reset_quiescent;
    @(posedge clk) !rst_n |-> (!panel_de && !tcon_de && !stv && !cpv && !tp_load);
  endproperty
  a_reset_quiescent: assert property (p_reset_quiescent)
    else $error("[SVA FAIL] Reset violation: Outputs active during rst_n=0!");

  // Property 2: AXI4-Stream Data Stability: When tvalid is asserted and tready is low,
  // data, tuser, and tlast must remain constant until handshake completes.
  property p_axis_data_stable;
    @(posedge clk) disable iff (!rst_n)
    (s_axis_tvalid && !s_axis_tready) |=> 
    ($stable(s_axis_tdata) && $stable(s_axis_tuser) && $stable(s_axis_tlast) && s_axis_tvalid);
  endproperty
  a_axis_data_stable: assert property (p_axis_data_stable)
    else $error("[SVA FAIL] AXI-Stream Protocol Violation: s_axis_tdata changed during stalled handshake!");

  // Property 3: No X or Z propagation on active video output data
  property p_no_x_on_active_de;
    @(posedge clk) disable iff (!rst_n)
    panel_de |-> (!$isunknown(panel_r) && !$isunknown(panel_g) && !$isunknown(panel_b));
  endproperty
  a_no_x_on_active_de: assert property (p_no_x_on_active_de)
    else $error("[SVA FAIL] Metastability / X-propagation detected in panel RGB data while panel_de is asserted!");

  // Property 4: STV (Vertical Start Pulse) must never coincide with high panel_de
  property p_stv_in_blanking;
    @(posedge clk) disable iff (!rst_n)
    stv |-> (!tcon_de && !panel_de);
  endproperty
  a_stv_in_blanking: assert property (p_stv_in_blanking)
    else $error("[SVA FAIL] Physical Strobe Violation: STV asserted during active video region!");

  // Property 5: CPV (Row Clock) and TP_LOAD (Line Latch) must never assert simultaneously
  property p_cpv_tp_load_exclusive;
    @(posedge clk) disable iff (!rst_n)
    cpv |-> (!tp_load);
  endproperty
  a_cpv_tp_load_exclusive: assert property (p_cpv_tp_load_exclusive)
    else $error("[SVA FAIL] Gate / Source Strobe Collision: CPV and TP_LOAD asserted concurrently!");

  // Property 6: DE and Syncs are mutually exclusive (DE active only outside blanking)
  property p_de_sync_exclusive;
    @(posedge clk) disable iff (!rst_n)
    panel_de |-> (!panel_hsync && !panel_vsync);
  endproperty
  a_de_sync_exclusive: assert property (p_de_sync_exclusive)
    else $error("[SVA FAIL] Active Video Region Violation: DE and Syncs asserted simultaneously!");

  // Property 7: No X or Z on control strobes after reset release
  property p_no_x_on_control_strobes;
    @(posedge clk) disable iff (!rst_n)
    (!$isunknown(panel_de) && !$isunknown(panel_hsync) && !$isunknown(panel_vsync) &&
     !$isunknown(stv) && !$isunknown(cpv) && !$isunknown(tp_load) && !$isunknown(pol));
  endproperty
  a_no_x_on_control_strobes: assert property (p_no_x_on_control_strobes)
    else $error("[SVA FAIL] Metastability / X detected on glass control strobes!");

`endif

  // ===========================================================================
  // 2. Dynamic Immediate Simulation Assertions (All Simulators: Verilator, Questa)
  // ===========================================================================

  // ---------------------------------------------------------------------------
  // Check 1: Receiver Liveness (§T9.1)
  // When FIFO is non-empty, downstream ready, and state is ACTIVE (2'd2),
  // de must assert within 8 clock cycles (guards against Defect A lockups).
  // ---------------------------------------------------------------------------
  int rx_live_wait;
  int err_rx;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rx_live_wait <= 0;
      err_rx       <= 0;
    end else if (enable) begin
      if (!rx_fifo_empty && rx_downstream_ready && (rx_state == 2'd2)) begin
        if (rx_de) begin
          rx_live_wait <= 0;
        end else begin
          rx_live_wait <= rx_live_wait + 1;
          a_rx_liveness: assert (rx_live_wait < 8)
            else begin
              $error("[SVA FAIL] Receiver Liveness: de did not assert within 8 cycles while FIFO non-empty and downstream ready!");
              err_rx <= err_rx + 1;
            end
        end
      end else begin
        rx_live_wait <= 0;
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Check 2: FIFO Safety (§T9.2)
  // Never a write while full; never a read while empty.
  // ---------------------------------------------------------------------------
  int err_fifo;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      err_fifo <= 0;
    end else if (enable) begin
      a_fifo_no_overflow: assert (!(fifo_wr_en && fifo_full))
        else begin
          $error("[SVA FAIL] FIFO Overflow: write asserted while FIFO is full!");
          err_fifo <= err_fifo + 1;
        end
      a_fifo_no_underflow: assert (!(fifo_rd_en && rx_fifo_empty))
        else begin
          $error("[SVA FAIL] FIFO Underflow: read asserted while FIFO is empty!");
          err_fifo <= err_fifo + 1;
        end
    end
  end

  // ---------------------------------------------------------------------------
  // Check 3: T-CON Physical Glass Strobes & Timing (§T9.3)
  // STV once per frame; CPV and TP_LOAD once per line; POL toggles every line;
  // hsync high exactly h_sync ticks; vsync high exactly v_sync lines.
  // ---------------------------------------------------------------------------
  res_mode_e  res_mode_d, src_res_mode_d;
  rate_mode_e rate_mode_d;
  wire mode_changed = (res_mode != res_mode_d) || (rate_mode != rate_mode_d) || (src_res_mode != src_res_mode_d);

  int blank_cycles;
  wire int mode_trans_cnt = blank_cycles;
  int stv_cnt_frame;
  int cpv_cnt_line;
  int tp_load_cnt_line;
  int hsync_ticks;
  int vsync_lines;
  int err_tcon;
  logic pol_prev;
  logic pol_first_line;
  logic stv_d;
  logic cpv_d;
  logic tp_load_d;
  logic tcon_hs_d;
  logic tcon_vs_d;
  logic tcon_first_frame;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      stv_cnt_frame    <= 0;
      cpv_cnt_line     <= 0;
      tp_load_cnt_line <= 0;
      hsync_ticks      <= 0;
      vsync_lines      <= 0;
      err_tcon         <= 0;
      pol_prev         <= 1'b0;
      pol_first_line   <= 1'b1;
      stv_d            <= 1'b0;
      cpv_d            <= 1'b0;
      tp_load_d        <= 1'b0;
      tcon_hs_d        <= 1'b0;
      tcon_vs_d        <= 1'b0;
      tcon_first_frame <= 1'b1;
    end else if (enable) begin
      stv_d     <= stv;
      cpv_d     <= cpv;
      tp_load_d <= tp_load;
      tcon_hs_d <= tcon_hsync;
      tcon_vs_d <= tcon_vsync;

      if (mode_changed) begin
        cpv_cnt_line     <= 0;
        tp_load_cnt_line <= 0;
        stv_cnt_frame    <= 0;
        hsync_ticks      <= 0;
        vsync_lines      <= 0;
        pol_first_line   <= 1'b1;
      end else begin
        // Count rising edges of strobes
        if (cpv && !cpv_d)         cpv_cnt_line <= cpv_cnt_line + 1;
        if (tp_load && !tp_load_d) tp_load_cnt_line <= tp_load_cnt_line + 1;

        // HSync tick width counter
        if (tcon_hsync) begin
          hsync_ticks <= hsync_ticks + 1;
        end else if (tcon_hs_d && !tcon_hsync) begin
          // Falling edge of HSync
          if (tcon_h_sync_width > 0 && mode_trans_cnt == 0) begin
            a_tcon_hsync_width: assert (hsync_ticks == int'(tcon_h_sync_width))
              else begin
                $error("[SVA FAIL] T-CON HSync pulse width mismatch: expected %0d ticks, got %0d", tcon_h_sync_width, hsync_ticks);
                err_tcon <= err_tcon + 1;
              end
          end
          hsync_ticks <= 0;
        end

        // Line boundary: falling edge of HSync
        if (tcon_hs_d && !tcon_hsync) begin
          if (!tcon_first_frame && !pol_first_line && mode_trans_cnt == 0) begin
            a_tcon_cpv_per_line: assert (cpv_cnt_line == 1)
              else begin
                $error("[SVA FAIL] T-CON CPV violation: asserted %0d times in line (expected 1)", cpv_cnt_line);
                err_tcon <= err_tcon + 1;
              end
            a_tcon_tp_load_per_line: assert (tp_load_cnt_line == 1)
              else begin
                $error("[SVA FAIL] T-CON TP_LOAD violation: asserted %0d times in line (expected 1)", tp_load_cnt_line);
                err_tcon <= err_tcon + 1;
              end
            a_tcon_pol_toggle: assert ((tcon_v_cnt == 0 && res_mode == RES_720P) ? (pol == pol_prev) : (pol != pol_prev))
              else begin
                $error("[SVA FAIL] T-CON POL violation: unexpected polarity at line %0d! pol=%b pol_prev=%b time=%0t", tcon_v_cnt, pol, pol_prev, $time);
                err_tcon <= err_tcon + 1;
              end
          end
          pol_first_line   <= 1'b0;
          pol_prev         <= pol;
          cpv_cnt_line     <= 0;
          tp_load_cnt_line <= 0;
          if (tcon_vsync) vsync_lines <= vsync_lines + 1;
        end

        // Frame boundary: rising edge of VSync
        if (tcon_vsync && !tcon_vs_d) begin
          if (!tcon_first_frame && mode_trans_cnt == 0) begin
            a_tcon_stv_per_frame: assert (stv_cnt_frame == 1)
              else begin
                $error("[SVA FAIL] T-CON STV violation: asserted %0d times in frame (expected 1)", stv_cnt_frame);
                err_tcon <= err_tcon + 1;
              end
          end
          stv_cnt_frame    <= (stv && !stv_d) ? 1 : 0;
          tcon_first_frame <= 1'b0;
          pol_first_line   <= 1'b1;
        end else if (stv && !stv_d) begin
          stv_cnt_frame    <= stv_cnt_frame + 1;
        end

        // Falling edge of VSync: check line count
        if (tcon_vs_d && !tcon_vsync) begin
          if (tcon_v_sync_lines > 0 && !tcon_first_frame && mode_trans_cnt == 0) begin
            a_tcon_vsync_lines: assert (vsync_lines == int'(tcon_v_sync_lines))
              else begin
                $error("[SVA FAIL] T-CON VSync line width mismatch: expected %0d lines, got %0d", tcon_v_sync_lines, vsync_lines);
                err_tcon <= err_tcon + 1;
              end
          end
          vsync_lines <= 0;
        end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Check 4: Scaler Geometry & Vertical Slot Delta (§T9.4)
  // out_de high dst_width per row, rows/frame == dst_height, slot delta <= 3.
  // ---------------------------------------------------------------------------
  int sc_px_cnt;
  int sc_row_cnt;
  int err_scaler;
  logic sc_hs_d;
  logic sc_vs_d;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sc_px_cnt  <= 0;
      sc_row_cnt <= 0;
      err_scaler <= 0;
      sc_hs_d    <= 1'b0;
      sc_vs_d    <= 1'b0;
    end else if (enable) begin
      sc_hs_d <= scaler_out_hsync;
      sc_vs_d <= scaler_out_vsync;

      if (mode_changed) begin
        sc_px_cnt  <= 0;
        sc_row_cnt <= 0;
      end else begin
        if (scaler_out_de) begin
          sc_px_cnt <= sc_px_cnt + 1;
        end
        if (scaler_out_hsync && !sc_hs_d && sc_px_cnt > 0) begin
          sc_row_cnt <= sc_row_cnt + 1;
          if (mode_trans_cnt == 0 && scaler_target_w > 0) begin
            a_scaler_row_width: assert (sc_px_cnt == int'(scaler_target_w))
              else begin
                $error("[SVA FAIL] Scaler Width mismatch: expected %0d active pixels, got %0d", scaler_target_w, sc_px_cnt);
                err_scaler <= err_scaler + 1;
              end
          end
          sc_px_cnt <= 0;
        end

        if (scaler_out_vsync && !sc_vs_d && (sc_row_cnt > 0 || (scaler_out_hsync && !sc_hs_d && sc_px_cnt > 0))) begin
          automatic int eff_rows = sc_row_cnt + ((scaler_out_hsync && !sc_hs_d && sc_px_cnt > 0) ? 1 : 0);
          if (mode_trans_cnt == 0 && scaler_target_h > 0) begin
            a_scaler_frame_height: assert (eff_rows == int'(scaler_target_h))
              else begin
                $error("[SVA FAIL] Scaler Height mismatch: expected %0d rows, got %0d", scaler_target_h, eff_rows);
                err_scaler <= err_scaler + 1;
              end
          end
          sc_row_cnt <= 0;
        end

        // Slot delta limit assertion (Defect B safeguard)
        a_scaler_slot_delta_limit: assert (v_slot_delta <= 4'd3)
          else begin
            $error("[SVA FAIL] Scaler Vertical Slot Delta exceeded limit of 3 (got %0d)!", v_slot_delta);
            err_scaler <= err_scaler + 1;
          end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Check 5: APB CSR Protocol & W1C Integrity (§T9.5)
  // pready within N cycles of penable; write effect only on psel && penable && pwrite;
  // write-1-to-clear bits clear only on written 1.
  // ---------------------------------------------------------------------------
  int apb_wait_cnt;
  int err_apb;
  logic [31:0] irq_stat_prev;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      apb_wait_cnt  <= 0;
      err_apb       <= 0;
      irq_stat_prev <= 32'd0;
    end else begin
      irq_stat_prev <= irq_stat;

      // 1. pready latency check
      if (psel && penable) begin
        if (pready) begin
          apb_wait_cnt <= 0;
        end else begin
          apb_wait_cnt <= apb_wait_cnt + 1;
          a_apb_pready_latency: assert (apb_wait_cnt < 4)
            else begin
              $error("[SVA FAIL] APB Protocol: pready did not assert within 4 cycles of penable!");
              err_apb <= err_apb + 1;
            end
        end
      end else begin
        apb_wait_cnt <= 0;
      end

      // 2. pready without psel violation
      if (penable && !psel) begin
        a_apb_no_pready_without_psel: assert (!pready)
          else begin
            $error("[SVA FAIL] APB Protocol: pready asserted while psel is deasserted!");
            err_apb <= err_apb + 1;
          end
      end

      // 3. W1C assertion: irq_stat bit clear requires write transaction to 0x014 with pwdata bit high
      for (int b = 0; b < 2; b++) begin
        if (irq_stat_prev[b] && !irq_stat[b]) begin
          a_apb_w1c_integrity: assert (psel && penable && pwrite && (paddr == 12'h014) && pwdata[b])
            else begin
              $error("[SVA FAIL] APB CSR W1C: irq_stat bit %0d cleared without valid W1C write transaction!", b);
              err_apb <= err_apb + 1;
            end
        end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Check 6: Raster Active Geometry Checking (Existing Dynamic Monitor)
  // ---------------------------------------------------------------------------
  int h_active_cnt;
  int prev_h_active;
  int v_active_cnt;
  int err_raster;
  logic vsync_d1;
  logic panel_de_d1;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      res_mode_d     <= RES_1080P;
      src_res_mode_d <= RES_1080P;
      rate_mode_d    <= RATE_60HZ;
      blank_cycles   <= 3000;
      h_active_cnt   <= 0;
      prev_h_active  <= 0;
      v_active_cnt   <= 0;
      err_raster     <= 0;
      vsync_d1       <= 1'b0;
      panel_de_d1    <= 1'b0;
    end else if (enable) begin
      res_mode_d     <= res_mode;
      src_res_mode_d <= src_res_mode;
      rate_mode_d    <= rate_mode;
      vsync_d1       <= panel_vsync;
      panel_de_d1    <= panel_de;

      if (mode_changed) begin
        blank_cycles <= 3000; // Mask transition cycles during reconfiguration
        h_active_cnt <= 0;
        v_active_cnt <= 0;
      end else if (blank_cycles > 0) begin
        blank_cycles <= blank_cycles - 1;
        h_active_cnt <= 0;
        v_active_cnt <= 0;
      end

      // Frame Boundary Check on rising edge of VSync
      if (panel_vsync && !vsync_d1) begin
        if (blank_cycles == 0 && v_active_cnt > 0) begin
          case (res_mode)
            RES_480P:  assert (v_active_cnt == 480)
                         else begin
                           $error("[SVA FAIL] 480p frame height mismatch: expected 480, got %0d", v_active_cnt);
                           err_raster <= err_raster + 1;
                         end
            RES_720P:  assert (v_active_cnt == 720)
                         else begin
                           $error("[SVA FAIL] 720p frame height mismatch: expected 720, got %0d", v_active_cnt);
                           err_raster <= err_raster + 1;
                         end
            RES_1080P: assert (v_active_cnt == 1080)
                         else begin
                           $error("[SVA FAIL] 1080p frame height mismatch: expected 1080, got %0d", v_active_cnt);
                           err_raster <= err_raster + 1;
                         end
            default: ;
          endcase
        end
        v_active_cnt <= 0;
      end

      if (panel_de) begin
        if (blank_cycles == 0) begin
          h_active_cnt <= h_active_cnt + 1;
        end
      end else if (panel_de_d1 && !panel_de) begin
        if (blank_cycles == 0 && h_active_cnt > 0) begin
          prev_h_active <= h_active_cnt;
          v_active_cnt  <= v_active_cnt + 1;
          case (res_mode)
            RES_480P: begin
              assert (h_active_cnt == 640)
                else begin
                  $error("[SVA FAIL] 480p line width mismatch: expected 640, got %0d", h_active_cnt);
                  err_raster <= err_raster + 1;
                end
            end
            RES_720P: begin
              assert (h_active_cnt == 1280)
                else begin
                  $error("[SVA FAIL] 720p line width mismatch: expected 1280, got %0d", h_active_cnt);
                  err_raster <= err_raster + 1;
                end
            end
            RES_1080P: begin
              assert (h_active_cnt == 1920)
                else begin
                  $error("[SVA FAIL] 1080p line width mismatch: expected 1920, got %0d", h_active_cnt);
                  err_raster <= err_raster + 1;
                end
            end
            default: ;
          endcase
          h_active_cnt <= 0;
        end
      end
    end
  end

  assign sva_errors = err_rx + err_fifo + err_tcon + err_scaler + err_apb + err_raster;

endmodule : display_sva
