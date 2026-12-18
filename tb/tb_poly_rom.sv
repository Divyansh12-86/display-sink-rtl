// =============================================================================
// File: tb_poly_rom.sv
// Description: Direct exhaustive unit test for polyphase_coeff_rom.
//              Sweeps all 16 fractional sub-pixel phases, verifies exact
//              Catmull-Rom signed Q8 coefficients, and checks strict unity gain
//              sum (sum == 256).
// =============================================================================

`timescale 1ns / 1ps

module tb_poly_rom;

  logic [3:0] phase;
  logic signed [9:0] coeff_0;
  logic signed [9:0] coeff_1;
  logic signed [9:0] coeff_2;
  logic signed [9:0] coeff_3;

  polyphase_coeff_rom dut (
    .phase   (phase),
    .coeff_0 (coeff_0),
    .coeff_1 (coeff_1),
    .coeff_2 (coeff_2),
    .coeff_3 (coeff_3)
  );

  int err_count = 0;
  int sum;

  // Expected 16-phase Catmull-Rom coefficients
  localparam int signed EXP_C0[0:15] = '{
     0,  -7, -12, -16, -18, -19, -19, -18, -16, -14, -11,  -8,  -6,  -3,  -2,  -1
  };
  localparam int signed EXP_C1[0:15] = '{
   256, 254, 247, 236, 222, 205, 186, 166, 144, 122, 100,  78,  58,  39,  23,  10
  };
  localparam int signed EXP_C2[0:15] = '{
     0,  10,  23,  39,  58,  78, 100, 122, 144, 166, 186, 205, 222, 236, 247, 254
  };
  localparam int signed EXP_C3[0:15] = '{
     0,  -1,  -2,  -3,  -6,  -8, -11, -14, -16, -18, -19, -19, -18, -16, -12,  -7
  };

  initial begin
    $display("================================================================");
    $display("[TB_POLY_ROM] Starting Direct Catmull-Rom FIR Table Verification");
    $display("================================================================");

    for (int p = 0; p < 16; p++) begin
      phase = p[3:0];
      #1;
      sum = int'(coeff_0) + int'(coeff_1) + int'(coeff_2) + int'(coeff_3);

      if (sum !== 256) begin
        $display("[FAIL] Phase %0d: Unity gain violated! Sum = %0d (expected 256)", p, sum);
        err_count++;
      end

      if (coeff_0 !== 10'(EXP_C0[p]) ||
          coeff_1 !== 10'(EXP_C1[p]) ||
          coeff_2 !== 10'(EXP_C2[p]) ||
          coeff_3 !== 10'(EXP_C3[p])) begin
        $display("[FAIL] Phase %0d mismatch: got {%0d, %0d, %0d, %0d}, expected {%0d, %0d, %0d, %0d}",
                 p, coeff_0, coeff_1, coeff_2, coeff_3,
                 EXP_C0[p], EXP_C1[p], EXP_C2[p], EXP_C3[p]);
        err_count++;
      end else begin
        $display("  Phase %2d: [%4d, %4d, %4d, %4d] -> sum = %0d [OK]",
                 p, coeff_0, coeff_1, coeff_2, coeff_3, sum);
      end
    end

    if (err_count == 0) begin
      $display("================================================================");
      $display("[TB_POLY_ROM] ALL 16 PHASES VERIFIED: EXACT UNITY GAIN & VALUES!");
      $display("================================================================");
      $finish;
    end else begin
      $display("[TB_POLY_ROM] FAILED with %0d errors!", err_count);
      $fatal(1);
    end
  end

endmodule
