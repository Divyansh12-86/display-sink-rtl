// =============================================================================
// File: display_pkg.sv
// Description: Package defining display resolution modes, refresh rates,
//              timing parameters (CTA-861 / VESA DMT), and common structs.
// =============================================================================

`ifndef DISPLAY_PKG_SV
`define DISPLAY_PKG_SV

`timescale 1ns / 1ps

package display_pkg;

  // ---------------------------------------------------------------------------
  // Enumerations for Mode Selection
  // ---------------------------------------------------------------------------
  typedef enum logic [1:0] {
    RES_480P  = 2'b00,  // 640  x 480
    RES_720P  = 2'b01,  // 1280 x 720
    RES_1080P = 2'b10   // 1920 x 1080
  } res_mode_e;

  typedef enum logic [1:0] {
    RATE_24HZ = 2'b00,
    RATE_30HZ = 2'b01,
    RATE_45HZ = 2'b10,
    RATE_60HZ = 2'b11
  } rate_mode_e;

  typedef enum logic [2:0] {
    PAT_COLORBARS = 3'b000, // Standard SMPTE / EBU Multi-Color Bars
    PAT_GRAYSCALE = 3'b001, // Dynamic 0-255 Horizontal Luminance Ramp
    PAT_GEOMETRY  = 3'b010, // Alignment Grid & Corner Calibration Markers
    PAT_MOTION    = 3'b011, // High-Velocity Animated Target & Smooth Waves
    PAT_VIDEO1    = 3'b100, // Custom External User Video 1 (from media/video1/)
    PAT_VIDEO2    = 3'b101  // Custom External User Video 2 (from media/video2/)
  } pattern_mode_e;

  // ---------------------------------------------------------------------------
  // Timing Parameter Record Struct
  // ---------------------------------------------------------------------------
  typedef struct packed {
    logic [11:0] h_active;
    logic [11:0] h_front;
    logic [11:0] h_sync;
    logic [11:0] h_back;
    logic [11:0] h_total;

    logic [11:0] v_active;
    logic [11:0] v_front;
    logic [11:0] v_sync;
    logic [11:0] v_back;
    logic [11:0] v_total;

    // Fractional clock enable rate step for Fsys = 150.000 MHz
    // Acc[31:0] += rate_step; pixel_en = carry_out
    // rate_step = round((F_pixel / 150_000_000) * 2^32)
    logic [31:0] rate_step;
  } timing_params_t;

  // ---------------------------------------------------------------------------
  // Standard Timing Look-Up Function
  // ---------------------------------------------------------------------------
  function automatic timing_params_t get_timing(input res_mode_e res, input rate_mode_e rate);
    timing_params_t p;
    case (res)
      RES_480P: begin
        p.h_active = 12'd640;
        p.h_front  = 12'd16;
        p.h_sync   = 12'd96;
        p.h_back   = 12'd48;
        p.h_total  = 12'd800;

        p.v_active = 12'd480;
        p.v_front  = 12'd10;
        p.v_sync   = 12'd2;
        p.v_back   = 12'd33;
        p.v_total  = 12'd525;

        // Fsys = 150 MHz: step = round(Hz * H_total * V_total / 150e6 * 2^32)
        case (rate)
          RATE_24HZ: p.rate_step = 32'd288621802;  // 10.080 MHz -> 24.000 Hz exact
          RATE_30HZ: p.rate_step = 32'd360777253;  // 12.600 MHz -> 30.000 Hz exact
          RATE_45HZ: p.rate_step = 32'd541165879;  // 18.900 MHz -> 45.000 Hz exact
          RATE_60HZ: p.rate_step = 32'd721554506;  // 25.200 MHz -> 60.000 Hz exact
          default:   p.rate_step = 32'd721554506;
        endcase
      end

      RES_720P: begin
        p.h_active = 12'd1280;
        p.h_front  = 12'd110;
        p.h_sync   = 12'd40;
        p.h_back   = 12'd220;
        p.h_total  = 12'd1650;

        p.v_active = 12'd720;
        p.v_front  = 12'd5;
        p.v_sync   = 12'd5;
        p.v_back   = 12'd20;
        p.v_total  = 12'd750;

        case (rate)
          RATE_24HZ: p.rate_step = 32'd850403525;   // 29.700 MHz -> 24.000 Hz exact
          RATE_30HZ: p.rate_step = 32'd1063004406;  // 37.125 MHz -> 30.000 Hz exact
          RATE_45HZ: p.rate_step = 32'd1594506609;  // 55.688 MHz -> 45.000 Hz exact
          RATE_60HZ: p.rate_step = 32'd2126008812;  // 74.250 MHz -> 60.000 Hz exact
          default:   p.rate_step = 32'd2126008812;
        endcase
      end

      RES_1080P: begin
        p.h_active = 12'd1920;
        p.h_front  = 12'd88;
        p.h_sync   = 12'd44;
        p.h_back   = 12'd148;
        p.h_total  = 12'd2200;

        p.v_active = 12'd1080;
        p.v_front  = 12'd4;
        p.v_sync   = 12'd5;
        p.v_back   = 12'd36;
        p.v_total  = 12'd1125;

        case (rate)
          RATE_24HZ: p.rate_step = 32'd1700807049;  // 59.400 MHz -> 24.000 Hz exact
          RATE_30HZ: p.rate_step = 32'd2126008812;  // 74.250 MHz -> 30.000 Hz exact
          RATE_45HZ: p.rate_step = 32'd3189013217;  // 111.375 MHz -> 45.000 Hz exact
          RATE_60HZ: p.rate_step = 32'd4252017623;  // 148.500 MHz -> 60.000 Hz exact
          default:   p.rate_step = 32'd4252017623;
        endcase
      end

      default: begin
        // Fallback to 1080p60
        p.h_active = 12'd1920;
        p.h_front  = 12'd88;
        p.h_sync   = 12'd44;
        p.h_back   = 12'd148;
        p.h_total  = 12'd2200;

        p.v_active = 12'd1080;
        p.v_front  = 12'd4;
        p.v_sync   = 12'd5;
        p.v_back   = 12'd36;
        p.v_total  = 12'd1125;
        p.rate_step = 32'd4252017623;
      end
    endcase
    get_timing = p;
  endfunction

endpackage : display_pkg

`endif // DISPLAY_PKG_SV
