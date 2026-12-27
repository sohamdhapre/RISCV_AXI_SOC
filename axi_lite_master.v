`timescale 1ns / 1ps

module axi_lite_master (
    input  wire        clk,
    input  wire        reset,
    
    // --- CPU Pipeline Interface (From MEM Stage) ---
    input  wire        cpu_mem_read,
    input  wire        cpu_mem_write,
    input  wire [63:0] cpu_addr,
    input  wire [63:0] cpu_write_data,
    input  wire [2:0]  cpu_funct3,
    output reg  [63:0] cpu_read_data,
    output wire        bus_stall,
    
    // --- 64-Bit AXI4-Lite Master Signals ---
    (* max_fanout = 32 *) output reg  [31:0] m_axi_awaddr,
    output reg         m_axi_awvalid,
    input  wire        m_axi_awready,
    
    output reg  [63:0] m_axi_wdata,  
    output reg  [7:0]  m_axi_wstrb,  
    output reg         m_axi_wvalid,
    input  wire        m_axi_wready,
    
    input  wire [1:0]  m_axi_bresp,
    input  wire        m_axi_bvalid,
    output reg         m_axi_bready,
    
    (* max_fanout = 32 *) output reg  [31:0] m_axi_araddr,
    output reg         m_axi_arvalid,
    input  wire        m_axi_arready,
    
    input  wire [63:0] m_axi_rdata,  
    input  wire [1:0]  m_axi_rresp,
    input  wire        m_axi_rvalid,
    output reg         m_axi_rready
);

    localparam [1:0] IDLE   = 2'b00,
                     R_BUSY = 2'b01,
                     W_BUSY = 2'b10;

    reg [1:0] state;

    wire r_complete = (state == R_BUSY) && m_axi_rvalid && m_axi_rready;
    wire w_complete = (state == W_BUSY) && m_axi_bvalid && m_axi_bready;

    assign bus_stall = (cpu_mem_read  && !r_complete) || 
                       (cpu_mem_write && !w_complete);

    // --- 64-Bit Read Formatting ---
    reg [7:0]  byte_lane;
    reg [15:0] half_lane;
    reg [31:0] word_lane;

    always @(*) begin
        case (cpu_addr[2:0])
            3'b000: byte_lane = m_axi_rdata[7:0];
            3'b001: byte_lane = m_axi_rdata[15:8];
            3'b010: byte_lane = m_axi_rdata[23:16];
            3'b011: byte_lane = m_axi_rdata[31:24];
            3'b100: byte_lane = m_axi_rdata[39:32];
            3'b101: byte_lane = m_axi_rdata[47:40];
            3'b110: byte_lane = m_axi_rdata[55:48];
            3'b111: byte_lane = m_axi_rdata[63:56];
            default: byte_lane = 8'b0;
        endcase

        case (cpu_addr[2:1])
            2'b00: half_lane = m_axi_rdata[15:0];
            2'b01: half_lane = m_axi_rdata[31:16];
            2'b10: half_lane = m_axi_rdata[47:32];
            2'b11: half_lane = m_axi_rdata[63:48];
            default: half_lane = 16'b0;
        endcase

        case (cpu_addr[2])
            1'b0: word_lane = m_axi_rdata[31:0];
            1'b1: word_lane = m_axi_rdata[63:32];
            default: word_lane = 32'b0;
        endcase

        case (cpu_funct3)
            3'b000: cpu_read_data = {{56{byte_lane[7]}}, byte_lane};  // LB
            3'b100: cpu_read_data = {56'b0, byte_lane};               // LBU
            3'b001: cpu_read_data = {{48{half_lane[15]}}, half_lane}; // LH
            3'b101: cpu_read_data = {48'b0, half_lane};               // LHU
            3'b010: cpu_read_data = {{32{word_lane[31]}}, word_lane}; // LW
            3'b110: cpu_read_data = {32'b0, word_lane};               // LWU
            3'b011: cpu_read_data = m_axi_rdata;                      // LD (Native 64-bit pass-through)
            default: cpu_read_data = 64'b0;
        endcase
    end

    // --- 64-Bit Write Alignment ---
    reg [63:0] aligned_wdata;
    reg [7:0]  aligned_wstrb;
    always @(*) begin
        case (cpu_funct3)
            3'b000: begin // SB
                aligned_wdata = {8{cpu_write_data[7:0]}};
                aligned_wstrb = 8'b0000_0001 << cpu_addr[2:0];
            end
            3'b001: begin // SH
                aligned_wdata = {4{cpu_write_data[15:0]}};
                aligned_wstrb = 8'b0000_0011 << {cpu_addr[2:1], 1'b0};
            end
            3'b010: begin // SW
                aligned_wdata = {2{cpu_write_data[31:0]}};
                aligned_wstrb = 8'b0000_1111 << {cpu_addr[2], 2'b00};
            end
            3'b011: begin // SD
                aligned_wdata = cpu_write_data;
                aligned_wstrb = 8'b1111_1111;
            end
            default: begin 
                aligned_wdata = 64'b0;
                aligned_wstrb = 8'b0;
            end
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            state         <= IDLE;
            m_axi_awaddr  <= 32'b0;
            m_axi_awvalid <= 1'b0;
            m_axi_wdata   <= 64'b0;
            m_axi_wstrb   <= 8'b0;
            m_axi_wvalid  <= 1'b0;
            m_axi_bready  <= 1'b0;
            m_axi_araddr  <= 32'b0;
            m_axi_arvalid <= 1'b0;
            m_axi_rready  <= 1'b0;
        end else begin
            case (state)
                IDLE: begin
                    if (cpu_mem_read) begin
                        state         <= R_BUSY;
                        m_axi_araddr  <= cpu_addr[31:0];
                        m_axi_arvalid <= 1'b1;
                        m_axi_rready  <= 1'b1;
                    end else if (cpu_mem_write) begin
                        // Forward all writes to axi_interconnect (unmapped addresses return DECERR)
                        state         <= W_BUSY;
                        m_axi_awaddr  <= cpu_addr[31:0];
                        m_axi_awvalid <= 1'b1;
                        m_axi_wdata   <= aligned_wdata;
                        m_axi_wstrb   <= aligned_wstrb;
                        m_axi_wvalid  <= 1'b1;
                        m_axi_bready  <= 1'b1;
                    end
                end

                R_BUSY: begin
                    if (m_axi_arvalid && m_axi_arready) m_axi_arvalid <= 1'b0;
                    if (m_axi_rvalid && m_axi_rready) begin
                        m_axi_rready  <= 1'b0;
                        state         <= IDLE;
                    end
                end

                W_BUSY: begin
                    if (m_axi_awvalid && m_axi_awready) m_axi_awvalid <= 1'b0;
                    if (m_axi_wvalid && m_axi_wready)   m_axi_wvalid  <= 1'b0;
                    if (m_axi_bvalid && m_axi_bready) begin
                        m_axi_bready  <= 1'b0;
                        state         <= IDLE;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule