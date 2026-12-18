// =============================================================================
// File: tb_pattern.sv
// Description: Comprehensive self-checking verification testbench for
//              pattern_generator_live (Color Bars, Ramp, Grid, Motion Target).
// =============================================================================

`timescale 1ns / 1ps

module tb_pattern;
  import display_pkg::*;

  localparam real CLK_PERIOD = 6.666; // 150 MHz

  logic        clk;
  logic        rst_n;
  logic        pixel_en;
  logic [11:0] pixel_x;
  logic [11:0] pixel_y;
  logic        de;
  logic        vsync;
  logic [31:0] frame_count;
  res_mode_e   res_mode;
  pattern_mode_e pat_mode;
  logic [23:0] ext_video_rgb;
  logic [7:0]  pixel_r, pixel_g, pixel_b;

  // Clock Generation
  initial begin
    clk = 0;
    forever #(CLK_PERIOD / 2.0) clk = ~clk;
  end

  // DUT Instantiation
  pattern_generator_live dut (
    .clk           (clk),
    .rst_n         (rst_n),
    .pixel_en      (pixel_en),
    .pixel_x       (pixel_x),
    .pixel_y       (pixel_y),
    .de            (de),
    .vsync         (vsync),
    .frame_count   (frame_count),
    .res_mode      (res_mode),
    .pat_mode      (pat_mode),
    .ext_video_rgb (ext_video_rgb),
    .pixel_r       (pixel_r),
    .pixel_g       (pixel_g),
    .pixel_b       (pixel_b)
  );

  // Unified Error Tracking Infrastructure
  int error_count = 0;
  task automatic check(input bit cond, input string msg);
    if (!cond) begin
      error_count++;
      $error("[CHECK FAILED] %0t ps: %s", $time, msg);
    end
  endtask

  initial begin
    $display("----------------------------------------------------------------");
    $display("[TB_PATTERN] Starting Pattern Generator Verification Suite");
    $display("----------------------------------------------------------------");

    rst_n         = 0;
    pixel_en      = 1;
    pixel_x       = 0;
    pixel_y       = 0;
    de            = 0;
    vsync         = 0;
    frame_count   = 0;
    res_mode      = RES_480P;
    pat_mode      = PAT_COLORBARS;
    ext_video_rgb = 24'h0;

    #(CLK_PERIOD * 10);
    rst_n = 1;
    @(posedge clk);

    // =========================================================================
    // TEST 1: SMPTE 8-Bar Color Bars at 480p (8 bars x 80 px = 640 px)
    // =========================================================================
    $display("[TB_PATTERN] >> Test 1: Verifying SMPTE Color Bars (480p SD)");
    pat_mode = PAT_COLORBARS;
    res_mode = RES_480P;
    de       = 1;
    pixel_y  = 12'd100;

    for (int bar = 0; bar < 8; bar++) begin
      for (int x = 0; x < 80; x++) begin
        pixel_x = 12'(bar * 80 + x);
        @(posedge clk);
        #1;
        // Verify steady bar pixels (allow 1 cycle for initial border transition)
        if (x > 1) begin
          case (bar)
            0: check(pixel_r == 8'hEA && pixel_g == 8'hEA && pixel_b == 8'hEA, "Bar 0 (White) mismatch");
            1: check(pixel_r == 8'hEA && pixel_g == 8'hEA && pixel_b == 8'h00, "Bar 1 (Yellow) mismatch");
            2: check(pixel_r == 8'h00 && pixel_g == 8'hEA && pixel_b == 8'hEA, "Bar 2 (Cyan) mismatch");
            3: check(pixel_r == 8'h00 && pixel_g == 8'hEA && pixel_b == 8'h00, "Bar 3 (Green) mismatch");
            4: check(pixel_r == 8'hEA && pixel_g == 8'h00 && pixel_b == 8'hEA, "Bar 4 (Magenta) mismatch");
            5: check(pixel_r == 8'hEA && pixel_g == 8'h00 && pixel_b == 8'h00, "Bar 5 (Red) mismatch");
            6: check(pixel_r == 8'h00 && pixel_g == 8'h00 && pixel_b == 8'hEA, "Bar 6 (Blue) mismatch");
            7: check(pixel_r == 8'h10 && pixel_g == 8'h10 && pixel_b == 8'h10, "Bar 7 (Black) mismatch");
          endcase
        end
      end
    end
    $display("[TB_PATTERN]    [PASS] 480p Color Bars (8x80px) Verified.");

    // =========================================================================
    // TEST 2: Smooth 0-255 Grayscale Ramp Monotonicity
    // =========================================================================
    $display("[TB_PATTERN] >> Test 2: Verifying Grayscale Ramp Monotonicity");
    pat_mode = PAT_GRAYSCALE;
    res_mode = RES_1080P;
    de       = 1;
    pixel_y  = 12'd100;
    begin : b_ramp
      automatic int prev_val = -1;
      for (int x = 0; x < 1920; x++) begin
        pixel_x = 12'(x);
        @(posedge clk);
        #1;
        if (x > 0) begin
          check(pixel_r == pixel_g && pixel_g == pixel_b, "Grayscale channel imbalance");
          check(int'(pixel_r) >= prev_val, $sformatf("Grayscale inversion at x=%0d: %0d < %0d", x, int'(pixel_r), prev_val));
          prev_val = int'(pixel_r);
        end
      end
      // Final pixel
      @(posedge clk);
      #1;
      check(int'(pixel_r) == 255, $sformatf("Grayscale ramp end: exp 255 got %0d", int'(pixel_r)));
    end
    $display("[TB_PATTERN]    [PASS] 1080p Grayscale Ramp Monotonicity Verified.");

    // =========================================================================
    // TEST 3: Calibration Grid and Corner Red Markers
    // =========================================================================
    $display("[TB_PATTERN] >> Test 3: Verifying Geometry Grid & Corner Markers");
    pat_mode = PAT_GEOMETRY;
    res_mode = RES_720P; // 1280x720
    de       = 1;

    // Corner pixel (5, 5) -> Red (FF0000)
    pixel_x = 12'd5; pixel_y = 12'd5;
    repeat (2) @(posedge clk);
    #1;
    check(pixel_r == 8'hFF && pixel_g == 8'h00 && pixel_b == 8'h00, "Corner marker red mismatch");

    // Grid intersection (32, 32) outside corner -> White Grid (E0E0E0)
    pixel_x = 12'd32; pixel_y = 12'd32;
    repeat (2) @(posedge clk);
    #1;
    check(pixel_r == 8'hE0 && pixel_g == 8'hE0 && pixel_b == 8'hE0, "Grid line white mismatch");

    // Non-grid blueprint background (33, 33) -> Dark blueprint (141420)
    pixel_x = 12'd33; pixel_y = 12'd33;
    repeat (2) @(posedge clk);
    #1;
    check(pixel_r == 8'h14 && pixel_g == 8'h14 && pixel_b == 8'h20, "Blueprint background mismatch");
    $display("[TB_PATTERN]    [PASS] Geometry Calibration Grid & Markers Verified.");

    // =========================================================================
    // TEST 4: Motion Target Animation Physics (Boundary Bounces)
    // =========================================================================
    $display("[TB_PATTERN] >> Test 4: Verifying Animated Target Boundary Bounces");
    pat_mode = PAT_MOTION;
    res_mode = RES_480P; // 640x480

    // Pulse VSync 200 times to drive ball physics across screen boundaries
    for (int frame = 0; frame < 200; frame++) begin
      frame_count = frame_count + 1;
      vsync = 1;
      repeat (5) @(posedge clk);
      vsync = 0;
      repeat (10) @(posedge clk);
    end

    // Verify ball coordinates remain within visible screen boundaries
    check(dut.ball_x >= 12'd32 && dut.ball_x <= (12'd640 - 12'd32), "Ball X out of visible bounds");
    check(dut.ball_y >= 12'd32 && dut.ball_y <= (12'd480 - 12'd32), "Ball Y out of visible bounds");

    // Verify no 12-bit overflow ghost circle at abs_x = 64, abs_y = 0
    pixel_x = (dut.ball_x + 12'd64 < 12'd640) ? (dut.ball_x + 12'd64) : (dut.ball_x - 12'd64);
    pixel_y = dut.ball_y;
    frame_count = 32'd1;
    repeat (2) @(posedge clk);
    #1;
    check(pixel_r == (pixel_x[7:0] + frame_count[7:0]) &&
          pixel_g == (pixel_y[7:0] + (frame_count[7:0] << 1)) &&
          pixel_b == ((pixel_x[7:0] ^ pixel_y[7:0]) + frame_count[7:0]),
          "Ghost circle drawn at abs_x=64, abs_y=0 (inside_ball overflow)");
    $display("[TB_PATTERN]    [PASS] Motion Animation & Boundary Physics Verified (no ghost circle at abs_x=64).");

    // =========================================================================
    // TEST 5: Custom External Video Pixel Feed Passthrough
    // =========================================================================
    $display("[TB_PATTERN] >> Test 5: Verifying External Video Passthrough (Video 1 & 2)");
    pat_mode      = PAT_VIDEO1;
    ext_video_rgb = 24'hA1B2C3;
    de            = 1;
    pixel_x       = 12'd10; pixel_y = 12'd10;
    repeat (2) @(posedge clk);
    #1;
    check(pixel_r == 8'hA1 && pixel_g == 8'hB2 && pixel_b == 8'hC3, "Video 1 passthrough mismatch");

    pat_mode      = PAT_VIDEO2;
    ext_video_rgb = 24'h556677;
    repeat (2) @(posedge clk);
    #1;
    check(pixel_r == 8'h55 && pixel_g == 8'h66 && pixel_b == 8'h77, "Video 2 passthrough mismatch");
    $display("[TB_PATTERN]    [PASS] External Video Ingestion Passthrough Verified.");

    // =========================================================================
    // Regression Completion Check
    // =========================================================================
    $display("----------------------------------------------------------------");
    if (error_count == 0) begin
      $display("[TB_PATTERN] ALL PATTERN GENERATOR CHECKS PASSED SUCCESSFULLY (0 errors)!");
      $display("----------------------------------------------------------------");
      $finish;
    end else begin
      $fatal(1, "[TB_PATTERN] FAILED WITH %0d ERRORS!", error_count);
    end
  end

endmodule : tb_pattern
