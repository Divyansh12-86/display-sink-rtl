// =============================================================================
// File: vertical_scaler.sv
// Description: Streaming vertical line-buffered scaler with bilinear interpolation.
//              Features:
//              - Circular 3-line buffer array supporting streaming read/write
//              - 8-bit Q8 fractional phase vertical blending
//              - Precise height scaling to exact dst_height active scanlines
//              - Saturation clamping to [0, 255]
// =============================================================================

`timescale 1ns / 1ps

module vertical_scaler (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        enable,

  // Input Horizontally-Scaled Stream
  input  logic [7:0]  in_r,
  input  logic [7:0]  in_g,
  input  logic [7:0]  in_b,
  input  logic        in_de,
  input  logic        in_hsync,
  input  logic        in_vsync,

  // Scaling Configuration
  // v_step = round((src_height / dst_height) * 65536)
  input  logic [19:0] v_step,
  input  logic [11:0] src_height,
  input  logic [11:0] dst_height,
  input  logic [11:0] dst_width,

  // Output 2D-Scaled Video Stream
  output logic [7:0]  out_r,
  output logic [7:0]  out_g,
  output logic [7:0]  out_b,
  output logic        out_de,
  output logic        out_hsync,
  output logic        out_vsync,
  output logic        ready_out
);

  /* verilator lint_off UNUSEDSIGNAL */ // in_hsync from horizontal scaler unused in vertical line buffer addressing
  logic _unused_in_hsync;
  assign _unused_in_hsync = in_hsync;
  /* verilator lint_on UNUSEDSIGNAL */

  // ---------------------------------------------------------------------------
  // 1. Circular Line Buffer Array (3 Lines of 2048 pixels)
  // ---------------------------------------------------------------------------
  logic [11:0] wr_x_cnt;
  logic [1:0]  wr_buf_idx;
  logic [11:0] in_line_cnt;
  logic        in_de_d;

  wire [23:0] in_rgb = {in_r, in_g, in_b};

  // Write counter & buffer rotation
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wr_x_cnt    <= 12'd0;
      wr_buf_idx  <= 2'd0;
      in_line_cnt <= 12'd0;
      in_de_d     <= 1'b0;
    end else if (enable) begin
      in_de_d <= in_de;
      if (in_vsync) begin
        wr_buf_idx  <= 2'd0;
        in_line_cnt <= 12'd0;
        wr_x_cnt    <= 12'd0;
      end else if (in_de) begin
        wr_x_cnt <= wr_x_cnt + 12'd1;
      end else begin
        if (in_de_d) begin
          wr_buf_idx  <= (wr_buf_idx == 2'd2) ? 2'd0 : wr_buf_idx + 2'd1;
          in_line_cnt <= in_line_cnt + 12'd1;
        end
        wr_x_cnt <= 12'd0;
      end
    end
  end

  // Read addresses & line selection
  logic [10:0] rd_x_cnt;
  logic [1:0]  rd_buf0_sel;
  logic [1:0]  rd_buf1_sel;
  logic [23:0] lb_rdata [0:2];

  genvar gl;
  generate
    for (gl = 0; gl < 3; gl++) begin : gen_lb
      dp_ram_line_buffer #(
        .DATA_WIDTH (24),
        .MAX_WIDTH  (2048)
      ) u_line_buf (
        .clk     (clk),
        .we_a    (in_de && (wr_buf_idx == 2'(gl))),
        .addr_a  (wr_x_cnt[10:0]),
        .wdata_a (in_rgb),
        .re_b    (state == ST_V_ACTIVE),
        .addr_b  (rd_x_cnt),
        .rdata_b (lb_rdata[gl])
      );
    end
  endgenerate

  // ---------------------------------------------------------------------------
  // 2. Output Generation State Machine
  // ---------------------------------------------------------------------------
  typedef enum logic [1:0] {
    ST_V_IDLE,
    ST_V_ACTIVE,
    ST_V_EOL
  } v_state_e;

  v_state_e   state;
  logic [11:0] out_x_cnt;
  logic [11:0] out_y_cnt;
  logic [27:0] v_phase_acc;
  logic [11:0] cur_src_y;
  logic [7:0]  v_fraction;

  assign cur_src_y  = v_phase_acc[27:16];
  assign v_fraction = v_phase_acc[15:8];

  // Slot of line cur_src_y in the 3-entry ring, tracked incrementally (no % 3 divider):
  // slot_y0 = cur_src_y mod 3. Updated together with v_phase_acc (delta of the integer part is small).
  logic [1:0]  slot_y0;
  logic [27:0] v_phase_next;
  logic [3:0]  src_y_delta;
  logic [3:0]  slot_sum;
  assign v_phase_next = v_phase_acc + {8'd0, v_step};
  assign src_y_delta  = 4'(v_phase_next[27:16] - v_phase_acc[27:16]);   // 0..3 for supported ratios
  assign slot_sum     = {2'b00, slot_y0} + src_y_delta;
  function automatic logic [1:0] wrap3(input logic [3:0] v);            // v in 0..5
    case (v)
      4'd0, 4'd3: wrap3 = 2'd0;
      4'd1, 4'd4: wrap3 = 2'd1;
      default:    wrap3 = 2'd2;
    endcase
  endfunction
  wire [1:0] slot_y0_next1 = (slot_y0 == 2'd2) ? 2'd0 : slot_y0 + 2'd1;

  always_comb begin
    rd_buf0_sel = slot_y0;
    if ((cur_src_y + 12'd1) >= src_height)
      rd_buf1_sel = slot_y0;          // Clamp to bottom row
    else
      rd_buf1_sel = slot_y0_next1;
  end

  assign rd_x_cnt = out_x_cnt[10:0];

  assign ready_out = (in_line_cnt < 12'd2) ||
                     ((in_line_cnt < src_height) ? (in_line_cnt <= (cur_src_y + 12'd1))
                                                 : ((out_y_cnt >= dst_height) && (state == ST_V_IDLE)));

  logic pipe_vld_s1, pipe_vld_s2;
  logic pipe_hsync_s1, pipe_hsync_s2;
  logic pipe_vsync_s1, pipe_vsync_s2;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state       <= ST_V_IDLE;
      out_x_cnt   <= 12'd0;
      out_y_cnt   <= 12'd0;
      v_phase_acc <= 28'd0;
      slot_y0     <= 2'd0;
      pipe_vld_s1 <= 1'b0;
    end else if (enable) begin
      if (in_vsync) begin
        state       <= ST_V_IDLE;
        out_x_cnt   <= 12'd0;
        out_y_cnt   <= 12'd0;
        v_phase_acc <= 28'd0;
        slot_y0     <= 2'd0;
        pipe_vld_s1 <= 1'b0;
      end else begin
        case (state)
          ST_V_IDLE: begin
            pipe_vld_s1 <= 1'b0;
            // Begin when at least 2 lines are buffered, or line capture triggered
            if (out_y_cnt < dst_height &&
                in_line_cnt >= (((cur_src_y + 12'd2) > src_height) ? src_height : (cur_src_y + 12'd2))) begin
              state       <= ST_V_ACTIVE;
              out_x_cnt   <= 12'd0;
              pipe_vld_s1 <= 1'b0;
            end
          end

          ST_V_ACTIVE: begin
            if (out_x_cnt >= dst_width) begin
              state       <= ST_V_EOL;
              pipe_vld_s1 <= 1'b0;
            end else begin
              out_x_cnt   <= out_x_cnt + 12'd1;
              pipe_vld_s1 <= 1'b1;
            end
          end

          ST_V_EOL: begin
            pipe_vld_s1 <= 1'b0;
            out_x_cnt   <= 12'd0;
            v_phase_acc <= v_phase_next;
            slot_y0     <= wrap3(slot_sum);
            out_y_cnt   <= out_y_cnt + 12'd1;
            // Re-check source-line availability in IDLE before starting the next row
            state       <= ST_V_IDLE;
          end

          default: state <= ST_V_IDLE;
        endcase
      end
    end
  end

  // ---------------------------------------------------------------------------
  // 3. Bilinear Interpolation Pipeline
  // ---------------------------------------------------------------------------
  logic [7:0] v_frac_s1;
  logic [1:0] buf0_s1, buf1_s1;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v_frac_s1     <= 8'd0;
      buf0_s1       <= 2'd0;
      buf1_s1       <= 2'd0;
      pipe_hsync_s1 <= 1'b0;
      pipe_vsync_s1 <= 1'b0;
    end else if (enable) begin
      v_frac_s1     <= v_fraction;
      buf0_s1       <= rd_buf0_sel;
      buf1_s1       <= rd_buf1_sel;
      pipe_hsync_s1 <= (state == ST_V_EOL);
      pipe_vsync_s1 <= (state == ST_V_EOL && ((out_y_cnt + 12'd1) >= dst_height));
    end
  end

  // Stage 2: Blending MAC
  logic [17:0] blend_r, blend_g, blend_b;

  wire [23:0] p0 = lb_rdata[buf0_s1];
  wire [23:0] p1 = lb_rdata[buf1_s1];

  wire [8:0] w0 = 9'd256 - {1'b0, v_frac_s1};
  wire [8:0] w1 = {1'b0, v_frac_s1};

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      blend_r       <= 18'd0;
      blend_g       <= 18'd0;
      blend_b       <= 18'd0;
      pipe_vld_s2   <= 1'b0;
      pipe_hsync_s2 <= 1'b0;
      pipe_vsync_s2 <= 1'b0;
    end else if (enable) begin
      pipe_vld_s2   <= pipe_vld_s1;
      pipe_hsync_s2 <= pipe_hsync_s1;
      pipe_vsync_s2 <= pipe_vsync_s1;

      blend_r <= (w0 * {1'b0, p0[23:16]}) + (w1 * {1'b0, p1[23:16]});
      blend_g <= (w0 * {1'b0, p0[15:8]})  + (w1 * {1'b0, p1[15:8]});
      blend_b <= (w0 * {1'b0, p0[7:0]})   + (w1 * {1'b0, p1[7:0]});
    end
  end

  // Stage 3: Rounding and Clamping Output
  function automatic logic [7:0] clamp_round(input logic [17:0] acc);
    logic [17:0] rounded;
    begin
      rounded = (acc + 18'd128) >> 8;
      if (rounded > 18'd255)
        clamp_round = 8'hFF;
      else
        clamp_round = rounded[7:0];
    end
  endfunction

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      out_r     <= 8'd0;
      out_g     <= 8'd0;
      out_b     <= 8'd0;
      out_de    <= 1'b0;
      out_hsync <= 1'b0;
      out_vsync <= 1'b0;
    end else if (enable) begin
      out_de    <= pipe_vld_s2;
      out_hsync <= pipe_hsync_s2;
      out_vsync <= pipe_vsync_s2;

      if (pipe_vld_s2) begin
        out_r <= clamp_round(blend_r);
        out_g <= clamp_round(blend_g);
        out_b <= clamp_round(blend_b);
      end else begin
        out_r <= 8'd0;
        out_g <= 8'd0;
        out_b <= 8'd0;
      end
    end
  end

endmodule : vertical_scaler
