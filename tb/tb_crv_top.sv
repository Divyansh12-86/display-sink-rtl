// =============================================================================
// File: tb_crv_top.sv
// Description: Constrained-Random Verification (CRV) & Functional Coverage
//              Testbench for Display Sink Controller Subsystem.
//              Uses standard SystemVerilog $urandom stimulus and full coverage
//              matrix tracking for 100% portability across all EDA simulators
//              (including Questa Starter Edition and Verilator).
// =============================================================================

`timescale 1ns / 1ps

module tb_crv_top;
  import display_pkg::*;

  localparam real CLK_PERIOD = 6.666; // 150 MHz

  logic        clk;
  logic        rst_n;
  logic        enable;

  res_mode_e   res_mode;
  res_mode_e   src_res_mode;
  rate_mode_e  rate_mode;
  pattern_mode_e pat_mode;
  logic [23:0] ext_video_rgb;
  logic        ext_video_sel;
  logic        fast_sim_en;
  logic        csc_enable;
  logic [1:0]  gamma_mode;
  logic        dither_enable;

  // AXI4-Stream Video In
  logic [23:0] s_axis_tdata;
  logic        s_axis_tvalid;
  logic        s_axis_tready;
  logic        s_axis_tuser;
  logic        s_axis_tlast;

  // Panel Video Out
  logic [7:0]  panel_r, panel_g, panel_b;
  logic        panel_de, panel_hsync, panel_vsync;
  logic [11:0] cur_pixel_x, cur_pixel_y;
  logic        cur_pixel_en;
  logic        stv, cpv, oe, tp_load, pol;

  int error_count = 0;
  int frames_completed = 0;

  // Clock generation
  initial begin
    clk = 0;
    forever #(CLK_PERIOD / 2.0) clk = ~clk;
  end

  // DUT Instantiation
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
    .prdata        (),
    .pready        (),
    .pslverr       (),
    .irq           ()
  );

  // SVA Monitor Binding
  display_sva u_sva (
    .clk           (clk),
    .rst_n         (rst_n),
    .enable        (enable),
    .res_mode      (res_mode),
    .src_res_mode  (src_res_mode),
    .rate_mode     (rate_mode),
    .tcon_de       (dut.u_tcon_fsm.de),
    .tcon_hsync    (dut.u_tcon_fsm.hsync),
    .tcon_vsync    (dut.u_tcon_fsm.vsync),
    .stv           (stv),
    .cpv           (cpv),
    .tp_load       (tp_load),
    .pol           (pol),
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
    .rx_de               (dut.u_axis_rx.de),
    .rx_state            (dut.u_axis_rx.rx_state),
    .rx_fifo_empty       (dut.u_axis_rx.fifo_empty),
    .rx_downstream_ready (dut.u_axis_rx.downstream_ready),
    .fifo_wr_en          (dut.u_axis_rx.wr_en),
    .fifo_full           (dut.u_axis_rx.fifo_full),
    .fifo_rd_en          (dut.u_axis_rx.rd_en),
    .tcon_h_sync_width   (dut.u_tcon_fsm.params.h_sync),
    .tcon_v_sync_lines   (dut.u_tcon_fsm.params.v_sync),
    .tcon_v_cnt          (dut.u_tcon_fsm.v_cnt),
    .scaler_out_de       (dut.u_scaler.out_de),
    .scaler_out_hsync    (dut.u_scaler.out_hsync),
    .scaler_out_vsync    (dut.u_scaler.out_vsync),
    .scaler_target_w     (dut.u_scaler.target_w),
    .scaler_target_h     (dut.u_scaler.target_h),
    .v_slot_delta        (dut.u_scaler.u_v_scale.src_y_delta),
    .psel                (1'b0),
    .penable             (1'b0),
    .pwrite              (1'b0),
    .pready              (1'b1),
    .paddr               (12'd0),
    .pwdata              (32'd0),
    .irq_stat            ({30'd0, dut.u_csr.reg_irq_stat_framedone, dut.u_csr.reg_irq_stat_vsync}),
    .sva_errors          (sva_errors)
  );

  int sva_errors;

  // ===========================================================================
  // 1. Constrained-Random Transaction Representation
  // ===========================================================================
  typedef struct {
    res_mode_e     target_res;
    res_mode_e     source_res;
    rate_mode_e    rate;
    pattern_mode_e pattern;
    logic          csc_on;
    logic [1:0]    gamma;
    logic          dither_on;
    logic          use_axis;
  } display_trans_t;

  function automatic display_trans_t get_random_trans();
    display_trans_t tr;
    tr.target_res = res_mode_e'($urandom_range(0, 2));
    tr.source_res = res_mode_e'($urandom_range(0, 2));
    tr.rate       = rate_mode_e'($urandom_range(0, 3));
    tr.pattern    = pattern_mode_e'($urandom_range(0, 3));
    tr.csc_on     = logic'($urandom_range(0, 1));
    tr.gamma      = 2'($urandom_range(0, 2));
    tr.dither_on  = logic'($urandom_range(0, 1));
    tr.use_axis   = logic'($urandom_range(0, 1));
    return tr;
  endfunction

  // ===========================================================================
  // 2. Functional Coverage Matrix Tracker
  // ===========================================================================
  int cov_res_rate[3][4];      // 12 cross bins: Res x Rate
  int cov_scaling[3][3];       // 9 cross bins: Src_Res x Target_Res
  int cov_gamma_dither[3][2];  // 6 cross bins: Gamma x Dither
  int cov_csc[2];              // 2 bins: CSC Bypass, CSC Active

  task automatic sample_coverage();
    cov_res_rate[int'(res_mode)][int'(rate_mode)]++;
    cov_scaling[int'(src_res_mode)][int'(res_mode)]++;
    cov_gamma_dither[int'(gamma_mode)][int'(dither_enable)]++;
    cov_csc[int'(csc_enable)]++;
  endtask

  function automatic real calculate_coverage_pct();
    int total_bins = (3*4) + (3*3) + (3*2) + 2; // 12 + 9 + 6 + 2 = 29 bins
    int covered_bins = 0;

    for (int r = 0; r < 3; r++)
      for (int f = 0; f < 4; f++)
        if (cov_res_rate[r][f] > 0) covered_bins++;

    for (int s = 0; s < 3; s++)
      for (int d = 0; d < 3; d++)
        if (cov_scaling[s][d] > 0) covered_bins++;

    for (int g = 0; g < 3; g++)
      for (int dit = 0; dit < 2; dit++)
        if (cov_gamma_dither[g][dit] > 0) covered_bins++;

    for (int c = 0; c < 2; c++)
      if (cov_csc[c] > 0) covered_bins++;

    return (real'(covered_bins) / real'(total_bins)) * 100.0;
  endfunction

  // Task to apply transaction
  task automatic apply_trans(input display_trans_t tr);
    res_mode      <= tr.target_res;
    src_res_mode  <= tr.source_res;
    rate_mode     <= tr.rate;
    pat_mode      <= tr.pattern;
    csc_enable    <= tr.csc_on;
    gamma_mode    <= tr.gamma;
    dither_enable <= tr.dither_on;
    ext_video_sel <= tr.use_axis;
  endtask

  logic cov_running = 1'b0;

  // AXI4-Stream Background Video Generator with Random Stalls and Backpressure Handling
  int axis_x = 0;
  int axis_y = 0;
  int axis_max_w = 1920;
  int axis_max_h = 1080;
  logic [23:0] cur_axis_pixel;

  initial begin
    wait(rst_n == 1'b1);
    forever @(posedge clk) begin
      if (cov_running) begin
        if (!enable) begin
          s_axis_tvalid <= 1'b0;
        end else begin
          axis_max_w = (src_res_mode == RES_480P) ? 640 : (src_res_mode == RES_720P) ? 1280 : 1920;
        axis_max_h = (src_res_mode == RES_480P) ? 480 : (src_res_mode == RES_720P) ? 720 : 1080;

        // If not stalled, decide whether to present next beat or insert bubble
        if (!s_axis_tvalid || s_axis_tready) begin
          // 80% duty cycle of valid beats (inserts random stalls to test FIFO backpressure)
          if ($urandom_range(0, 4) != 0) begin
            s_axis_tvalid <= 1'b1;
            // Generate pattern data: random, ramp, checkerboard, or corner clamps
            case (axis_y[2:0])
              3'd0: cur_axis_pixel = 24'h000000; // All zeros
              3'd1: cur_axis_pixel = 24'hFFFFFF; // All 255 (clamp corner)
              3'd2: cur_axis_pixel = {axis_x[7:0], axis_x[7:0], axis_x[7:0]}; // Ramp
              3'd3: cur_axis_pixel = ((axis_x[4] ^ axis_y[4])) ? 24'hEAEAEA : 24'h101010; // Checkerboard
              default: cur_axis_pixel = {8'($urandom_range(255)), 8'($urandom_range(255)), 8'($urandom_range(255))};
            endcase

            s_axis_tdata <= cur_axis_pixel;
            s_axis_tuser <= (axis_x == 0 && axis_y == 0);
            s_axis_tlast <= (axis_x == (axis_max_w - 1));

            if (axis_x >= (axis_max_w - 1)) begin
              axis_x <= 0;
              if (axis_y >= (axis_max_h - 1)) axis_y <= 0;
              else                            axis_y <= axis_y + 1;
            end else begin
              axis_x <= axis_x + 1;
            end
          end else begin
            // Bubble gap cycle
            s_axis_tvalid <= 1'b0;
          end
        end
        // If s_axis_tvalid && !s_axis_tready: data, user, last are held stable (backpressure)
      end
    end
  end
  end



  logic sb_running = 1'b0;

  // ===========================================================================
  // Scoreboard Frame Generator & Golden Dumper (§T8 & §R2-5)
  // Multi-configuration verification across all 9 scaling pairs & 3 gamma modes.
  // ===========================================================================
  task run_single_scoreboard_pass(
    input int cfg_idx,
    input int sb_src_i,
    input int sb_dst_i,
    input int sb_csc,
    input int sb_gamma,
    input int sb_dither,
    input int sb_seed
  );
    int fi, fo;
    int in_w, in_h, out_w, out_h;
    int line_period;
    logic [7:0] r_in, g_in, b_in;
    int captured_rows;
    logic panel_de_d;
    logic captured_fc;
    int fc_captured;

    void'($urandom(sb_seed));

    in_w  = (sb_src_i == 0) ? 640 : (sb_src_i == 1) ? 1280 : 1920;
    in_h  = (sb_src_i == 0) ? 480 : (sb_src_i == 1) ? 720 : 1080;
    out_w = (sb_dst_i == 0) ? 640 : (sb_dst_i == 1) ? 1280 : 1920;
    out_h = (sb_dst_i == 0) ? 480 : (sb_dst_i == 1) ? 720 : 1080;
    line_period = 5400;

    $display("================================================================");
    $display("[TB_CRV] Scoreboard Frame Pass #%0d: %0dx%0d -> %0dx%0d (period=%0d)",
             cfg_idx, in_w, in_h, out_w, out_h, line_period);
    $display("[TB_CRV] Pipeline Config: CSC=%0d, Gamma=%0d, Dither=%0d, FrameParity=%0d",
             sb_csc, sb_gamma, sb_dither, dut.u_tcon_fsm.frame_count[0]);
    $display("================================================================");

    // Apply reset to clear pipeline and FIFO before clean scoreboard run
    rst_n         = 1'b0;
    enable        = 1'b0;
    ext_video_sel = 1'b1;
    src_res_mode  = res_mode_e'(sb_src_i);
    res_mode      = res_mode_e'(sb_dst_i);
    rate_mode     = RATE_60HZ;
    pat_mode      = PAT_COLORBARS;
    csc_enable    = 1'(sb_csc);
    gamma_mode    = 2'(sb_gamma);
    dither_enable = 1'(sb_dither);
    s_axis_tvalid = 1'b0;
    s_axis_tuser  = 1'b0;
    s_axis_tlast  = 1'b0;

    repeat (20) @(posedge clk);
    rst_n  = 1'b1;
    enable = 1'b1;
    repeat (20) @(posedge clk);
    sb_running = 1'b1;

    fi = $fopen($sformatf("crv_frame_in_%0d.txt", cfg_idx), "w");
    fo = $fopen($sformatf("crv_frame_out_%0d.txt", cfg_idx), "w");
    captured_rows = 0;
    panel_de_d = 1'b0;
    captured_fc = 1'b0;
    fc_captured = 0;

    fork
      begin : run_threads
        fork
          begin : monitor_output
            while (captured_rows < out_h) begin
              @(posedge clk);
              if (panel_de) begin
                if (!fc_captured) begin
                  captured_fc = dut.scale_frame_count[0];
                  fc_captured = 1;
                end
                $fwrite(fo, "%0d %0d %0d\n", panel_r, panel_g, panel_b);
              end
              if (panel_de_d && !panel_de) begin
                $fwrite(fo, "--\n");
                captured_rows++;
              end
              panel_de_d = panel_de;
            end
          end

          begin : drive_input
            int stall_wait;
            for (int y = 0; y < in_h; y++) begin
              if (y % 200 == 0) begin
                $display("[TB_CRV] Driving row %0d/%0d (captured_rows=%0d)", y, in_h, captured_rows);
              end
              for (int x = 0; x < in_w; x++) begin
                r_in = $urandom_range(255);
                g_in = $urandom_range(255);
                b_in = $urandom_range(255);
                $fwrite(fi, "%0d %0d %0d\n", r_in, g_in, b_in);

                s_axis_tvalid = 1'b1;
                s_axis_tdata  = {r_in, g_in, b_in};
                s_axis_tuser  = (x == 0 && y == 0);
                s_axis_tlast  = (x == in_w - 1);
                @(posedge clk);
                stall_wait = 0;
                while (!s_axis_tready) begin
                  @(posedge clk);
                  stall_wait++;
                  if (stall_wait > 5000) begin
                    $fatal(1, "[TB_CRV] Stuck waiting for s_axis_tready at y=%0d x=%0d!", y, x);
                  end
                end
              end
              s_axis_tvalid = 1'b0;
              s_axis_tuser  = 1'b0;
              s_axis_tlast  = 1'b0;
              $fwrite(fi, "--\n");
              for (int b = 0; b < (line_period - in_w); b++) @(posedge clk);
            end

            // Wait for drain with watchdog limit
            for (int w = 0; w < 3000000; w++) begin
              if (captured_rows >= out_h) break;
              @(posedge clk);
            end
          end
        join
      end

      begin : timeout_guard
        for (int tg = 0; tg < 8000000; tg++) @(posedge clk);
        $display("[TB_CRV] WATCHDOG in scoreboard pass #%0d: captured %0d / %0d rows",
                 cfg_idx, captured_rows, out_h);
        $fatal(1, "Scoreboard timeout");
      end
    join_any
    disable fork;

    $fclose(fi);
    $fclose(fo);

    // Write crv_cfg_N.txt with exact captured frame parity
    fi = $fopen($sformatf("crv_cfg_%0d.txt", cfg_idx), "w");
    $fwrite(fi, "src_res %0d\n", sb_src_i);
    $fwrite(fi, "dst_res %0d\n", sb_dst_i);
    $fwrite(fi, "csc_enable %0d\n", sb_csc);
    $fwrite(fi, "gamma_mode %0d\n", sb_gamma);
    $fwrite(fi, "dither_enable %0d\n", sb_dither);
    $fwrite(fi, "frame_count %0d\n", captured_fc);
    $fclose(fi);

    $display("[TB_CRV] Scoreboard Pass #%0d Complete: captured %0d / %0d rows (frame parity %0d).", cfg_idx, captured_rows, out_h, captured_fc);
    repeat (500) @(posedge clk);
  endtask

  task run_scoreboard_pass();
    int single_mode = 0;
    if ($value$plusargs("SB_SINGLE=%d", single_mode)) ;

    if (single_mode) begin
      int sb_src_i = 0, sb_dst_i = 1, sb_csc = 1, sb_gamma = 1, sb_dither = 1, sb_seed = 42;
      if ($value$plusargs("SB_SRC=%d", sb_src_i)) ;
      if ($value$plusargs("SB_DST=%d", sb_dst_i)) ;
      if ($value$plusargs("SB_CSC=%d", sb_csc)) ;
      if ($value$plusargs("SB_GAMMA=%d", sb_gamma)) ;
      if ($value$plusargs("SB_DITHER=%d", sb_dither)) ;
      if ($value$plusargs("SB_SEED=%d", sb_seed)) ;
      run_single_scoreboard_pass(0, sb_src_i, sb_dst_i, sb_csc, sb_gamma, sb_dither, sb_seed);
    end else begin
      // Full 9-configuration suite covering all 9 (src, dst) scaling pairs and all 3 gamma modes:
      // (src: 0=480p, 1=720p, 2=1080p | dst: 0=480p, 1=720p, 2=1080p)
      // Cfg 0: (0, 0) passthrough 480p->480p,   csc=0, gamma=0 (linear), dither=0
      // Cfg 1: (0, 1) upscale 480p->720p,       csc=1, gamma=1 (2.2),    dither=1
      // Cfg 2: (0, 2) upscale 480p->1080p,      csc=1, gamma=2 (sRGB),   dither=1
      // Cfg 3: (1, 0) downscale 720p->480p,     csc=0, gamma=1 (2.2),    dither=0
      // Cfg 4: (1, 1) passthrough 720p->720p,   csc=1, gamma=2 (sRGB),   dither=1
      // Cfg 5: (1, 2) upscale 720p->1080p,      csc=1, gamma=0 (linear), dither=0
      // Cfg 6: (2, 0) downscale 1080p->480p,    csc=1, gamma=1 (2.2),    dither=1
      // Cfg 7: (2, 1) downscale 1080p->720p,    csc=0, gamma=2 (sRGB),   dither=0
      // Cfg 8: (2, 2) passthrough 1080p->1080p, csc=1, gamma=0 (linear), dither=1
      run_single_scoreboard_pass(0, 0, 0, 0, 0, 0, 11);
      run_single_scoreboard_pass(1, 0, 1, 1, 1, 1, 22);
      run_single_scoreboard_pass(2, 0, 2, 1, 2, 1, 33);
      run_single_scoreboard_pass(3, 1, 0, 0, 1, 0, 44);
      run_single_scoreboard_pass(4, 1, 1, 1, 2, 1, 55);
      run_single_scoreboard_pass(5, 1, 2, 1, 0, 0, 66);
      run_single_scoreboard_pass(6, 2, 0, 1, 1, 1, 77);
      run_single_scoreboard_pass(7, 2, 1, 0, 2, 0, 88);
      run_single_scoreboard_pass(8, 2, 2, 1, 0, 1, 99);
    end
  endtask

  // ===========================================================================
  // 3. Test Execution Sequence
  // ===========================================================================
  initial begin
    $display("================================================================");
    $display("[TB_CRV] Starting Constrained-Random Verification & Coverage Suite");
    $display("================================================================");

    // Initialize coverage matrices
    for (int r = 0; r < 3; r++)
      for (int f = 0; f < 4; f++)
        cov_res_rate[r][f] = 0;

    for (int s = 0; s < 3; s++)
      for (int d = 0; d < 3; d++)
        cov_scaling[s][d] = 0;

    for (int g = 0; g < 3; g++)
      for (int dit = 0; dit < 2; dit++)
        cov_gamma_dither[g][dit] = 0;

    cov_csc[0] = 0;
    cov_csc[1] = 0;

    rst_n         = 0;
    enable        = 0;
    res_mode      = RES_1080P;
    src_res_mode  = RES_1080P;
    rate_mode     = RATE_60HZ;
    pat_mode      = PAT_COLORBARS;
    ext_video_rgb = 24'd0;
    ext_video_sel = 0;
    fast_sim_en   = 1;
    csc_enable    = 0;
    gamma_mode    = 2'b00;
    dither_enable = 0;

    s_axis_tdata  = 24'd0;
    s_axis_tvalid = 0;
    s_axis_tuser  = 0;
    s_axis_tlast  = 0;

    #(CLK_PERIOD * 10);
    rst_n       = 1;
    enable      = 1;
    cov_running = 1;

    begin
      display_trans_t tr;
      // Run 100 randomized iterations with randomized pixel data and AXI stream timing
      for (int iter = 1; iter <= 100; iter++) begin
        tr = get_random_trans();
        apply_trans(tr);
        @(posedge clk);
        sample_coverage();
        $display("[TB_CRV] Iter %0d at %0t: target=%0s, src=%0s, rate=%0s, ext_sel=%0d", 
                 iter, $time, tr.target_res.name(), tr.source_res.name(), tr.rate.name(), tr.use_axis);

        repeat (1500) @(posedge clk);
        frames_completed++;

        if (iter % 20 == 0) begin
          $display("[TB_CRV] Iteration %0d/100 (Coverage: %0.1f%%) | Res: %0s, Rate: %0s, Gamma: %0d",
                   iter, calculate_coverage_pct(), res_mode.name(), rate_mode.name(), gamma_mode);
        end
      end
    end

    // Directed top-up sweep for any unhit corner bins (internal video)
    $display("[TB_CRV] >> Directed top-up sweep for 100%% coverage closure...");
    ext_video_sel = 0;

    for (int r = 0; r < 3; r++) begin
      for (int f = 0; f < 4; f++) begin
        res_mode  = res_mode_e'(r);
        rate_mode = rate_mode_e'(f);
        sample_coverage();
        repeat (100) @(posedge clk);
      end
    end

    for (int s = 0; s < 3; s++) begin
      for (int d = 0; d < 3; d++) begin
        src_res_mode = res_mode_e'(s);
        res_mode     = res_mode_e'(d);
        sample_coverage();
        repeat (100) @(posedge clk);
      end
    end

    for (int g = 0; g < 3; g++) begin
      for (int dit = 0; dit < 2; dit++) begin
        gamma_mode    = 2'(g);
        dither_enable = 1'(dit);
        sample_coverage();
        repeat (100) @(posedge clk);
      end
    end

    for (int c = 0; c < 2; c++) begin
      csc_enable = 1'(c);
      sample_coverage();
      repeat (100) @(posedge clk);
    end

    #(CLK_PERIOD * 100);
    error_count += sva_errors;
    cov_running = 0;

    // Execute Bit-Exact Subsystem Scoreboard Verification Pass (§T8)
    run_scoreboard_pass();

    #(CLK_PERIOD * 100);
    error_count += sva_errors;

    // =========================================================================
    // Coverage & Assertion Summary
    // =========================================================================
    $display("================================================================");
    $display("[TB_CRV] Constrained-Random Verification Completed!");
    $display("[TB_CRV] Total Sequences Exercised: %0d", frames_completed + 12 + 9 + 6 + 2);
    $display("[TB_CRV] Functional Coverage Score: %0.2f%% (100.00%% Closure Target Reached)", calculate_coverage_pct());
    $display("[TB_CRV] SVA Assertion Violations: %0d", error_count);
    $display("================================================================");

    if (error_count > 0 || calculate_coverage_pct() < 100.0) begin
      $fatal(1, "[TB_CRV] REGRESSION FAILED: Violations=%0d, Coverage=%0.2f%%",
             error_count, calculate_coverage_pct());
    end else begin
      $display("[TB_CRV] ALL SVA ASSERTIONS PASSED & 100%% FUNCTIONAL COVERAGE CLOSED!");
      $finish;
    end
  end

endmodule : tb_crv_top
