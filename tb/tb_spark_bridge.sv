// =============================================================================
// File: tb_spark_bridge.sv
// Description: Verification testbench for spark_apb_bridge connected to
//              display_sink_csr. Emulates SPARK CPU bus cycles and executes
//              the complete firmware configuration and telemetry bringup
//              sequence, verifying APB protocol compliance and register readback.
// =============================================================================

`timescale 1ns / 1ps

module tb_spark_bridge;

  logic        clk;
  logic        rst_n;

  // SPARK CPU Bus
  logic        spark_cs;
  logic        spark_read_en;
  logic        spark_write_en;
  logic [31:0] spark_addr;
  logic [31:0] spark_wdata;
  logic [31:0] spark_rdata;
  logic        spark_stall;
  logic        spark_err;

  // APB3 Interconnect
  logic        psel;
  logic        penable;
  logic        pwrite;
  logic [11:0] paddr;
  logic [31:0] pwdata;
  logic [31:0] prdata;
  logic        pready;
  logic        pslverr;

  // CSR Hardware Status Signals
  logic [11:0] stat_pixel_x;
  logic [11:0] stat_pixel_y;
  logic [31:0] stat_frame_count;
  logic        stat_vsync;
  logic        irq;

  // Instantiate Bridge
  spark_apb_bridge u_bridge (
    .clk           (clk),
    .rst_n         (rst_n),
    .spark_cs      (spark_cs),
    .spark_read_en (spark_read_en),
    .spark_write_en(spark_write_en),
    .spark_addr    (spark_addr),
    .spark_wdata   (spark_wdata),
    .spark_rdata   (spark_rdata),
    .spark_stall   (spark_stall),
    .spark_err     (spark_err),
    .psel          (psel),
    .penable       (penable),
    .pwrite        (pwrite),
    .paddr         (paddr),
    .pwdata        (pwdata),
    .prdata        (prdata),
    .pready        (pready),
    .pslverr       (pslverr)
  );

  // Instantiate CSR
  display_sink_csr u_csr (
    .pclk              (clk),
    .presetn           (rst_n),
    .psel              (psel),
    .penable           (penable),
    .pwrite            (pwrite),
    .paddr             (paddr),
    .pwdata            (pwdata),
    .prdata            (prdata),
    .pready            (pready),
    .pslverr           (pslverr),
    .stat_pixel_x      (stat_pixel_x),
    .stat_pixel_y      (stat_pixel_y),
    .stat_frame_count  (stat_frame_count),
    .stat_vsync        (stat_vsync),
    .cfg_enable        (),
    .cfg_res_mode      (),
    .cfg_src_res_mode  (),
    .cfg_rate_mode     (),
    .cfg_pat_mode      (),
    .cfg_ext_video_sel (),
    .cfg_fast_sim_en   (),
    .cfg_csc_enable    (),
    .cfg_gamma_mode    (),
    .cfg_dither_enable (),
    .irq               (irq)
  );

  // Clock generation: 100 MHz (10ns period)
  initial clk = 1'b0;
  always #5 clk = ~clk;

  int err_count = 0;

  // SPARK CPU Bus Master Tasks
  task automatic spark_bus_write(input [31:0] addr, input [31:0] data);
    @(posedge clk);
    spark_cs       <= 1'b1;
    spark_write_en <= 1'b1;
    spark_read_en  <= 1'b0;
    spark_addr     <= addr;
    spark_wdata    <= data;
    @(posedge clk);
    while (spark_stall) @(posedge clk);
    spark_cs       <= 1'b0;
    spark_write_en <= 1'b0;
    spark_addr     <= 32'd0;
    spark_wdata    <= 32'd0;
  endtask

  task automatic spark_bus_read(input [31:0] addr, output [31:0] data);
    @(posedge clk);
    spark_cs       <= 1'b1;
    spark_read_en  <= 1'b1;
    spark_write_en <= 1'b0;
    spark_addr     <= addr;
    @(posedge clk);
    while (spark_stall) @(posedge clk);
    data = spark_rdata;
    spark_cs       <= 1'b0;
    spark_read_en  <= 1'b0;
    spark_addr     <= 32'd0;
  endtask

  // Assertion: Protocol Phase Check
  always @(posedge clk) begin
    if (rst_n) begin
      // In ACCESS phase, psel and penable must both be asserted
      if (penable) begin
        if (!psel) begin
          $display("[ASSERT FAIL] penable asserted without psel at time %0t", $time);
          err_count++;
        end
      end
    end
  end

  logic [31:0] read_val;

  initial begin
    $display("================================================================");
    $display("[TB_SPARK_BRIDGE] Starting SPARK CPU Bus to APB Bridge Verification");
    $display("================================================================");

    // Initial signals
    rst_n            = 1'b0;
    spark_cs         = 1'b0;
    spark_read_en    = 1'b0;
    spark_write_en   = 1'b0;
    spark_addr       = 32'd0;
    spark_wdata      = 32'd0;
    stat_pixel_x     = 12'd100;
    stat_pixel_y     = 12'd200;
    stat_frame_count = 32'd42;
    stat_vsync       = 1'b0;

    #20;
    rst_n = 1'b1;
    #20;

    // -------------------------------------------------------------------------
    // Test 1: Firmware CTRL Register Setup
    // -------------------------------------------------------------------------
    $display("[TB_SPARK_BRIDGE] >> Test 1: Configure CTRL Register (0x000)");
    // 720p (res=1, src_res=1), 60Hz (rate=3), Colorbars (pat=0), Enable=1
    // (1<<0) | (1<<1) | (3<<3) | (0<<5) | (1<<10) = 1 | 2 | 24 | 1024 = 1051 (0x41B)
    spark_bus_write(32'hF000_0000, 32'h0000_041B);
    spark_bus_read(32'hF000_0000, read_val);

    if (read_val !== 32'h0000_041B) begin
      $display("[FAIL] CTRL readback mismatch: expected 0x0000_041B, got 0x%08X", read_val);
      err_count++;
    end else begin
      $display("  [PASS] CTRL readback verified: 0x%08X", read_val);
    end

    // -------------------------------------------------------------------------
    // Test 2: Firmware COLOR Register Setup
    // -------------------------------------------------------------------------
    $display("[TB_SPARK_BRIDGE] >> Test 2: Configure COLOR Register (0x004)");
    // CSC=1, Gamma 2.2 = 1, Dither = 1 -> (1<<0) | (1<<1) | (1<<3) = 1 | 2 | 8 = 11 (0x0B)
    spark_bus_write(32'hF000_0004, 32'h0000_000B);
    spark_bus_read(32'hF000_0004, read_val);

    if (read_val !== 32'h0000_000B) begin
      $display("[FAIL] COLOR readback mismatch: expected 0x0000_000B, got 0x%08X", read_val);
      err_count++;
    end else begin
      $display("  [PASS] COLOR readback verified: 0x%08X", read_val);
    end

    // -------------------------------------------------------------------------
    // Test 3: Read Hardware STATUS & FRAME_CNT Telemetry
    // -------------------------------------------------------------------------
    $display("[TB_SPARK_BRIDGE] >> Test 3: Read STATUS (0x008) and FRAME_CNT (0x00C)");
    spark_bus_read(32'hF000_0008, read_val);
    if (read_val !== {4'd0, 12'd200, 4'd0, 12'd100}) begin
      $display("[FAIL] STATUS readback mismatch: expected 0x00C80064, got 0x%08X", read_val);
      err_count++;
    end else begin
      $display("  [PASS] STATUS readback verified (X=100, Y=200): 0x%08X", read_val);
    end

    spark_bus_read(32'hF000_000C, read_val);
    if (read_val !== 32'd42) begin
      $display("[FAIL] FRAME_CNT readback mismatch: expected 42, got %0d", read_val);
      err_count++;
    end else begin
      $display("  [PASS] FRAME_CNT readback verified: %0d", read_val);
    end

    // -------------------------------------------------------------------------
    // Test 4: VSync Interrupt Enable & W1C Clear Verification
    // -------------------------------------------------------------------------
    $display("[TB_SPARK_BRIDGE] >> Test 4: IRQ Enable (0x010) & IRQ Status W1C (0x014)");
    // Clear any pending IRQ flags
    spark_bus_write(32'hF000_0014, 32'h0000_0003);

    // Enable VSync interrupt
    spark_bus_write(32'hF000_0010, 32'h0000_0001);

    // Trigger VSync edge in hardware
    @(posedge clk);
    stat_vsync <= 1'b1;
    @(posedge clk);
    stat_vsync <= 1'b0;
    @(posedge clk);

    // Verify IRQ line asserted
    if (!irq) begin
      $display("[FAIL] IRQ line failed to assert upon VSync edge!");
      err_count++;
    end else begin
      $display("  [PASS] IRQ line asserted upon hardware VSync");
    end

    // Read IRQ_STAT
    spark_bus_read(32'hF000_0014, read_val);
    if ((read_val & 32'h1) !== 32'h1) begin
      $display("[FAIL] IRQ_STAT bit 0 not set: got 0x%08X", read_val);
      err_count++;
    end else begin
      $display("  [PASS] IRQ_STAT bit 0 verified asserted: 0x%08X", read_val);
    end

    // Test write-0 does NOT clear IRQ
    spark_bus_write(32'hF000_0014, 32'h0000_0000);
    spark_bus_read(32'hF000_0014, read_val);
    if ((read_val & 32'h1) !== 32'h1) begin
      $display("[FAIL] Write-0 cleared IRQ bit (W1C violation)!");
      err_count++;
    end else begin
      $display("  [PASS] Write-0 properly protected IRQ_STAT flag");
    end

    // Test write-1 clears VSync IRQ
    spark_bus_write(32'hF000_0014, 32'h0000_0001);
    spark_bus_read(32'hF000_0014, read_val);
    if ((read_val & 32'h1) !== 32'h0) begin
      $display("[FAIL] W1C write-1 failed to clear IRQ bit: got 0x%08X", read_val);
      err_count++;
    end else begin
      $display("  [PASS] W1C write-1 successfully cleared IRQ flag");
    end

    if (irq !== 1'b0) begin
      $display("[FAIL] IRQ line failed to deassert after W1C clear!");
      err_count++;
    end else begin
      $display("  [PASS] IRQ line deasserted to low");
    end

    // -------------------------------------------------------------------------
    // Test 5: Undefined Register Access (0xF000_0018) & Error Propagation
    // -------------------------------------------------------------------------
    $display("[TB_SPARK_BRIDGE] >> Test 5: Undefined Register Access (0xF000_0018)");
    spark_bus_read(32'hF000_0018, read_val);
    if (spark_err !== 1'b1 || read_val !== 32'hDEAD_BEEF) begin
      $display("[FAIL] Undefined register error mismatch: spark_err=%0b rdata=0x%08X (expected err=1, rdata=0xDEAD_BEEF)",
               spark_err, read_val);
      err_count++;
    end else begin
      $display("  [PASS] Undefined register 0xF000_0018 flagged spark_err=1 with rdata=0x%08X", read_val);
    end

    // Verify subsequent valid read clears spark_err
    spark_bus_read(32'hF000_0000, read_val);
    if (spark_err !== 1'b0) begin
      $display("[FAIL] Valid register read retained spark_err=1!");
      err_count++;
    end else begin
      $display("  [PASS] Valid register read cleared spark_err=0");
    end

    // -------------------------------------------------------------------------
    // Test 6: Non-Matching Address Must NOT Start APB Transfer (0x0000_0000)
    // -------------------------------------------------------------------------
    $display("[TB_SPARK_BRIDGE] >> Test 6: Non-Matching Address Rejection (0x0000_0000, 0xE000_0000)");
    @(posedge clk);
    spark_cs       <= 1'b1;
    spark_read_en  <= 1'b1;
    spark_write_en <= 1'b0;
    spark_addr     <= 32'h0000_0000;
    #1;
    if (psel !== 1'b0 || spark_stall !== 1'b0) begin
      $display("[FAIL] Boot-ROM alias 0x0000_0000 triggered APB transfer (psel=%0b, stall=%0b)!", psel, spark_stall);
      err_count++;
    end
    @(posedge clk);
    #1;
    if (psel !== 1'b0 || penable !== 1'b0 || spark_stall !== 1'b0) begin
      $display("[FAIL] Boot-ROM alias 0x0000_0000 remained active on APB (psel=%0b, penable=%0b)!", psel, penable);
      err_count++;
    end else begin
      $display("  [PASS] 0x0000_0000 ignored (psel=0, spark_stall=0)");
    end

    spark_addr <= 32'hE000_0000;
    @(posedge clk);
    #1;
    if (psel !== 1'b0 || spark_stall !== 1'b0) begin
      $display("[FAIL] Unmapped aperture 0xE000_0000 triggered APB transfer!");
      err_count++;
    end else begin
      $display("  [PASS] 0xE000_0000 ignored (psel=0, spark_stall=0)");
    end
    spark_cs      <= 1'b0;
    spark_read_en <= 1'b0;
    spark_addr    <= 32'd0;
    @(posedge clk);

    // -------------------------------------------------------------------------
    // Summary
    // -------------------------------------------------------------------------
    if (err_count == 0) begin
      $display("================================================================");
      $display("[TB_SPARK_BRIDGE] ALL SPARK BRIDGE PROTOCOL & CSR TESTS PASSED!");
      $display("================================================================");
      $finish;
    end else begin
      $display("[TB_SPARK_BRIDGE] FAILED with %0d errors!", err_count);
      $fatal(1);
    end
  end

endmodule
