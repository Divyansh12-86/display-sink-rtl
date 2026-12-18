// tb_scaler_golden.sv -- drives scaler_top with a random frame at the source resolution and
// real line pacing, and dumps input/output pixels (R G B) for check_scaler_golden.py.
//   +SRC=<0|1|2> +DST=<0|1|2>   0=480p (640x480)  1=720p (1280x720)  2=1080p (1920x1080)
//   +SEED=<n>                   random seed (default 1)
// Outputs (cwd): scaler_in.txt, scaler_out.txt   (one "r g b" per pixel, "--" ends a row)
`timescale 1ns/1ps
module tb_scaler_golden;
  import display_pkg::*;
  logic clk = 0, rst_n = 0, enable = 0;
  always #3.333 clk = ~clk;
  logic [7:0] in_r = 0, in_g = 0, in_b = 0;
  logic in_de = 0, in_hs = 0, in_vs = 0;
  logic [7:0] o_r, o_g, o_b; logic o_de, o_hs, o_vs;
  int src_i, dst_i, seed;
  res_mode_e src_res, dst_res;
  scaler_top dut (.clk, .rst_n, .enable, .src_res(src_res), .dst_res(dst_res),
    .in_r, .in_g, .in_b, .in_de, .in_hsync(in_hs), .in_vsync(in_vs),
    .out_r(o_r), .out_g(o_g), .out_b(o_b), .out_de(o_de), .out_hsync(o_hs), .out_vsync(o_vs));
  int fi, fo, olines, src_w, src_h, period; logic od;
  always @(posedge clk) begin
    if (o_de) $fwrite(fo, "%0d %0d %0d\n", o_r, o_g, o_b);
    if (od && !o_de) begin $fwrite(fo, "--\n"); olines++; end
    od <= o_de;
  end
  initial begin
    if (!$value$plusargs("SRC=%d", src_i)) src_i = 0;
    if (!$value$plusargs("DST=%d", dst_i)) dst_i = 2;
    if (!$value$plusargs("SEED=%d", seed)) seed = 1;
    src_res = res_mode_e'(src_i); dst_res = res_mode_e'(dst_i);
    case (src_i)
      0: begin src_w = 640;  src_h = 480;  period = 4800; end   // 800 px x 6 clk
      1: begin src_w = 1280; src_h = 720;  period = 3333; end   // 1650 px x ~2.02 clk
      default: begin src_w = 1920; src_h = 1080; period = 2222; end // 2200 px x ~1.01 clk
    endcase
    fi = $fopen("scaler_in.txt", "w"); fo = $fopen("scaler_out.txt", "w"); olines = 0; od = 0;
    void'($urandom(seed));
    repeat (10) @(posedge clk); rst_n = 1; enable = 1; repeat (5) @(posedge clk);
    in_vs = 1; @(posedge clk); in_vs = 0; repeat (20) @(posedge clk);
    for (int y = 0; y < src_h; y++) begin
      for (int x = 0; x < src_w; x++) begin
        in_de = 1; in_r = $urandom_range(255); in_g = $urandom_range(255); in_b = $urandom_range(255);
        $fwrite(fi, "%0d %0d %0d\n", in_r, in_g, in_b); @(posedge clk);
      end
      in_de = 0; $fwrite(fi, "--\n"); repeat (period - src_w) @(posedge clk);
    end
    repeat (30000) @(posedge clk);
    $display("[TB_SCALER_GOLDEN] src=%0d dst=%0d output lines captured: %0d", src_i, dst_i, olines);
    $fclose(fi); $fclose(fo); $finish;
  end
endmodule
