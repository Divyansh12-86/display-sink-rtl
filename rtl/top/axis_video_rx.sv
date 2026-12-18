// =============================================================================
// File: axis_video_rx.sv
// Description: AXI4-Stream Video Input Receiver Slave.
//              Converts standard AXI4-Stream video packets (tdata, tvalid,
//              tready, tuser [SOF], tlast [EOL]) into synchronized raster
//              pixels with de, hsync, and vsync flags.
// =============================================================================

`timescale 1ns / 1ps

module axis_video_rx (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        enable,

  // AXI4-Stream Video Slave Interface
  input  logic [23:0] s_axis_tdata,
  input  logic        s_axis_tvalid,
  output logic        s_axis_tready,
  input  logic        s_axis_tuser,   // Start of Frame (SOF)
  input  logic        s_axis_tlast,   // End of Line (EOL)

  input  logic        downstream_ready,

  // Decoded Raster Pixel Stream
  output logic [7:0]  pixel_r,
  output logic [7:0]  pixel_g,
  output logic [7:0]  pixel_b,
  output logic [11:0] pixel_x,
  output logic [11:0] pixel_y,
  output logic        de,
  output logic        hsync,
  output logic        vsync
);

  // ---------------------------------------------------------------------------
  // 1. Synchronous Elastic FIFO (Depth 32 x 26-bit)
  //    Payload: {tdata[23:0], tuser, tlast}
  // ---------------------------------------------------------------------------
  localparam int FIFO_DEPTH = 32;
  localparam int ADDR_WIDTH = 5;

  logic [25:0]           fifo_mem [0:FIFO_DEPTH-1];
  logic [ADDR_WIDTH-1:0] wr_ptr;
  logic [ADDR_WIDTH-1:0] rd_ptr;
  logic [ADDR_WIDTH:0]   fifo_count;

  wire fifo_full  = (fifo_count == FIFO_DEPTH[ADDR_WIDTH:0]);
  wire fifo_empty = (fifo_count == '0);

  // AXI4-Stream Backpressure Handshake: Ready when enabled and FIFO is not full
  assign s_axis_tready = enable && !fifo_full;

  wire wr_en = s_axis_tvalid && s_axis_tready;
  wire rd_en;

  // Pixel Loss Tracking Counters
  logic [31:0] accepted_count;
  logic [31:0] read_count;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wr_ptr         <= '0;
      rd_ptr         <= '0;
      fifo_count     <= '0;
      accepted_count <= 32'd0;
      read_count     <= 32'd0;
      for (int i = 0; i < FIFO_DEPTH; i++) begin
        fifo_mem[i] <= '0;
      end
    end else if (enable) begin
      if (wr_en) accepted_count <= accepted_count + 32'd1;
      if (rd_en) read_count     <= read_count + 32'd1;

      case ({wr_en, rd_en})
        2'b10: begin
          fifo_mem[wr_ptr] <= {s_axis_tdata, s_axis_tuser, s_axis_tlast};
          wr_ptr           <= wr_ptr + 1'b1;
          fifo_count       <= fifo_count + 1'b1;
        end
        2'b01: begin
          rd_ptr     <= rd_ptr + 1'b1;
          fifo_count <= fifo_count - 1'b1;
        end
        2'b11: begin
          fifo_mem[wr_ptr] <= {s_axis_tdata, s_axis_tuser, s_axis_tlast};
          wr_ptr           <= wr_ptr + 1'b1;
          rd_ptr           <= rd_ptr + 1'b1;
          // Count unchanged
        end
        default: ;
      endcase
    end
  end

  // ---------------------------------------------------------------------------
  // 2. Output Video Raster Generation FSM
  // ---------------------------------------------------------------------------
  typedef enum logic [1:0] {
    RX_IDLE,
    RX_VSYNC,
    RX_ACTIVE,
    RX_HBLANK
  } rx_state_e;

  rx_state_e  rx_state;
  logic [2:0] blank_cnt;
  logic [11:0] x_cnt;
  logic        sof_expected;   // set after the VSYNC blanking: the next beat (tuser) is pixel (0,0) and must be consumed
  logic [11:0] y_cnt;

  logic [23:0] r_tdata;
  logic        r_tuser;
  logic        r_tlast;
  assign {r_tdata, r_tuser, r_tlast} = fifo_mem[rd_ptr];

  // rd_en is active only during RX_ACTIVE and when downstream is ready
  assign rd_en = enable && downstream_ready && !fifo_empty && 
                 (rx_state == RX_ACTIVE) && (!r_tuser || sof_expected);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rx_state  <= RX_IDLE;
      blank_cnt <= 3'd0;
      x_cnt     <= 12'd0;
      y_cnt     <= 12'd0;
      sof_expected <= 1'b0;
      pixel_r   <= 8'd0;
      pixel_g   <= 8'd0;
      pixel_b   <= 8'd0;
      pixel_x   <= 12'd0;
      pixel_y   <= 12'd0;
      de        <= 1'b0;
      hsync     <= 1'b0;
      vsync     <= 1'b0;
    end else if (enable) begin
      case (rx_state)
        RX_IDLE: begin
          de    <= 1'b0;
          hsync <= 1'b0;
          vsync <= 1'b0;
          blank_cnt <= 3'd0;
          if (!fifo_empty) begin
            if (r_tuser) begin
              rx_state  <= RX_VSYNC;
              blank_cnt <= 3'd0;
            end else begin
              rx_state <= RX_ACTIVE;
            end
          end
        end

        RX_VSYNC: begin
          de    <= 1'b0;
          hsync <= 1'b0;
          vsync <= 1'b1;
          x_cnt <= 12'd0;
          y_cnt <= 12'd0;
          blank_cnt <= blank_cnt + 3'd1;
          if (blank_cnt == 3'd3) begin
            vsync     <= 1'b0;
            blank_cnt <= 3'd0;
            rx_state  <= RX_ACTIVE;
            sof_expected <= 1'b1;
          end
        end

        RX_ACTIVE: begin
          vsync <= 1'b0;
          hsync <= 1'b0;
          if (downstream_ready && !fifo_empty && r_tuser && !sof_expected) begin
            // Next frame start detected before active pixel pop
            de        <= 1'b0;
            rx_state  <= RX_VSYNC;
            blank_cnt <= 3'd0;
          end else if (rd_en) begin
            sof_expected <= 1'b0;
            de      <= 1'b1;
            pixel_r <= r_tdata[23:16];
            pixel_g <= r_tdata[15:8];
            pixel_b <= r_tdata[7:0];
            pixel_x <= x_cnt;
            pixel_y <= y_cnt;

            if (r_tlast) begin
              x_cnt     <= 12'd0;
              y_cnt     <= y_cnt + 12'd1;
              blank_cnt <= 3'd0;
              rx_state  <= RX_HBLANK;
            end else begin
              x_cnt <= x_cnt + 12'd1;
            end
          end else begin
            de <= 1'b0;
          end
        end

        RX_HBLANK: begin
          de        <= 1'b0;
          vsync     <= 1'b0;
          hsync     <= (blank_cnt >= 3'd1 && blank_cnt <= 3'd2);
          blank_cnt <= blank_cnt + 3'd1;
          if (blank_cnt == 3'd3) begin
            hsync     <= 1'b0;
            blank_cnt <= 3'd0;
            if (!fifo_empty && r_tuser) begin
              y_cnt    <= 12'd0;
              rx_state <= RX_VSYNC;
            end else begin
              rx_state <= RX_ACTIVE;
            end
          end
        end

        default: rx_state <= RX_IDLE;
      endcase
    end
  end

`ifndef VERILATOR
`ifndef YOSYS
  // ---------------------------------------------------------------------------
  // 3. SystemVerilog Protocol Assertions (R5 Compliance)
  // ---------------------------------------------------------------------------
  // Assertion 1: tready must deassert when FIFO is full
  property p_tready_full;
    @(posedge clk) disable iff (!rst_n)
    fifo_full |-> !s_axis_tready;
  endproperty
  a_tready_full: assert property (p_tready_full)
    else $error("[AXI_RX SVA FAIL] s_axis_tready remained high while FIFO is full!");

  // Assertion 2: Zero Pixel Loss: Accepted count matches read count plus FIFO occupancy
  property p_zero_pixel_loss;
    @(posedge clk) disable iff (!rst_n)
    accepted_count == (read_count + {26'd0, fifo_count});
  endproperty
  a_zero_pixel_loss: assert property (p_zero_pixel_loss)
    else $error("[AXI_RX SVA FAIL] Pixel lost or duplicated in AXI RX FIFO!");

  // Assertion 3: Protocol Stability while backpressured
  property p_axis_backpressure_stable;
    @(posedge clk) disable iff (!rst_n)
    (s_axis_tvalid && !s_axis_tready) |=>
    ($stable(s_axis_tdata) && $stable(s_axis_tuser) && $stable(s_axis_tlast) && s_axis_tvalid);
  endproperty
  a_axis_backpressure_stable: assert property (p_axis_backpressure_stable)
    else $error("[AXI_RX SVA FAIL] AXI-Stream source changed data while stalled!");
`endif
`endif

endmodule : axis_video_rx
