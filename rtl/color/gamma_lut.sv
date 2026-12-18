// =============================================================================
// File: gamma_lut.sv
// Description: 1D Gamma Look-Up Table (LUT) Engine.
//              Applies standard transfer curves to linearize perceived color:
//                Mode 0: Linear Passthrough (Bypass)
//                Mode 1: Gamma 2.2 Standard Calibration Curve
//                Mode 2: sRGB Curve with low-intensity linear tail
//              Synchronous pipelined lookup across Red, Green, and Blue channels.
// =============================================================================

`timescale 1ns / 1ps

module gamma_lut (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        enable,
  input  logic [1:0]  gamma_mode,   // 0=Bypass, 1=Gamma 2.2, 2=sRGB

  // Input Stream
  input  logic [7:0]  in_r,
  input  logic [7:0]  in_g,
  input  logic [7:0]  in_b,
  input  logic        in_de,
  input  logic        in_hsync,
  input  logic        in_vsync,

  // Output Stream (10-bit internal color pipeline)
  output logic [9:0]  out_r,
  output logic [9:0]  out_g,
  output logic [9:0]  out_b,
  output logic        out_de,
  output logic        out_hsync,
  output logic        out_vsync
);

  // Exact 256-entry Gamma 2.2 and sRGB ROM lookup tables
  `include "gamma_rom_data.vh"

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      out_r     <= 10'd0;
      out_g     <= 10'd0;
      out_b     <= 10'd0;
      out_de    <= 1'b0;
      out_hsync <= 1'b0;
      out_vsync <= 1'b0;
    end else if (enable) begin
      out_de    <= in_de;
      out_hsync <= in_hsync;
      out_vsync <= in_vsync;

      case (gamma_mode)
        2'b01: begin
          // Exact Gamma 2.2
          out_r <= lut_gamma22(in_r);
          out_g <= lut_gamma22(in_g);
          out_b <= lut_gamma22(in_b);
        end

        2'b10: begin
          // Exact IEC 61966-2-1 sRGB
          out_r <= lut_srgb(in_r);
          out_g <= lut_srgb(in_g);
          out_b <= lut_srgb(in_b);
        end

        default: begin
          // Linear bypass (scale 8-bit to 10-bit)
          out_r <= {in_r, 2'b00};
          out_g <= {in_g, 2'b00};
          out_b <= {in_b, 2'b00};
        end
      endcase
    end
  end

endmodule : gamma_lut
