// =============================================================================
// File: tb_axis_corner.sv
// Description: Directed corner-case verification for P0 items C1, C2, C3:
//   C1: Unexpected SOF (tuser=1) mid-frame in axis_video_rx / display_sink_top
//   C2: Zero-idle back-to-back frames with 480p->720p upscaling & backpressure
//   C3: Mid-frame mode change & reset recovery through full pipeline
// =============================================================================

`timescale 1ns / 1ps

module tb_axis_corner;
  import display_pkg::*;

  localparam time CLK_PERIOD = 6.666ns;

  logic          clk;
  logic          rst_n;
  logic          enable;
  res_mode_e     res_mode;
  res_mode_e     src_res_mode;
  rate_mode_e    rate_mode;
  pattern_mode_e pat_mode;
  logic [23:0]   ext_video_rgb;
  logic          ext_video_sel;
  logic          fast_sim_en;
  logic          csc_enable;
  logic [1:0]    gamma_mode;
  logic          dither_enable;

  logic [23:0]   s_axis_tdata;
  logic          s_axis_tvalid;
  logic          s_axis_tready;
  logic          s_axis_tuser;
  logic          s_axis_tlast;

  logic [7:0]    panel_r, panel_g, panel_b;
  logic          panel_de, panel_hsync, panel_vsync;
  logic [11:0]   cur_pixel_x, cur_pixel_y;
  logic          cur_pixel_en;
  logic          stv, cpv, oe, tp_load, pol;
  logic [31:0]   prdata;
  logic          pready, pslverr, irq;

  display_sink_top dut (
    .clk           (clk),
    .rst_n         (rst_n),
    .enable        (enable),
    .res_mode      (res_mode),
    .src_res_mode  (src_res_mode),
    .rate_mode     (rate_mode),
    .pat_mode      (pat_mode),
    .ext_video_rgb (ext_video_rgb),
    .ext_video_sel (ext_video_sel),
    .fast_sim_en   (fast_sim_en),
    .csc_enable    (csc_enable),
    .gamma_mode    (gamma_mode),
    .dither_enable (dither_enable),
    .s_axis_tdata  (s_axis_tdata),
    .s_axis_tvalid (s_axis_tvalid),
    .s_axis_tready (s_axis_tready),
    .s_axis_tuser  (s_axis_tuser),
    .s_axis_tlast  (s_axis_tlast),
    .panel_r       (panel_r),
    .panel_g       (panel_g),
    .panel_b       (panel_b),
    .panel_de      (panel_de),
    .panel_hsync   (panel_hsync),
    .panel_vsync   (panel_vsync),
    .cur_pixel_x   (cur_pixel_x),
    .cur_pixel_y   (cur_pixel_y),
    .cur_pixel_en  (cur_pixel_en),
    .stv           (stv),
    .cpv           (cpv),
    .oe            (oe),
    .tp_load       (tp_load),
    .pol           (pol),
    .psel          (1'b0),
    .penable       (1'b0),
    .pwrite        (1'b0),
    .paddr         (12'd0),
    .pwdata        (32'd0),
    .prdata        (prdata),
    .pready        (pready),
    .pslverr       (pslverr),
    .irq           (irq)
  );

  initial clk = 1'b0;
  always #(CLK_PERIOD / 2) clk = ~clk;

  int err_count = 0;

  task automatic send_beat(input [23:0] data, input logic tuser, input logic tlast);
    int wait_cnt;
    s_axis_tdata  = data;
    s_axis_tvalid = 1'b1;
    s_axis_tuser  = tuser;
    s_axis_tlast  = tlast;
    wait_cnt = 0;
    do begin
      @(posedge clk);
      wait_cnt++;
      if (wait_cnt > 10000) $fatal(1, "[TB_AXIS_CORNER] Timeout waiting for s_axis_tready!");
    end while (!s_axis_tready);
  endtask

  task automatic reset_dut();
    rst_n         = 1'b0;
    enable        = 1'b0;
    res_mode      = RES_480P;
    src_res_mode  = RES_480P;
    rate_mode     = RATE_60HZ;
    pat_mode      = PAT_COLORBARS;
    ext_video_rgb = 24'd0;
    ext_video_sel = 1'b1;
    fast_sim_en   = 1'b1;
    csc_enable    = 1'b0;
    gamma_mode    = 2'd0;
    dither_enable = 1'b0;
    s_axis_tdata  = 24'd0;
    s_axis_tvalid = 1'b0;
    s_axis_tuser  = 1'b0;
    s_axis_tlast  = 1'b0;
    repeat (6) @(posedge clk);
    rst_n  = 1'b1;
    repeat (4) @(posedge clk);
    enable = 1'b1;
  endtask

  initial begin
    $display("================================================================");
    $display("[TB_AXIS_CORNER] Starting C1/C2/C3 Corner-Case Verification");
    $display("================================================================");

    // -------------------------------------------------------------------------
    // C1: Unexpected SOF (tuser=1) mid-frame in axis_video_rx
    // -------------------------------------------------------------------------
    reset_dut();
    $display("[TB_AXIS_CORNER] >> C1: Unexpected SOF Mid-Frame Recovery (480p->480p)");
    begin : b_c1
      int f1_px;
      int stale_px;
      bit saw_f1_vsync;
      bit first_ok;

      f1_px = 0;
      stale_px = 0;
      saw_f1_vsync = 1'b0;
      first_ok = 1'b0;

      // Send partial Frame 0: 3 full lines + 50 pixels of line 3 (marker 8'hAA)
      for (int y = 0; y < 3; y++) begin
        for (int x = 0; x < 640; x++) begin
          send_beat({8'hAA, y[7:0], x[7:0]}, (y == 0 && x == 0), (x == 639));
        end
      end
      for (int x = 0; x < 50; x++) begin
        send_beat({8'hAA, 8'h03, x[7:0]}, 1'b0, 1'b0);
      end

      // Abort Frame 0 mid-line with unexpected SOF (tuser=1) for Frame 1 (marker 8'h55)
      fork
        begin
          for (int y = 0; y < 480; y++) begin
            for (int x = 0; x < 640; x++) begin
              send_beat({8'h55, y[7:0], x[7:0]}, (y == 0 && x == 0), (x == 639));
            end
          end
          s_axis_tvalid = 1'b0;
          s_axis_tuser  = 1'b0;
          s_axis_tlast  = 1'b0;
          repeat (200) @(posedge clk);
        end
        begin
          // Wait for Frame 1 VSync (triggered by unexpected SOF)
          @(posedge panel_vsync);
          saw_f1_vsync = 1'b1;
          for (int c = 0; c < 350000; c++) begin
            @(posedge clk);
            if (panel_de) begin
              if (f1_px == 0 && {panel_r, panel_g, panel_b} == 24'h550000) first_ok = 1'b1;
              if (panel_r == 8'hAA) stale_px++;
              f1_px++;
            end
          end
        end
      join

      if (!saw_f1_vsync || f1_px != 307200 || stale_px != 0 || !first_ok) begin
        $display("[FAIL C1] vsync=%0b f1_px=%0d (exp 307200) stale=%0d first_ok=%0b",
                 saw_f1_vsync, f1_px, stale_px, first_ok);
        err_count++;
      end else begin
        $display("  [PASS C1] Unexpected SOF recovered cleanly: 307200 px intact, 0 stale pixels.");
      end
    end

    // -------------------------------------------------------------------------
    // C2: Zero-Idle Back-to-Back Frames with 480p->720p Upscaling
    // -------------------------------------------------------------------------
    reset_dut();
    res_mode     = RES_720P;
    src_res_mode = RES_480P;
    $display("[TB_AXIS_CORNER] >> C2: Zero-Idle Back-to-Back Frames (480p->720p)");
    begin : b_c2
      int total_px;
      int row_px;
      int rows_ok;
      bit de_d;
      bit tx_done;

      total_px = 0;
      row_px   = 0;
      rows_ok  = 0;
      de_d     = 1'b0;
      tx_done  = 1'b0;

      fork
        begin
          // 2 full frames with zero idle cycles between lines AND between frames
          for (int f = 0; f < 2; f++) begin
            for (int y = 0; y < 480; y++) begin
              for (int x = 0; x < 640; x++) begin
                send_beat({8'h40, y[7:0], x[7:0]}, (y == 0 && x == 0), (x == 639));
              end
            end
          end
          s_axis_tvalid = 1'b0;
          s_axis_tuser  = 1'b0;
          s_axis_tlast  = 1'b0;
          repeat (800000) @(posedge clk);
          tx_done = 1'b1;
        end
        begin
          for (int c = 0; c < 4000000 && !tx_done; c++) begin
            @(posedge clk);
            if (panel_de) begin
              row_px++;
              total_px++;
            end else if (de_d && !panel_de) begin
              if (row_px == 1280) rows_ok++;
              row_px = 0;
            end
            de_d = panel_de;
            if (total_px == (2 * 1280 * 720) && rows_ok == (2 * 720)) tx_done = 1'b1;
          end
        end
      join

      if (total_px != (2 * 1280 * 720) || rows_ok != (2 * 720)) begin
        $display("[FAIL C2] total_px=%0d (exp %0d), rows_1280=%0d (exp %0d)",
                 total_px, 2 * 1280 * 720, rows_ok, 2 * 720);
        err_count++;
      end else begin
        $display("  [PASS C2] Back-to-back zero-idle frames exact: %0d px across %0d rows.",
                 total_px, rows_ok);
      end
    end

    // -------------------------------------------------------------------------
    // C3: Mid-Frame Mode Change & Reset Recovery through display_sink_top
    // -------------------------------------------------------------------------
    reset_dut();
    $display("[TB_AXIS_CORNER] >> C3: Mid-Frame Mode Change & Reset Recovery (480p -> 720p)");
    begin : b_c3
      int rec_px;
      int rec_rows_ok;
      int row_px;
      bit de_d;

      rec_px      = 0;
      rec_rows_ok = 0;
      row_px      = 0;
      de_d        = 1'b0;

      // Stream partial 480p frame (20 lines)
      for (int y = 0; y < 20; y++) begin
        for (int x = 0; x < 640; x++) begin
          send_beat({8'hCC, y[7:0], x[7:0]}, (y == 0 && x == 0), (x == 639));
        end
      end

      // Mid-frame mode switch + synchronous/async reset pulse
      s_axis_tvalid = 1'b0;
      s_axis_tuser  = 1'b0;
      s_axis_tlast  = 1'b0;
      rst_n         = 1'b0;
      res_mode      = RES_720P;
      src_res_mode  = RES_720P;
      repeat (6) @(posedge clk);
      rst_n = 1'b1;
      repeat (4) @(posedge clk);

      // Stream clean 720p frame and verify exact 1280x720 recovery
      fork
        begin
          for (int y = 0; y < 720; y++) begin
            for (int x = 0; x < 1280; x++) begin
              send_beat({8'h77, y[7:0], x[7:0]}, (y == 0 && x == 0), (x == 1279));
            end
          end
          s_axis_tvalid = 1'b0;
          s_axis_tuser  = 1'b0;
          s_axis_tlast  = 1'b0;
          repeat (200) @(posedge clk);
        end
        begin
          for (int c = 0; c < 1000000; c++) begin
            @(posedge clk);
            if (panel_de) begin
              row_px++;
              rec_px++;
            end else if (de_d && !panel_de) begin
              if (row_px == 1280) rec_rows_ok++;
              row_px = 0;
            end
            de_d = panel_de;
          end
        end
      join

      if (rec_px != (1280 * 720) || rec_rows_ok != 720) begin
        $display("[FAIL C3] rec_px=%0d (exp %0d), rec_rows_1280=%0d (exp 720)",
                 rec_px, 1280 * 720, rec_rows_ok);
        err_count++;
      end else begin
        $display("  [PASS C3] Mid-frame mode change & reset recovered cleanly: 921600 px (720 rows).");
      end
    end

    // -------------------------------------------------------------------------
    // C3b: Reset-Free Mid-Frame Mode Change & Recovery (480p -> 720p, no rst_n)
    // -------------------------------------------------------------------------
    reset_dut();
    $display("[TB_AXIS_CORNER] >> C3b: Reset-Free Mid-Frame Mode Change (480p -> 720p)");
    begin : b_c3b
      int rec_px;
      int rec_rows_ok;
      int row_px;
      bit de_d;
      bit tx_done;

      rec_px      = 0;
      rec_rows_ok = 0;
      row_px      = 0;
      de_d        = 1'b0;
      tx_done     = 1'b0;

      // Stream partial 480p frame (20 lines)
      for (int y = 0; y < 20; y++) begin
        for (int x = 0; x < 640; x++) begin
          send_beat({8'hBB, y[7:0], x[7:0]}, (y == 0 && x == 0), (x == 639));
        end
      end

      // Mid-frame mode switch WITHOUT pulsing rst_n
      s_axis_tvalid = 1'b0;
      s_axis_tuser  = 1'b0;
      s_axis_tlast  = 1'b0;
      repeat (20) @(posedge clk);
      res_mode     = RES_720P;
      src_res_mode = RES_720P;
      repeat (4) @(posedge clk);

      // Stream clean 720p frame starting with tuser=1 and verify exact recovery
      fork
        begin
          for (int y = 0; y < 720; y++) begin
            for (int x = 0; x < 1280; x++) begin
              send_beat({8'h88, y[7:0], x[7:0]}, (y == 0 && x == 0), (x == 1279));
            end
          end
          s_axis_tvalid = 1'b0;
          s_axis_tuser  = 1'b0;
          s_axis_tlast  = 1'b0;
          repeat (4000) @(posedge clk);
          tx_done = 1'b1;
        end
        begin
          @(posedge panel_vsync);
          rec_px      = 0;
          rec_rows_ok = 0;
          row_px      = 0;
          de_d        = 1'b0;
          for (int c = 0; c < 1200000 && !tx_done; c++) begin
            @(posedge clk);
            if (panel_de) begin
              row_px++;
              rec_px++;
            end else if (de_d && !panel_de) begin
              if (row_px == 1280) rec_rows_ok++;
              row_px = 0;
            end
            de_d = panel_de;
            if (rec_px == (1280 * 720) && rec_rows_ok == 720) tx_done = 1'b1;
          end
        end
      join

      if (rec_px != (1280 * 720) || rec_rows_ok != 720) begin
        $display("[FAIL C3b] rec_px=%0d (exp %0d), rec_rows_1280=%0d (exp 720)",
                 rec_px, 1280 * 720, rec_rows_ok);
        err_count++;
      end else begin
        $display("  [PASS C3b] Reset-free mid-frame mode change recovered cleanly: 921600 px (720 rows).");
      end
    end

    if (err_count == 0) begin
      $display("================================================================");
      $display("[TB_AXIS_CORNER] ALL C1/C2/C3 CORNER TESTS PASSED (0 errors)!");
      $display("================================================================");
      $finish;
    end else begin
      $fatal(1, "[TB_AXIS_CORNER] FAILED with %0d errors!", err_count);
    end
  end

endmodule : tb_axis_corner
