// tb_color_golden.sv -- drives random pixels into color_top (CSC + gamma, dither off) or into
// dither_frc standalone, and dumps input/output for check_color_golden.py.
//   +MODE=0  color_top:  +CSC=<0|1> +GAMMA=<0|1|2>      (dither disabled)
//   +MODE=1  dither_frc: random pixel values, random pixel_x/y LSBs, random frame_count
//   +N=<count>  +SEED=<n>
// Outputs (cwd): color_in.txt, color_out.txt
`timescale 1ns/1ps
module tb_color_golden;
  logic clk = 0, rst_n = 0, enable = 0; always #3.333 clk = ~clk;
  int mode, csc, gamma, nsamp, seed;
  logic csc_enable; logic [1:0] gamma_mode;
  logic [7:0] c0=0, c1=0, c2=0; logic [11:0] px=0, py=0; logic [31:0] fc=0; logic de=0, dither_on=0;
  logic [9:0] d10_c0=0, d10_c1=0, d10_c2=0;
  logic [7:0] ctr, ctg, ctb; logic ctde, cths, ctvs;
  logic [7:0] dr, dg, db; logic dde, dhs, dvs;
  color_top u_ct (.clk, .rst_n, .enable, .csc_enable, .gamma_mode, .dither_enable(1'b0), .frame_count(32'd0),
    .in_c0(c0), .in_c1(c1), .in_c2(c2), .pixel_x(12'd0), .pixel_y(12'd0), .in_de(de), .in_hsync(1'b0), .in_vsync(1'b0),
    .out_r(ctr), .out_g(ctg), .out_b(ctb), .out_de(ctde), .out_hsync(cths), .out_vsync(ctvs));
  dither_frc u_dt (.clk, .rst_n, .enable, .dither_enable(1'b1), .frame_count(fc), .in_r(d10_c0), .in_g(d10_c1), .in_b(d10_c2),
    .pixel_x(px), .pixel_y(py), .in_de(de), .in_hsync(1'b0), .in_vsync(1'b0),
    .out_r(dr), .out_g(dg), .out_b(db), .out_de(dde), .out_hsync(dhs), .out_vsync(dvs));
  int fi, fo;
  always @(posedge clk) begin
    if (mode == 0 && ctde) $fwrite(fo, "%0d %0d %0d\n", ctr, ctg, ctb);
    if (mode == 1 && dde)  $fwrite(fo, "%0d %0d %0d\n", dr, dg, db);
  end
  initial begin
    if (!$value$plusargs("MODE=%d", mode)) mode = 0;
    if (!$value$plusargs("CSC=%d", csc)) csc = 0;
    if (!$value$plusargs("GAMMA=%d", gamma)) gamma = 0;
    if (!$value$plusargs("N=%d", nsamp)) nsamp = 200000;
    if (!$value$plusargs("SEED=%d", seed)) seed = 1;
    csc_enable = csc[0]; gamma_mode = gamma[1:0];
    fi = $fopen("color_in.txt", "w"); fo = $fopen("color_out.txt", "w"); void'($urandom(seed));
    repeat (10) @(posedge clk); rst_n = 1; enable = 1; repeat (3) @(posedge clk);
    for (int i = 0; i < nsamp; i++) begin
      de = 1;
      px = $urandom; py = $urandom; fc = $urandom;
      if (mode == 0) begin
        if (i < 256) begin c0 = 8'(i); c1 = 8'(i); c2 = 8'(i); end
        else begin c0 = 8'($urandom_range(255)); c1 = 8'($urandom_range(255)); c2 = 8'($urandom_range(255)); end
        $fwrite(fi, "%0d %0d %0d\n", c0, c1, c2);
      end else begin
        if (i < 1024) begin d10_c0 = 10'(i); d10_c1 = 10'(i); d10_c2 = 10'(i); end
        else begin d10_c0 = 10'($urandom_range(1023)); d10_c1 = 10'($urandom_range(1023)); d10_c2 = 10'($urandom_range(1023)); end
        $fwrite(fi, "%0d %0d %0d %0d %0d %0d\n", d10_c0, d10_c1, d10_c2, px[0], py[0], fc[0]);
      end
      @(posedge clk);
    end
    de = 0; repeat (20) @(posedge clk);
    $fclose(fi); $fclose(fo); $finish;
  end
endmodule
