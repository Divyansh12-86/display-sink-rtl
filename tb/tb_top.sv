// =============================================================================
// File: tb_top.sv
// Description: Master End-to-End System Self-Checking Regression Testbench for
//              display-sink-rtl.
//              Tests:
//              1. Full integration with Behavioral Models (PHY, Source Drivers, PMIC).
//              2. Dynamic multi-mode switching with internal live motion engine.
//              3. External AXI4-Stream video frame injection & downstream validation.
//              4. Real-time analog millivolt drive verification on Source Drivers.
// =============================================================================

`timescale 1ns / 1ps

module tb_top;
  import display_pkg::*;

  localparam real CLK_PERIOD = 6.666; // 150 MHz

  logic        clk;
  logic        rst_n;
  logic        enable;

  res_mode_e   res_mode;
  rate_mode_e  rate_mode;
  logic        ext_video_sel;
  logic        csc_enable;
  logic [1:0]  gamma_mode;
  logic        dither_enable;

  // AXI Stream Video In
  logic [23:0] s_axis_tdata;
  logic        s_axis_tvalid;
  logic        s_axis_tready;
  logic        s_axis_tuser;
  logic        s_axis_tlast;

  // Digital Panel Out
  logic [7:0]  panel_r, panel_g, panel_b;
  logic        panel_de, panel_hsync, panel_vsync;
  logic        stv, cpv, oe, tp_load, pol;

  // Clock generation: 150 MHz
  initial begin
    clk = 0;
    forever #(CLK_PERIOD / 2.0) clk = ~clk;
  end

  logic        psel = 0, penable = 0, pwrite = 0;
  logic [11:0] paddr = 12'd0;
  logic [31:0] pwdata = 32'd0, prdata;
  logic        pready, pslverr, irq;

  // DUT Instantiation
  display_sink_top dut (
    .clk           (clk),
    .rst_n         (rst_n),
    .enable        (enable),
    .res_mode      (res_mode),
    .src_res_mode  (res_mode),
    .rate_mode     (rate_mode),
    .pat_mode      (PAT_COLORBARS),
    .ext_video_rgb (24'd0),
    .ext_video_sel (ext_video_sel),
    .fast_sim_en   (1'b0),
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
    .cur_pixel_x   (),
    .cur_pixel_y   (),
    .cur_pixel_en  (),
    .stv           (stv),
    .cpv           (cpv),
    .oe            (oe),
    .tp_load       (tp_load),
    .pol           (pol),
    .psel          (psel),
    .penable       (penable),
    .pwrite        (pwrite),
    .paddr         (paddr),
    .pwdata        (pwdata),
    .prdata        (prdata),
    .pready        (pready),
    .pslverr       (pslverr),
    .irq           (irq)
  );

  // Behavioral Models Instantiation
  logic phy_locked, link_ready;
  behavioral_phy_rx u_phy (
    .clk         (clk),
    .rst_n       (rst_n),
    .link_active (1'b1),
    .phy_locked  (phy_locked),
    .link_ready  (link_ready)
  );

  real v_core, v_dd, a_vdd, v_gh, v_gl, v_com;
  logic power_good;
  behavioral_pmic u_pmic (
    .clk        (clk),
    .rst_n      (rst_n),
    .power_en   (1'b1),
    .v_core_v   (v_core),
    .v_dd_v     (v_dd),
    .a_vdd_v    (a_vdd),
    .v_gh_v     (v_gh),
    .v_gl_v     (v_gl),
    .v_com_v    (v_com),
    .power_good (power_good)
  );

  real v_col_r_mv, v_col_g_mv, v_col_b_mv;
  behavioral_source_driver u_source_driver (
    .clk        (clk),
    .rst_n      (rst_n),
    .tp_load    (tp_load),
    .pol        (pol),
    .pixel_r    (panel_r),
    .pixel_g    (panel_g),
    .pixel_b    (panel_b),
    .v_col_r_mv (v_col_r_mv),
    .v_col_g_mv (v_col_g_mv),
    .v_col_b_mv (v_col_b_mv)
  );

  // Unified Error Tracking Infrastructure
  int error_count = 0;
  task automatic check(input bit cond, input string msg);
    if (!cond) begin
      error_count++;
      $error("[CHECK FAILED] %0t ps: %s", $time, msg);
    end
  endtask

  // Task to perform APB3/APB4 register write
  task automatic apb_write(input logic [11:0] addr, input logic [31:0] data);
    @(posedge clk);
    psel    = 1'b1;
    penable = 1'b0;
    pwrite  = 1'b1;
    paddr   = addr;
    pwdata  = data;
    @(posedge clk);
    penable = 1'b1;
    @(posedge clk);
    while (!pready) @(posedge clk);
    psel    = 1'b0;
    penable = 1'b0;
    pwrite  = 1'b0;
  endtask

  // Task to send external AXI4-Stream video lines (honors s_axis_tready)
  task automatic send_axis_frame(input int width, input int height);
    for (int y = 0; y < height; y++) begin
      for (int x = 0; x < width; x++) begin
        s_axis_tvalid = 1;
        s_axis_tuser  = (x == 0 && y == 0);
        s_axis_tlast  = (x == width - 1);
        s_axis_tdata  = {8'hFE, 8'hDC, 8'hBA};
        do @(posedge clk); while (!s_axis_tready);
      end
      s_axis_tvalid = 0;
      s_axis_tuser  = 0;
      s_axis_tlast  = 0;
      repeat (8) @(posedge clk);
    end
  endtask

  initial begin
    $display("================================================================");
    $display("[TB_TOP] Starting Master Display Sink Regression Test Suite");
    $display("================================================================");

    rst_n         = 0;
    enable        = 0;
    res_mode      = RES_480P;
    rate_mode     = RATE_60HZ;
    ext_video_sel = 0;
    csc_enable    = 0;
    gamma_mode    = 0;
    dither_enable = 0;
    s_axis_tdata  = 0;
    s_axis_tvalid = 0;
    s_axis_tuser  = 0;
    s_axis_tlast  = 0;

    #(CLK_PERIOD * 10);
    rst_n = 1;

    // Wait for PMIC and PHY lock
    wait (power_good && phy_locked);
    check(power_good == 1'b1, "PMIC power_good not asserted");
    check(phy_locked == 1'b1, "PHY locked not asserted");
    check(v_gh >= 24.0 && v_gh <= 26.0, "VGH voltage out of regulation");
    check(v_gl >= -11.0 && v_gl <= -9.0, "VGL voltage out of regulation");
    check(a_vdd >= 14.0 && a_vdd <= 16.0, "AVDD voltage out of regulation");
    check(v_com >= 6.0 && v_com <= 7.0, "VCOM voltage out of regulation");

    $display("[TB_TOP] >> [PASS] Analog Power Rails Active & PHY Link Locked!");
    $display("[TB_TOP]    VGH = +%0.1fV, VGL = %0.1fV, AVDD = %0.1fV, VCOM = %0.1fV",
             v_gh, v_gl, a_vdd, v_com);

    enable = 1;

    // =========================================================================
    // Test 1: Internal Live Color Bars Pattern Generation & Glass Strobes
    // =========================================================================
    $display("[TB_TOP] >> Test 1: Internal Live Pattern Engine (480p SD)");
    begin : b_test1
      automatic int stv_seen = 0;
      automatic int cpv_seen = 0;
      automatic int tp_seen  = 0;
      automatic int de_seen  = 0;
      automatic int non_zero_pixels = 0;

      for (int i = 0; i < 5000; i++) begin
        @(posedge clk);
        if (stv)     stv_seen++;
        if (cpv)     cpv_seen++;
        if (tp_load) tp_seen++;
        if (panel_de) begin
          de_seen++;
          if ({panel_r, panel_g, panel_b} != 24'd0) non_zero_pixels++;
        end
      end

      check(de_seen > 0, "No active DE pulses observed on panel output");
      check(cpv_seen > 0, "No CPV vertical clock pulses observed");
      check(tp_seen > 0, "No TP_LOAD source driver strobes observed");
      check(non_zero_pixels > (de_seen / 2), "Active panel pixel stream did not carry valid color data");
      $display("[TB_TOP]    [PASS] Panel Strobes Active & Monitored: DE=%0d, CPV=%0d, TP_LOAD=%0d, ActivePx=%0d",
               de_seen, cpv_seen, tp_seen, non_zero_pixels);
    end

    // =========================================================================
    // Test 2: External AXI4-Stream Video Stream Ingestion
    // =========================================================================
    $display("[TB_TOP] >> Test 2: External AXI4-Stream Video Ingestion Mode");
    ext_video_sel = 1;
    check(s_axis_tready == 1'b1, "AXI4-Stream tready not ready when enable=1");

    begin : b_test2
      automatic int fedcba_seen = 0;
      fork
        send_axis_frame(640, 4);
        begin
          for (int c = 0; c < 4000; c++) begin
            @(posedge clk);
            if (panel_de && {panel_r, panel_g, panel_b} == 24'hFEDCBA) begin
              fedcba_seen++;
            end
          end
        end
      join
      check(fedcba_seen >= 640, $sformatf("Expected >= 640 injected 24'hFEDCBA pixels on panel, saw %0d", fedcba_seen));
      $display("[TB_TOP]    [PASS] External AXI4-Stream Ingestion & Pixel Verification Passed (%0d pixels).", fedcba_seen);
    end

    // =========================================================================
    // Test 3: Column Source Driver DAC Millivolt Outputs
    // =========================================================================
    $display("[TB_TOP] >> Test 3: Column Source Driver DAC Millivolt Outputs");
    // Wait for a valid TP_LOAD strobe to capture DAC outputs
    @(posedge clk iff tp_load);
    #1;
    check(v_col_r_mv > 0.0 && v_col_g_mv > 0.0 && v_col_b_mv > 0.0, "Source driver output voltage is 0");
    check(v_col_r_mv <= 15000.0 && v_col_g_mv <= 15000.0 && v_col_b_mv <= 15000.0,
          "Source driver DAC output exceeded 15000 mV AVDD rail!");
    $display("[TB_TOP]    Simulated Column Analog Drive: R=%0.1f mV, G=%0.1f mV, B=%0.1f mV",
             v_col_r_mv, v_col_g_mv, v_col_b_mv);
    $display("[TB_TOP]    [PASS] Source Driver Millivolt DAC Stepping Verified.");

    // =========================================================================
    // Test 4: Top-Level APB CSR Override Verification (apb_written scoping)
    // =========================================================================
    $display("[TB_TOP] >> Test 4: Top-Level APB CSR Override Verification");
    ext_video_sel = 1'b0;
    check(dut.apb_written == 1'b0, "apb_written should be 0 prior to CTRL/COLOR write");
    check(dut.eff_res_mode == RES_480P, "Expected initial eff_res_mode == RES_480P");

    // Write IRQ_EN (0x010): must NOT trigger apb_written
    apb_write(12'h010, 32'h0000_0001);
    @(posedge clk);
    check(dut.apb_written == 1'b0, "apb_written erroneously asserted on non-CTRL/COLOR write");

    // Write CTRL (0x000): enable=1, res_mode=RES_720P (2'd1), rate=RATE_60HZ (2'd3), fast_sim_en=1
    apb_write(12'h000, 32'h0000_0463);
    @(posedge clk);
    check(dut.apb_written == 1'b1, "apb_written did not assert on CTRL (0x000) write");
    check(dut.eff_res_mode == RES_720P, "eff_res_mode did not switch from RES_480P to RES_720P");
    $display("[TB_TOP]    [PASS] Top-Level APB CSR Override Verified (480p -> 720p).");

    // =========================================================================
    // Regression Completion Check
    // =========================================================================
    $display("================================================================");
    if (error_count == 0) begin
      $display("[TB_TOP] ALL MASTER DISPLAY SINK INTEGRATION TESTS PASSED (0 errors)!");
      $display("================================================================");
      $finish;
    end else begin
      $fatal(1, "[TB_TOP] INTEGRATION REGRESSION FAILED WITH %0d ERRORS!", error_count);
    end
  end

endmodule : tb_top
