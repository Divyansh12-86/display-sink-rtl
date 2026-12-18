// tb_dither_align.sv -- checks that dither_frc sees the coordinates of the pixel it is dithering.
//   Drives color_top (csc off, gamma 2.2, dither ON) with random pixels AND random pixel_x/pixel_y low bits
//   per pixel, so any misalignment between data latency and the coordinate pipeline changes the result.
//   +FC=<frame_count> (default 0)  +N=<count>  +SEED=<n>
//   Outputs (cwd): da_in.txt ("r g b x y" per pixel), da_out.txt ("r g b")  -> check_dither_align.py <FC>
`timescale 1ns/1ps
module tb_dither_align;
  logic clk = 0, rst_n = 0, enable = 0; always #3.333 clk = ~clk;
  logic [7:0] c0 = 0, c1 = 0, c2 = 0; logic [11:0] px = 0, py = 0; logic [31:0] fc; logic de = 0;
  logic [7:0] orr, og, ob; logic ode, ohs, ovs;
  color_top dut (.clk, .rst_n, .enable, .csc_enable(1'b0), .gamma_mode(2'd1), .dither_enable(1'b1), .frame_count(fc),
    .in_c0(c0), .in_c1(c1), .in_c2(c2), .pixel_x(px), .pixel_y(py), .in_de(de), .in_hsync(1'b0), .in_vsync(1'b0),
    .out_r(orr), .out_g(og), .out_b(ob), .out_de(ode), .out_hsync(ohs), .out_vsync(ovs));
  int fi, fo, n, seed, fcv;
  always @(posedge clk) if (ode) $fwrite(fo, "%0d %0d %0d\n", orr, og, ob);
  initial begin
    if (!$value$plusargs("FC=%d", fcv)) fcv = 0;
    if (!$value$plusargs("N=%d", n)) n = 100000;
    if (!$value$plusargs("SEED=%d", seed)) seed = 1;
    fc = fcv; void'($urandom(seed));
    fi = $fopen("da_in.txt", "w"); fo = $fopen("da_out.txt", "w");
    repeat (8) @(posedge clk); rst_n = 1; enable = 1; repeat (3) @(posedge clk);
    for (int i = 0; i < n; i++) begin
      de = 1; c0 = $urandom_range(255); c1 = $urandom_range(255); c2 = $urandom_range(255);
      px = $urandom; py = $urandom;
      $fwrite(fi, "%0d %0d %0d %0d %0d\n", c0, c1, c2, px[0], py[0]);
      @(posedge clk);
    end
    de = 0; repeat (20) @(posedge clk); $fclose(fi); $fclose(fo); $finish;
  end
endmodule
