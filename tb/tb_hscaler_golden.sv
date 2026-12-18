// tb_hscaler_golden.sv -- drives horizontal_scaler directly with an arbitrary phase step, so every
// one of the 16 Catmull-Rom phases is exercised (scaler_top's fixed ratios only reach 5 of them).
//   +W=<src width> +DW=<dst width> +STEP=<Q16 step> +SEED=<n>     (one line only)
// Outputs (cwd): hs_in.txt, hs_out.txt   (check with check_hscaler_golden.py <STEP> <DW>)
`timescale 1ns/1ps
module tb_hscaler_golden;
  logic clk = 0, rst_n = 0, enable = 0; always #3.333 clk = ~clk;
  logic [7:0] in_r = 0, in_g = 0, in_b = 0; logic in_de = 0;
  logic [19:0] step; logic [11:0] dstw;
  logic [7:0] o_r, o_g, o_b; logic o_de, o_hs, o_vs;
  horizontal_scaler dut (.clk, .rst_n, .enable, .in_r, .in_g, .in_b, .in_de, .in_hsync(1'b0), .in_vsync(1'b0),
    .phase_step(step), .dst_width(dstw), .out_r(o_r), .out_g(o_g), .out_b(o_b),
    .out_de(o_de), .out_hsync(o_hs), .out_vsync(o_vs));
  int fi, fo, W, DW, S, seed;
  initial begin
    if (!$value$plusargs("W=%d", W)) W = 640;
    if (!$value$plusargs("DW=%d", DW)) DW = 800;
    if (!$value$plusargs("STEP=%d", S)) S = 32768;
    if (!$value$plusargs("SEED=%d", seed)) seed = 1;
    step = S; dstw = DW; void'($urandom(seed));
    fi = $fopen("hs_in.txt", "w"); fo = $fopen("hs_out.txt", "w");
    repeat (10) @(posedge clk); rst_n = 1; enable = 1; repeat (5) @(posedge clk);
    for (int x = 0; x < W; x++) begin
      in_de = 1; in_r = $urandom_range(255); in_g = in_r; in_b = in_r;
      $fwrite(fi, "%0d\n", in_r); @(posedge clk);
    end
    in_de = 0;
    repeat (DW + 60) begin @(posedge clk); if (o_de) $fwrite(fo, "%0d\n", o_r); end
    $fclose(fi); $fclose(fo); $finish;
  end
endmodule
