// =============================================================================
// File: spark_apb_bridge.sv
// Description: Protocol bridge converting SPARK native CPU memory bus
//              transactions to AMBA 3 APB peripheral bus transactions.
//              Implements strict 2-phase APB (SETUP -> ACCESS) and provides
//              pipeline stall control to the SPARK hazard unit.
// =============================================================================

`timescale 1ns / 1ps

module spark_apb_bridge (
  input  logic        clk,
  input  logic        rst_n,

  // SPARK CPU Bus Slave Port
  input  logic        spark_cs,
  input  logic        spark_read_en,
  input  logic        spark_write_en,
  input  logic [31:0] spark_addr,
  input  logic [31:0] spark_wdata,
  output logic [31:0] spark_rdata,
  output logic        spark_stall,
  output logic        spark_err,

  // APB3 Master Port (to display_sink_csr)
  output logic        psel,
  output logic        penable,
  output logic        pwrite,
  output logic [11:0] paddr,
  output logic [31:0] pwdata,
  input  logic [31:0] prdata,
  input  logic        pready,
  input  logic        pslverr
);

  typedef enum logic [1:0] {
    ST_IDLE   = 2'b00,
    ST_SETUP  = 2'b01,
    ST_ACCESS = 2'b10
  } state_t;

  state_t state, next_state;

  logic [11:0] reg_paddr;
  logic [31:0] reg_pwdata;
  logic        reg_pwrite;
  logic [31:0] reg_rdata;
  logic        reg_err;

  // Address decoder: match SPARK display aperture (0xF0000xxx) only
  wire addr_match = (spark_addr[31:12] == 20'hF000_0);
  wire valid_req  = spark_cs && addr_match && (spark_read_en || spark_write_en);

  // Latch transaction parameters during SETUP
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      reg_paddr  <= 12'd0;
      reg_pwdata <= 32'd0;
      reg_pwrite <= 1'b0;
      reg_rdata  <= 32'd0;
      reg_err    <= 1'b0;
    end else begin
      if (state == ST_IDLE && valid_req) begin
        reg_paddr  <= spark_addr[11:0];
        reg_pwdata <= spark_wdata;
        reg_pwrite <= spark_write_en;
        reg_err    <= 1'b0;
      end
      // Latch read data and APB error status when completing ACCESS phase
      if (state == ST_ACCESS && pready) begin
        reg_err <= pslverr;
        if (!reg_pwrite || pslverr) begin
          reg_rdata <= prdata;
        end
      end
    end
  end

  // State register
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= ST_IDLE;
    end else begin
      state <= next_state;
    end
  end

  // Next-state & output combinational logic
  always_comb begin
    next_state  = state;
    psel        = 1'b0;
    penable     = 1'b0;
    pwrite      = 1'b0;
    paddr       = 12'd0;
    pwdata      = 32'd0;
    spark_stall = 1'b0;

    case (state)
      ST_IDLE: begin
        if (valid_req) begin
          psel        = 1'b1;
          penable     = 1'b0; // Phase 1: SETUP
          pwrite      = spark_write_en;
          paddr       = spark_addr[11:0];
          pwdata      = spark_wdata;
          spark_stall = 1'b1;
          next_state  = ST_ACCESS;
        end
      end

      ST_ACCESS: begin
        psel        = 1'b1;
        penable     = 1'b1; // Phase 2: ACCESS
        pwrite      = reg_pwrite;
        paddr       = reg_paddr;
        pwdata      = reg_pwdata;
        if (pready) begin
          spark_stall = 1'b0;
          next_state  = ST_IDLE;
        end else begin
          spark_stall = 1'b1;
          next_state  = ST_ACCESS;
        end
      end

      default: next_state = ST_IDLE;
    endcase
  end

  // Return prdata and pslverr combinationally if ready during ACCESS, or registered values
  assign spark_rdata = (state == ST_ACCESS && pready && (!reg_pwrite || pslverr)) ? prdata : reg_rdata;
  assign spark_err   = (state == ST_ACCESS && pready) ? pslverr : reg_err;

endmodule : spark_apb_bridge
