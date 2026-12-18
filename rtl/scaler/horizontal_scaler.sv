// =============================================================================
// File: horizontal_scaler.sv
// Description: Streaming horizontal polyphase interpolator with 4-tap
//              Catmull-Rom cubic spline FIR filtering.
//              Features:
//              - Ping-pong line buffering to support continuous line streaming
//              - 4-bank memory architecture for single-cycle 4-tap parallel access
//              - 16-phase signed 10-bit Q8 Catmull-Rom spline coefficients
//              - Saturation clamping to [0, 255]
//              - Self-tracking source width and destination width
// =============================================================================

`timescale 1ns / 1ps

module horizontal_scaler (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        enable,

  // Input Pixel Stream
  input  logic [7:0]  in_r,
  input  logic [7:0]  in_g,
  input  logic [7:0]  in_b,
  input  logic        in_de,
  input  logic        in_hsync,
  input  logic        in_vsync,

  // Target Resolution / Step Configuration
  // phase_step = round((src_width / dst_width) * 65536)
  input  logic [19:0] phase_step,
  input  logic [11:0] dst_width,

  // Output Horizontally-Scaled Stream
  output logic [7:0]  out_r,
  output logic [7:0]  out_g,
  output logic [7:0]  out_b,
  output logic        out_de,
  output logic        out_hsync,
  output logic        out_vsync,
  output logic        ready_out
);

  // ---------------------------------------------------------------------------
  // 1. Dual Ping-Pong 4-Bank Memory Architecture
  //    Ping = Buffer 0, Pong = Buffer 1
  //    Each buffer has 4 sub-banks of 512 entries (total 2048 pixels)
  // ---------------------------------------------------------------------------
  logic [11:0] in_x_cnt;
  logic [11:0] src_width_reg;
  logic        wr_buf_sel;
  logic        in_de_d;

  wire [23:0] in_rgb = {in_r, in_g, in_b};

  // Track incoming line width and toggle ping-pong buffer
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      in_x_cnt      <= 12'd0;
      src_width_reg <= 12'd1920;
      wr_buf_sel    <= 1'b0;
      in_de_d       <= 1'b0;
    end else if (enable) begin
      if (in_vsync) begin
        in_x_cnt   <= 12'd0;
        wr_buf_sel <= 1'b0;
        in_de_d    <= 1'b0;
      end else begin
        in_de_d <= in_de;
        if (in_de) begin
          in_x_cnt <= in_x_cnt + 12'd1;
        end else begin
          if (in_de_d) begin
            src_width_reg <= (in_x_cnt > 12'd0) ? in_x_cnt : 12'd1920;
            wr_buf_sel    <= ~wr_buf_sel;
          end
          in_x_cnt <= 12'd0;
        end
      end
    end
  end

  // Read State Machine & Addressing
  typedef enum logic [1:0] {
    ST_IDLE,
    ST_RUN,
    ST_FLUSH
  } h_state_e;

  h_state_e state;
  logic        rd_buf_sel;
  logic [11:0] out_x_cnt;
  logic [27:0] phase_acc;

  logic [11:0] cur_x;
  logic [1:0]  rem;
  logic [3:0]  sub_phase;

  assign cur_x     = phase_acc[27:16];
  assign rem       = cur_x[1:0];
  assign sub_phase = phase_acc[15:12];

  // Bank read addresses (per bank b in 0..3)
  logic [8:0] rd_addr [0:3];
  always_comb begin
    for (int b = 0; b < 4; b = b + 1) begin
      if (b[1:0] == rem) begin
        // Tap 1 (x)
        rd_addr[b] = cur_x[10:2];
      end else if (b[1:0] == ((rem + 2'd1) & 2'd3)) begin
        // Tap 2 (x + 1)
        rd_addr[b] = 9'((cur_x + 12'd1) >> 2);
      end else if (b[1:0] == ((rem + 2'd2) & 2'd3)) begin
        // Tap 3 (x + 2)
        rd_addr[b] = 9'((cur_x + 12'd2) >> 2);
      end else begin
        // Tap 0 (x - 1)
        rd_addr[b] = (cur_x > 12'd0) ? 9'((cur_x - 12'd1) >> 2) : 9'd0;
      end
    end
  end

  // Bank Write Enables & Write Addresses
  logic [8:0] wr_addr;
  assign wr_addr = in_x_cnt[10:2];

  logic [23:0] rdata_ping [0:3];
  logic [23:0] rdata_pong [0:3];

  genvar gb;
  generate
    for (gb = 0; gb < 4; gb++) begin : gen_banks
      // Ping sub-bank
      dp_ram_line_buffer #(
        .DATA_WIDTH (24),
        .MAX_WIDTH  (512)
      ) u_bank_ping (
        .clk     (clk),
        .we_a    (in_de && (!wr_buf_sel) && (in_x_cnt[1:0] == 2'(gb))),
        .addr_a  (wr_addr),
        .wdata_a (in_rgb),
        .re_b    (state == ST_RUN),
        .addr_b  (rd_addr[gb]),
        .rdata_b (rdata_ping[gb])
      );

      // Pong sub-bank
      dp_ram_line_buffer #(
        .DATA_WIDTH (24),
        .MAX_WIDTH  (512)
      ) u_bank_pong (
        .clk     (clk),
        .we_a    (in_de && wr_buf_sel && (in_x_cnt[1:0] == 2'(gb))),
        .addr_a  (wr_addr),
        .wdata_a (in_rgb),
        .re_b    (state == ST_RUN),
        .addr_b  (rd_addr[gb]),
        .rdata_b (rdata_pong[gb])
      );
    end
  endgenerate

  // ---------------------------------------------------------------------------
  // 2. ROM Coefficients Lookup
  // ---------------------------------------------------------------------------
  logic signed [9:0] coeff_0_raw, coeff_1_raw, coeff_2_raw, coeff_3_raw;
  polyphase_coeff_rom u_coeff_rom (
    .phase   (sub_phase),
    .coeff_0 (coeff_0_raw),
    .coeff_1 (coeff_1_raw),
    .coeff_2 (coeff_2_raw),
    .coeff_3 (coeff_3_raw)
  );

  // ---------------------------------------------------------------------------
  // 3. Output Line Generation Controller
  // ---------------------------------------------------------------------------
  logic pipe_vld_s1, pipe_vld_s2;
  logic pipe_hsync_s1, pipe_hsync_s2;
  logic pipe_vsync_s1, pipe_vsync_s2;
  logic pending_line;
  logic pending_buf_sel;

  assign ready_out = (state == ST_IDLE) || (!pending_line && (wr_buf_sel != rd_buf_sel));

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state           <= ST_IDLE;
      rd_buf_sel      <= 1'b0;
      pending_line    <= 1'b0;
      pending_buf_sel <= 1'b0;
      out_x_cnt       <= 12'd0;
      phase_acc       <= 28'd0;
      pipe_vld_s1     <= 1'b0;
    end else if (enable) begin
      if (in_vsync) begin
        state        <= ST_IDLE;
        rd_buf_sel   <= 1'b0;
        pending_line <= 1'b0;
        out_x_cnt    <= 12'd0;
        phase_acc    <= 28'd0;
        pipe_vld_s1  <= 1'b0;
      end else begin
        if (in_de_d && !in_de && (state != ST_IDLE)) begin
          pending_line    <= 1'b1;
          pending_buf_sel <= wr_buf_sel;
        end

        case (state)
          ST_IDLE: begin
            pipe_vld_s1 <= 1'b0;
            if (pending_line) begin
              pending_line <= 1'b0;
              rd_buf_sel   <= pending_buf_sel;
              out_x_cnt    <= 12'd0;
              phase_acc    <= 28'd0;
              state        <= ST_RUN;
            end else if (in_de_d && !in_de) begin
              // Newly captured line ready to scale
              rd_buf_sel  <= wr_buf_sel; // Read from buffer just finished writing
              out_x_cnt   <= 12'd0;
              phase_acc   <= 28'd0;
              state       <= ST_RUN;
            end
          end

          ST_RUN: begin
            if (out_x_cnt >= dst_width) begin
              state       <= ST_FLUSH;
              pipe_vld_s1 <= 1'b0;
            end else begin
              out_x_cnt   <= out_x_cnt + 12'd1;
              phase_acc   <= phase_acc + {8'd0, phase_step};
              pipe_vld_s1 <= 1'b1;
            end
          end

          ST_FLUSH: begin
            pipe_vld_s1 <= 1'b0;
            state       <= ST_IDLE;
          end

          default: state <= ST_IDLE;
        endcase
      end
    end
  end

  // ---------------------------------------------------------------------------
  // 4. Pipeline Stage 1: Tap Selection & Boundary Clamping
  // ---------------------------------------------------------------------------
  logic [1:0]  rem_s1;
  logic [11:0] cur_x_s1;
  logic [11:0] src_w_s1;
  logic signed [9:0] c0_s1, c1_s1, c2_s1, c3_s1;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rem_s1        <= 2'd0;
      cur_x_s1      <= 12'd0;
      src_w_s1      <= 12'd1920;
      c0_s1         <= 10'sd0;
      c1_s1         <= 10'sd256;
      c2_s1         <= 10'sd0;
      c3_s1         <= 10'sd0;
      pipe_hsync_s1 <= 1'b0;
      pipe_vsync_s1 <= 1'b0;
    end else if (enable) begin
      rem_s1        <= rem;
      cur_x_s1      <= cur_x;
      src_w_s1      <= src_width_reg;
      c0_s1         <= coeff_0_raw;
      c1_s1         <= coeff_1_raw;
      c2_s1         <= coeff_2_raw;
      c3_s1         <= coeff_3_raw;
      pipe_hsync_s1 <= in_hsync;
      pipe_vsync_s1 <= in_vsync;
    end
  end

  // Mux raw bank data from Ping or Pong
  logic [23:0] cur_rdata [0:3];
  always_comb begin
    cur_rdata[0] = rd_buf_sel ? rdata_pong[0] : rdata_ping[0];
    cur_rdata[1] = rd_buf_sel ? rdata_pong[1] : rdata_ping[1];
    cur_rdata[2] = rd_buf_sel ? rdata_pong[2] : rdata_ping[2];
    cur_rdata[3] = rd_buf_sel ? rdata_pong[3] : rdata_ping[3];
  end

  // Raw taps mapped from banks
  wire [23:0] raw_t1 = cur_rdata[rem_s1];
  wire [23:0] raw_t2 = cur_rdata[(rem_s1 + 2'd1) & 2'd3];
  wire [23:0] raw_t3 = cur_rdata[(rem_s1 + 2'd2) & 2'd3];
  wire [23:0] raw_t0 = cur_rdata[(rem_s1 - 2'd1) & 2'd3];

  // Border Clamping
  logic [23:0] tap0, tap1, tap2, tap3;
  assign tap1 = raw_t1;
  assign tap0 = (cur_x_s1 == 12'd0) ? raw_t1 : raw_t0;
  assign tap2 = ((cur_x_s1 + 12'd1) >= src_w_s1) ? raw_t1 : raw_t2;
  assign tap3 = ((cur_x_s1 + 12'd2) >= src_w_s1) ? tap2   : raw_t3;

  // ---------------------------------------------------------------------------
  // 4b. Pipeline Stage 1b: Register Clamped Taps & Coeffs (break BRAM -> MAC)
  // ---------------------------------------------------------------------------
  logic [23:0] tap0_r, tap1_r, tap2_r, tap3_r;
  logic signed [9:0] c0_s1b, c1_s1b, c2_s1b, c3_s1b;
  logic pipe_vld_s1b, pipe_hsync_s1b, pipe_vsync_s1b;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      tap0_r         <= 24'd0;
      tap1_r         <= 24'd0;
      tap2_r         <= 24'd0;
      tap3_r         <= 24'd0;
      c0_s1b         <= 10'sd0;
      c1_s1b         <= 10'sd256;
      c2_s1b         <= 10'sd0;
      c3_s1b         <= 10'sd0;
      pipe_vld_s1b   <= 1'b0;
      pipe_hsync_s1b <= 1'b0;
      pipe_vsync_s1b <= 1'b0;
    end else if (enable) begin
      tap0_r         <= tap0;
      tap1_r         <= tap1;
      tap2_r         <= tap2;
      tap3_r         <= tap3;
      c0_s1b         <= c0_s1;
      c1_s1b         <= c1_s1;
      c2_s1b         <= c2_s1;
      c3_s1b         <= c3_s1;
      pipe_vld_s1b   <= in_vsync ? 1'b0 : pipe_vld_s1;
      pipe_hsync_s1b <= pipe_hsync_s1;
      pipe_vsync_s1b <= pipe_vsync_s1;
    end
  end

  // ---------------------------------------------------------------------------
  // 5. Pipeline Stage 2: 4-Tap Polyphase FIR Multiply-Accumulate
  // ---------------------------------------------------------------------------
  logic signed [19:0] mac_r, mac_g, mac_b;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mac_r         <= 20'sd0;
      mac_g         <= 20'sd0;
      mac_b         <= 20'sd0;
      pipe_vld_s2   <= 1'b0;
      pipe_hsync_s2 <= 1'b0;
      pipe_vsync_s2 <= 1'b0;
    end else if (enable) begin
      pipe_vld_s2   <= in_vsync ? 1'b0 : pipe_vld_s1b;
      pipe_hsync_s2 <= pipe_hsync_s1b;
      pipe_vsync_s2 <= pipe_vsync_s1b;

      // Red channel FIR
      mac_r <= (c0_s1b * $signed({2'b00, tap0_r[23:16]})) +
               (c1_s1b * $signed({2'b00, tap1_r[23:16]})) +
               (c2_s1b * $signed({2'b00, tap2_r[23:16]})) +
               (c3_s1b * $signed({2'b00, tap3_r[23:16]}));

      // Green channel FIR
      mac_g <= (c0_s1b * $signed({2'b00, tap0_r[15:8]})) +
               (c1_s1b * $signed({2'b00, tap1_r[15:8]})) +
               (c2_s1b * $signed({2'b00, tap2_r[15:8]})) +
               (c3_s1b * $signed({2'b00, tap3_r[15:8]}));

      // Blue channel FIR
      mac_b <= (c0_s1b * $signed({2'b00, tap0_r[7:0]})) +
               (c1_s1b * $signed({2'b00, tap1_r[7:0]})) +
               (c2_s1b * $signed({2'b00, tap2_r[7:0]})) +
               (c3_s1b * $signed({2'b00, tap3_r[7:0]}));
    end
  end

  // ---------------------------------------------------------------------------
  // 6. Pipeline Stage 3: Rounding, Saturation Clamping & Output Drive
  // ---------------------------------------------------------------------------
  function automatic logic [7:0] clamp_q8(input logic signed [19:0] acc);
    logic signed [19:0] rounded;
    begin
      rounded = (acc + 20'sd128) >>> 8;
      if (rounded < 20'sd0)
        clamp_q8 = 8'h00;
      else if (rounded > 20'sd255)
        clamp_q8 = 8'hFF;
      else
        clamp_q8 = rounded[7:0];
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
      out_de    <= in_vsync ? 1'b0 : pipe_vld_s2;
      out_hsync <= pipe_hsync_s2;
      out_vsync <= pipe_vsync_s2;

      if (!in_vsync && pipe_vld_s2) begin
        out_r <= clamp_q8(mac_r);
        out_g <= clamp_q8(mac_g);
        out_b <= clamp_q8(mac_b);
      end else begin
        out_r <= 8'd0;
        out_g <= 8'd0;
        out_b <= 8'd0;
      end
    end
  end

endmodule : horizontal_scaler
