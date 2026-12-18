// =============================================================================
// File: polyphase_coeff_rom.sv
// Description: Polyphase FIR filter coefficient ROM for 2D spatial scaling.
//              Provides 16 sub-pixel phases with 4-tap Catmull-Rom spline
//              weights. Coefficients are signed 10-bit Q8 fixed-point values.
//              For all phases: coeff_0 + coeff_1 + coeff_2 + coeff_3 = 256
//              (exact unity gain).
// =============================================================================

`timescale 1ns / 1ps

module polyphase_coeff_rom (
  input  logic        [3:0] phase,     // Sub-pixel fractional phase (0 to 15)
  output logic signed [9:0] coeff_0,   // Signed Q8 weight for tap 0 (x-1)
  output logic signed [9:0] coeff_1,   // Signed Q8 weight for tap 1 (x0)
  output logic signed [9:0] coeff_2,   // Signed Q8 weight for tap 2 (x1)
  output logic signed [9:0] coeff_3    // Signed Q8 weight for tap 3 (x2)
);

  always_comb begin
    case (phase)
      4'd0:  begin coeff_0 = 10'sd0;   coeff_1 = 10'sd256; coeff_2 = 10'sd0;   coeff_3 = 10'sd0;   end
      4'd1:  begin coeff_0 = -10'sd7;  coeff_1 = 10'sd254; coeff_2 = 10'sd10;  coeff_3 = -10'sd1;  end
      4'd2:  begin coeff_0 = -10'sd12; coeff_1 = 10'sd247; coeff_2 = 10'sd23;  coeff_3 = -10'sd2;  end
      4'd3:  begin coeff_0 = -10'sd16; coeff_1 = 10'sd236; coeff_2 = 10'sd39;  coeff_3 = -10'sd3;  end
      4'd4:  begin coeff_0 = -10'sd18; coeff_1 = 10'sd222; coeff_2 = 10'sd58;  coeff_3 = -10'sd6;  end
      4'd5:  begin coeff_0 = -10'sd19; coeff_1 = 10'sd205; coeff_2 = 10'sd78;  coeff_3 = -10'sd8;  end
      4'd6:  begin coeff_0 = -10'sd19; coeff_1 = 10'sd186; coeff_2 = 10'sd100; coeff_3 = -10'sd11; end
      4'd7:  begin coeff_0 = -10'sd18; coeff_1 = 10'sd166; coeff_2 = 10'sd122; coeff_3 = -10'sd14; end
      4'd8:  begin coeff_0 = -10'sd16; coeff_1 = 10'sd144; coeff_2 = 10'sd144; coeff_3 = -10'sd16; end
      4'd9:  begin coeff_0 = -10'sd14; coeff_1 = 10'sd122; coeff_2 = 10'sd166; coeff_3 = -10'sd18; end
      4'd10: begin coeff_0 = -10'sd11; coeff_1 = 10'sd100; coeff_2 = 10'sd186; coeff_3 = -10'sd19; end
      4'd11: begin coeff_0 = -10'sd8;  coeff_1 = 10'sd78;  coeff_2 = 10'sd205; coeff_3 = -10'sd19; end
      4'd12: begin coeff_0 = -10'sd6;  coeff_1 = 10'sd58;  coeff_2 = 10'sd222; coeff_3 = -10'sd18; end
      4'd13: begin coeff_0 = -10'sd3;  coeff_1 = 10'sd39;  coeff_2 = 10'sd236; coeff_3 = -10'sd16; end
      4'd14: begin coeff_0 = -10'sd2;  coeff_1 = 10'sd23;  coeff_2 = 10'sd247; coeff_3 = -10'sd12; end
      4'd15: begin coeff_0 = -10'sd1;  coeff_1 = 10'sd10;  coeff_2 = 10'sd254; coeff_3 = -10'sd7;  end
      default: begin coeff_0 = 10'sd0; coeff_1 = 10'sd256; coeff_2 = 10'sd0;   coeff_3 = 10'sd0;   end
    endcase
  end

endmodule : polyphase_coeff_rom
