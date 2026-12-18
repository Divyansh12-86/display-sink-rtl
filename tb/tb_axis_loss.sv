// tb_axis_loss.sv -- lossless-backpressure test for axis_video_rx (pixel loss / duplication / reordering).
//   Each pixel's 24-bit data is its own index, so any lost, repeated or reordered beat is detected.
//   Random tvalid gaps on the source and long downstream_ready stalls (to fill the 32-entry FIFO).
//   +SEED=<n> (default 1)   Run from sim/ with Verilator: --top-module tb_axis_loss
`timescale 1ns/1ps
module tb_axis_loss;
  localparam int W = 40, H = 12, FRAMES = 3, TOTAL = W*H*FRAMES;
  logic clk = 0, rst_n = 0; always #3.333 clk = ~clk;
  logic [23:0] tdata = '0; logic tvalid = 0, tuser = 0, tlast = 0, tready, downstream_ready = 1;
  logic [7:0] pr, pg, pb; logic [11:0] px, py; logic de, hs, vs;
  axis_video_rx dut (.clk, .rst_n, .enable(1'b1), .s_axis_tdata(tdata), .s_axis_tvalid(tvalid),
    .s_axis_tready(tready), .s_axis_tuser(tuser), .s_axis_tlast(tlast), .downstream_ready(downstream_ready),
    .pixel_r(pr), .pixel_g(pg), .pixel_b(pb), .pixel_x(px), .pixel_y(py), .de(de), .hsync(hs), .vsync(vs));

  int errors = 0, seed, accepted = 0, got = 0, full_cycles = 0, tvalid_while_full = 0;
  logic [23:0] captured [0:TOTAL+63];

  // monitors (sample just before the edge's NBA updates)
  always @(posedge clk) if (rst_n) begin
    if (tvalid && tready) accepted++;
    if (dut.fifo_full) begin full_cycles++; if (tready) begin errors++; $error("tready high while FIFO full"); end end
    if (de && got < TOTAL + 64) begin captured[got] = {pr, pg, pb}; got++; end
  end

  // downstream stalls: random bursts, including long ones that fill the FIFO
  int stall_left = 0;
  always @(posedge clk) begin
    if (stall_left > 0) begin downstream_ready <= 0; stall_left--; end
    else begin
      downstream_ready <= ($urandom_range(99) < 60);
      if ($urandom_range(99) < 4) stall_left = 40 + $urandom_range(40);
    end
  end

  task automatic send(input [23:0] d, input u, input l);
    while ($urandom_range(99) >= 75) begin tvalid = 0; @(posedge clk); end     // source gaps
    tvalid = 1; tdata = d; tuser = u; tlast = l;
    @(posedge clk);
    while (!tready) @(posedge clk);       // hold until accepted (AXI-Stream rule)
  endtask


  // watchdog: report where the test is stuck instead of hanging silently
  initial begin
    #(6.666 * 400000);
    $display("[TB_AXIS_LOSS] WATCHDOG: accepted=%0d got=%0d fifo_count=%0d rx_state=%0d tready=%b downstream_ready=%b",
             accepted, got, dut.fifo_count, dut.rx_state, tready, downstream_ready);
    $fatal(1, "[TB_AXIS_LOSS] timeout (stuck)");
  end

  initial begin
    if (!$value$plusargs("SEED=%d", seed)) seed = 1; void'($urandom(seed));
    repeat (8) @(posedge clk); rst_n = 1; repeat (4) @(posedge clk);
    for (int f = 0; f < FRAMES; f++)
      for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++)
          send(24'(f*W*H + y*W + x), (x == 0 && y == 0), (x == W-1));
    tvalid = 0;
    // drain: keep downstream ready until everything is out
    stall_left = 0; repeat (4000) @(posedge clk); downstream_ready = 1; repeat (2000) @(posedge clk);
    // checks
    if (accepted !== TOTAL) begin errors++; $error("accepted beats %0d != sent %0d", accepted, TOTAL); end
    if (got !== TOTAL)      begin errors++; $error("pixels out %0d != pixels in %0d (loss or duplication)", got, TOTAL); end
    for (int i = 0; i < ((got < TOTAL) ? got : TOTAL); i++)
      if (captured[i] !== 24'(i)) begin
        errors++; if (errors < 6) $error("pixel %0d: expected %0d got %0d (lost/duplicated/reordered)", i, i, captured[i]);
      end
    if (dut.accepted_count !== dut.read_count) begin errors++; $error("accepted_count %0d != read_count %0d", dut.accepted_count, dut.read_count); end
    if (full_cycles == 0) begin errors++; $error("test did not fill the FIFO (full_cycles = 0): stimulus too gentle"); end
    $display("[TB_AXIS_LOSS] beats=%0d out=%0d fifo_full_cycles=%0d errors=%0d", accepted, got, full_cycles, errors);
    if (errors == 0) $display("[TB_AXIS_LOSS] ALL TESTS PASSED (0 errors)");
    else $fatal(1, "[TB_AXIS_LOSS] FAILED with %0d errors", errors);
    $finish;
  end
endmodule
