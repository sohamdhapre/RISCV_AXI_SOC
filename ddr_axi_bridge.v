`timescale 1ns / 1ps

module ddr_axi_bridge (
    input  wire         clk,
    input  wire         reset,

    // --- Upstream: 256-Bit Cache-Line Interface (From ddr_arbiter) ---
    input  wire         ddr_req,
    input  wire         ddr_we,
    input  wire [31:0]  ddr_addr,
    input  wire [255:0] ddr_wdata,
    output wire         ddr_ready,
    output reg  [255:0] ddr_rdata,
    output reg          ddr_valid,

    // --- Downstream: 128-Bit AXI4 Master (To axi_clock_converter_0) ---
    output reg  [3:0]   m_axi_awid,
    output reg  [26:0]  m_axi_awaddr,
    output wire [7:0]   m_axi_awlen,
    output wire [2:0]   m_axi_awsize,
    output wire [1:0]   m_axi_awburst,
    output wire         m_axi_awlock,
    output wire [3:0]   m_axi_awcache,
    output wire [2:0]   m_axi_awprot,
    output wire [3:0]   m_axi_awqos,
    output reg          m_axi_awvalid,
    input  wire         m_axi_awready,

    output reg  [127:0] m_axi_wdata,
    output wire [15:0]  m_axi_wstrb,
    output reg          m_axi_wlast,
    output reg          m_axi_wvalid,
    input  wire         m_axi_wready,

    input  wire [3:0]   m_axi_bid,
    input  wire [1:0]   m_axi_bresp,
    input  wire         m_axi_bvalid,
    output reg          m_axi_bready,

    output reg  [3:0]   m_axi_arid,
    output reg  [26:0]  m_axi_araddr,
    output wire [7:0]   m_axi_arlen,
    output wire [2:0]   m_axi_arsize,
    output wire [1:0]   m_axi_arburst,
    output wire         m_axi_arlock,
    output wire [3:0]   m_axi_arcache,
    output wire [2:0]   m_axi_arprot,
    output wire [3:0]   m_axi_arqos,
    output reg          m_axi_arvalid,
    input  wire         m_axi_arready,

    input  wire [3:0]   m_axi_rid,
    input  wire [127:0] m_axi_rdata,
    input  wire [1:0]   m_axi_rresp,
    input  wire         m_axi_rlast,
    input  wire         m_axi_rvalid,
    output reg          m_axi_rready
);

    // Fixed AXI4 burst attributes: 2 beats x 16 bytes (128 bits) = 32-byte cache line
    assign m_axi_awlen   = 8'd1;
    assign m_axi_awsize  = 3'b100; // 16 bytes per beat
    assign m_axi_awburst = 2'b01;  // INCR
    assign m_axi_awlock  = 1'b0;
    assign m_axi_awcache = 4'b0011;
    assign m_axi_awprot  = 3'b000;
    assign m_axi_awqos   = 4'b0000;
    assign m_axi_wstrb   = 16'hFFFF;

    assign m_axi_arlen   = 8'd1;
    assign m_axi_arsize  = 3'b100; // 16 bytes per beat
    assign m_axi_arburst = 2'b01;  // INCR
    assign m_axi_arlock  = 1'b0;
    assign m_axi_arcache = 4'b0011;
    assign m_axi_arprot  = 3'b000;
    assign m_axi_arqos   = 4'b0000;

    localparam [2:0] S_IDLE     = 3'd0,
                     S_W_BEAT0  = 3'd1,
                     S_W_BEAT1  = 3'd2,
                     S_W_RESP   = 3'd3,
                     S_R_ADDR   = 3'd4,
                     S_R_DATA   = 3'd5;

    reg [2:0]   state;
    reg [255:0] wdata_buf;
    reg         r_beat;

    assign ddr_ready = (state == S_IDLE);

    always @(posedge clk) begin
        if (reset) begin
            state         <= S_IDLE;
            ddr_rdata     <= 256'b0;
            ddr_valid     <= 1'b0;
            wdata_buf     <= 256'b0;
            r_beat        <= 1'b0;
            m_axi_awid    <= 4'd0;
            m_axi_awaddr  <= 27'd0;
            m_axi_awvalid <= 1'b0;
            m_axi_wdata   <= 128'd0;
            m_axi_wlast   <= 1'b0;
            m_axi_wvalid  <= 1'b0;
            m_axi_bready  <= 1'b0;
            m_axi_arid    <= 4'd0;
            m_axi_araddr  <= 27'd0;
            m_axi_arvalid <= 1'b0;
            m_axi_rready  <= 1'b0;
        end else begin
            ddr_valid <= 1'b0;

            case (state)
                S_IDLE: begin
                    if (ddr_req) begin
                        if (ddr_we) begin
                            wdata_buf     <= ddr_wdata;
                            m_axi_awaddr  <= {ddr_addr[26:5], 5'b00000};
                            m_axi_awvalid <= 1'b1;
                            m_axi_wdata   <= ddr_wdata[127:0];
                            m_axi_wlast   <= 1'b0;
                            m_axi_wvalid  <= 1'b1;
                            m_axi_bready  <= 1'b1;
                            state         <= S_W_BEAT0;
                        end else begin
                            m_axi_araddr  <= {ddr_addr[26:5], 5'b00000};
                            m_axi_arvalid <= 1'b1;
                            m_axi_rready  <= 1'b1;
                            r_beat        <= 1'b0;
                            state         <= S_R_ADDR;
                        end
                    end
                end

                S_W_BEAT0: begin
                    if (m_axi_awvalid && m_axi_awready)
                        m_axi_awvalid <= 1'b0;

                    if (m_axi_wvalid && m_axi_wready) begin
                        m_axi_wdata  <= wdata_buf[255:128];
                        m_axi_wlast  <= 1'b1;
                        m_axi_wvalid <= 1'b1;
                        state        <= S_W_BEAT1;
                    end
                end

                S_W_BEAT1: begin
                    if (m_axi_awvalid && m_axi_awready)
                        m_axi_awvalid <= 1'b0;

                    if (m_axi_wvalid && m_axi_wready) begin
                        m_axi_wvalid <= 1'b0;
                        m_axi_wlast  <= 1'b0;
                        state        <= S_W_RESP;
                    end
                end

                S_W_RESP: begin
                    if (m_axi_bvalid && m_axi_bready) begin
                        m_axi_bready <= 1'b0;
                        ddr_valid    <= 1'b1;
                        state        <= S_IDLE;
                    end
                end

                S_R_ADDR: begin
                    if (m_axi_arvalid && m_axi_arready) begin
                        m_axi_arvalid <= 1'b0;
                        state         <= S_R_DATA;
                    end
                end

                S_R_DATA: begin
                    if (m_axi_rvalid && m_axi_rready) begin
                        if (!r_beat) begin
                            ddr_rdata[127:0] <= m_axi_rdata;
                            r_beat           <= 1'b1;
                        end else begin
                            ddr_rdata[255:128] <= m_axi_rdata;
                            m_axi_rready       <= 1'b0;
                            ddr_valid          <= 1'b1;
                            state              <= S_IDLE;
                        end
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule