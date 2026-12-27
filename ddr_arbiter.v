`timescale 1ns / 1ps

module ddr_arbiter (
    input  wire         clk,
    input  wire         reset,

    // --- Master 0: L1 Data Cache (Higher Priority, Read/Write) ---
    input  wire         d_ddr_req,
    input  wire         d_ddr_we,
    input  wire [31:0]  d_ddr_addr,
    input  wire [255:0] d_ddr_wdata,
    output wire         d_ddr_ready,
    output wire [255:0] d_ddr_rdata,
    output wire         d_ddr_valid,

    // --- Master 1: L1 Instruction Cache (Lower Priority, Read-Only) ---
    input  wire         i_ddr_req,
    input  wire [31:0]  i_ddr_addr,
    output wire         i_ddr_ready,
    output wire [255:0] i_ddr_rdata,
    output wire         i_ddr_valid,

    // --- Shared Slave Port: DDR Controller / Simulation Model ---
    output wire         m_ddr_req,
    output wire         m_ddr_we,
    output wire [31:0]  m_ddr_addr,
    output wire [255:0] m_ddr_wdata,
    input  wire         m_ddr_ready,
    input  wire [255:0] m_ddr_rdata,
    input  wire         m_ddr_valid
);

    localparam [1:0] ARB_IDLE   = 2'd0,
                     ARB_D_BUSY = 2'd1,
                     ARB_I_BUSY = 2'd2;

    reg [1:0] state;

    // Priority grant in IDLE: D-Cache beats I-Cache
    wire grant_d = (state == ARB_IDLE) && d_ddr_req;
    wire grant_i = (state == ARB_IDLE) && !d_ddr_req && i_ddr_req;

    // Downstream request mux to DDR
    assign m_ddr_req   = grant_d || grant_i;
    assign m_ddr_we    = grant_d ? d_ddr_we    : 1'b0;
    assign m_ddr_addr  = grant_d ? d_ddr_addr  : i_ddr_addr;
    assign m_ddr_wdata = grant_d ? d_ddr_wdata : 256'b0;

    // Upstream handshake routing back to the owning master
    assign d_ddr_ready = grant_d && m_ddr_ready;
    assign i_ddr_ready = grant_i && m_ddr_ready;

    assign d_ddr_rdata = m_ddr_rdata;
    assign i_ddr_rdata = m_ddr_rdata;

    assign d_ddr_valid = ((state == ARB_D_BUSY) || (grant_d && m_ddr_ready)) && m_ddr_valid;
    assign i_ddr_valid = ((state == ARB_I_BUSY) || (grant_i && m_ddr_ready)) && m_ddr_valid;

    // Lock ownership until the in-flight DDR transfer completes
    always @(posedge clk) begin
        if (reset) begin
            state <= ARB_IDLE;
        end else begin
            case (state)
                ARB_IDLE: begin
                    if (grant_d && m_ddr_ready) begin
                        if (!m_ddr_valid) state <= ARB_D_BUSY;
                    end else if (grant_i && m_ddr_ready) begin
                        if (!m_ddr_valid) state <= ARB_I_BUSY;
                    end
                end

                ARB_D_BUSY: begin
                    if (m_ddr_valid) state <= ARB_IDLE;
                end

                ARB_I_BUSY: begin
                    if (m_ddr_valid) state <= ARB_IDLE;
                end

                default: state <= ARB_IDLE;
            endcase
        end
    end

endmodule