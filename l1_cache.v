`timescale 1ns / 1ps

module l1_cache (
    input  wire         clk,
    input  wire         reset,

    // --- Upstream: 64-Bit AXI4-Lite Slave (From axi_interconnect M0) ---
    input  wire [31:0]  awaddr,
    input  wire         awvalid,
    output reg          awready,

    input  wire [63:0]  wdata,
    input  wire [7:0]   wstrb,
    input  wire         wvalid,
    output reg          wready,

    output reg  [1:0]   bresp,
    output reg          bvalid,
    input  wire         bready,

    input  wire [31:0]  araddr,
    input  wire         arvalid,
    output reg          arready,

    output reg  [63:0]  rdata,
    output reg  [1:0]   rresp,
    output reg          rvalid,
    input  wire         rready,

    // --- Downstream: 32-Byte Cache-Line Interface (To DDR Module) ---
    output reg          ddr_req,    // High when requesting a 32-byte DDR transfer
    output reg          ddr_we,     // 1 = Write-back line to DDR, 0 = Read line from DDR
    output reg  [31:0]  ddr_addr,   // 32-byte aligned physical address ({tag, index, 5'b0})
    output reg  [255:0] ddr_wdata,  // 32-byte cache line written back on dirty eviction
    input  wire         ddr_ready,  // DDR module accepted the request
    input  wire [255:0] ddr_rdata,  // 32-byte cache line returned from DDR
    input  wire         ddr_valid   // High for 1 cycle when DDR transfer finishes
);

    // --- Cache Storage Arrays (256 lines x 32 bytes = 8 KB) ---
    (* ram_style = "block" *) reg [255:0] data_mem [0:255];
    (* ram_style = "block" *) reg [18:0]  tag_mem  [0:255];
    reg [255:0] valid_bits; // Flip-flops so hardware reset clears all lines in 1 cycle
    reg [255:0] dirty_bits; // 1 = line was modified in cache and must be written back on eviction

    integer i;
    initial begin
        for (i = 0; i < 256; i = i + 1) begin
            data_mem[i] = 256'b0;
            tag_mem[i]  = 19'b0;
        end
        valid_bits = 256'b0;
        dirty_bits = 256'b0;
    end

    // --- AXI4-Lite Channel Capture Latches ---
    reg         aw_latch, w_latch, ar_latch;
    reg [31:0]  captured_awaddr, captured_araddr;
    reg [63:0]  captured_wdata;
    reg [7:0]   captured_wstrb;

    // --- Active Request Registers ---
    reg         req_is_write;
    reg [31:0]  req_addr;
    reg [63:0]  req_wdata;
    reg [7:0]   req_wstrb;

    wire [18:0] req_tag   = req_addr[31:13];
    wire [7:0]  req_index = req_addr[12:5];
    wire [1:0]  req_word  = req_addr[4:3];

    // --- Registered BRAM Read Outputs (1-cycle lookup latency for 100 MHz timing) ---
    reg [255:0] line_data_reg;
    reg [18:0]  line_tag_reg;
    reg         line_valid_reg;
    reg         line_dirty_reg;
    reg [255:0] fetched_line;

    wire cache_hit = line_valid_reg && (line_tag_reg == req_tag);

    // --- Word Selection & Byte-Strobe Merging ---
    reg [63:0]  target_word;
    reg [63:0]  merged_word;
    reg [255:0] updated_line;

    always @(*) begin
        case (req_word)
            2'b00: target_word = line_data_reg[63:0];
            2'b01: target_word = line_data_reg[127:64];
            2'b10: target_word = line_data_reg[191:128];
            2'b11: target_word = line_data_reg[255:192];
        endcase

        merged_word[7:0]   = req_wstrb[0] ? req_wdata[7:0]   : target_word[7:0];
        merged_word[15:8]  = req_wstrb[1] ? req_wdata[15:8]  : target_word[15:8];
        merged_word[23:16] = req_wstrb[2] ? req_wdata[23:16] : target_word[23:16];
        merged_word[31:24] = req_wstrb[3] ? req_wdata[31:24] : target_word[31:24];
        merged_word[39:32] = req_wstrb[4] ? req_wdata[39:32] : target_word[39:32];
        merged_word[47:40] = req_wstrb[5] ? req_wdata[47:40] : target_word[47:40];
        merged_word[55:48] = req_wstrb[6] ? req_wdata[55:48] : target_word[55:48];
        merged_word[63:56] = req_wstrb[7] ? req_wdata[63:56] : target_word[63:56];

        updated_line = line_data_reg;
        case (req_word)
            2'b00: updated_line[63:0]    = merged_word;
            2'b01: updated_line[127:64]  = merged_word;
            2'b10: updated_line[191:128] = merged_word;
            2'b11: updated_line[255:192] = merged_word;
        endcase
    end

    // --- Cache Controller FSM ---
    localparam [2:0] S_IDLE       = 3'd0,
                     S_LOOKUP     = 3'd1,
                     S_CHECK      = 3'd2,
                     S_WB_REQ     = 3'd3,
                     S_WB_WAIT    = 3'd4,
                     S_FETCH_REQ  = 3'd5,
                     S_FETCH_WAIT = 3'd6,
                     S_REFILL     = 3'd7;

    reg [2:0] state;

    always @(posedge clk) begin
        if (reset) begin
            awready <= 1'b0; wready <= 1'b0; bvalid <= 1'b0; bresp <= 2'b00;
            arready <= 1'b0; rvalid <= 1'b0; rdata <= 64'b0; rresp <= 2'b00;
            aw_latch <= 1'b0; w_latch <= 1'b0; ar_latch <= 1'b0;
            ddr_req <= 1'b0; ddr_we <= 1'b0; ddr_addr <= 32'b0; ddr_wdata <= 256'b0;
            valid_bits <= 256'b0;
            dirty_bits <= 256'b0;
            state <= S_IDLE;
        end else begin
            // --- 1. Independent AXI4-Lite Slave Handshakes ---
            if (awvalid && !awready && !bvalid && !aw_latch) begin
                awready <= 1'b1;
            end else if (awvalid && awready) begin
                awready <= 1'b0;
                aw_latch <= 1'b1;
                captured_awaddr <= awaddr;
            end

            if (wvalid && !wready && !bvalid && !w_latch) begin
                wready <= 1'b1;
            end else if (wvalid && wready) begin
                wready <= 1'b0;
                w_latch <= 1'b1;
                captured_wdata <= wdata;
                captured_wstrb <= wstrb;
            end

            if (arvalid && !arready && !rvalid && !ar_latch) begin
                arready <= 1'b1;
            end else if (arvalid && arready) begin
                arready <= 1'b0;
                ar_latch <= 1'b1;
                captured_araddr <= araddr;
            end

            if (bvalid && bready) bvalid <= 1'b0;
            if (rvalid && rready) rvalid <= 1'b0;

            // --- 2. Cache State Machine ---
            case (state)
                S_IDLE: begin
                    // Wait until any previous response handshake has cleared
                    if (!bvalid && !rvalid) begin
                        if (ar_latch) begin
                            req_is_write <= 1'b0;
                            req_addr     <= captured_araddr;
                            state        <= S_LOOKUP;
                        end else if (aw_latch && w_latch) begin
                            req_is_write <= 1'b1;
                            req_addr     <= captured_awaddr;
                            req_wdata    <= captured_wdata;
                            req_wstrb    <= captured_wstrb;
                            state        <= S_LOOKUP;
                        end
                    end
                end

                S_LOOKUP: begin
                    // Synchronous BRAM read of tag & 32-byte line
                    line_data_reg  <= data_mem[req_index];
                    line_tag_reg   <= tag_mem[req_index];
                    line_valid_reg <= valid_bits[req_index];
                    line_dirty_reg <= dirty_bits[req_index];
                    state          <= S_CHECK;
                end

                S_CHECK: begin
                    if (cache_hit) begin
                        if (!req_is_write) begin
                            // Read Hit: return 64-bit word immediately
                            rdata    <= target_word;
                            rresp    <= 2'b00;
                            rvalid   <= 1'b1;
                            ar_latch <= 1'b0;
                            state    <= S_IDLE;
                        end else begin
                            // Write Hit: update bytes in BRAM and mark line dirty
                            data_mem[req_index]   <= updated_line;
                            dirty_bits[req_index] <= 1'b1;
                            bresp                 <= 2'b00;
                            bvalid                <= 1'b1;
                            aw_latch              <= 1'b0;
                            w_latch               <= 1'b0;
                            state                 <= S_IDLE;
                        end
                    end else begin
                        // Cache Miss: check if existing slot holds dirty data
                        if (line_valid_reg && line_dirty_reg) begin
                            ddr_req   <= 1'b1;
                            ddr_we    <= 1'b1;
                            ddr_addr  <= {line_tag_reg, req_index, 5'b00000};
                            ddr_wdata <= line_data_reg;
                            state     <= S_WB_REQ;
                        end else begin
                            ddr_req   <= 1'b1;
                            ddr_we    <= 1'b0;
                            ddr_addr  <= {req_tag, req_index, 5'b00000};
                            state     <= S_FETCH_REQ;
                        end
                    end
                end

                S_WB_REQ: begin
                    if (ddr_req && ddr_ready) begin
                        ddr_req <= 1'b0;
                        if (ddr_valid) begin
                            // Write-back finished on same cycle; start fetching new line
                            ddr_req  <= 1'b1;
                            ddr_we   <= 1'b0;
                            ddr_addr <= {req_tag, req_index, 5'b00000};
                            state    <= S_FETCH_REQ;
                        end else begin
                            state <= S_WB_WAIT;
                        end
                    end
                end

                S_WB_WAIT: begin
                    if (ddr_valid) begin
                        ddr_req  <= 1'b1;
                        ddr_we   <= 1'b0;
                        ddr_addr <= {req_tag, req_index, 5'b00000};
                        state    <= S_FETCH_REQ;
                    end
                end

                S_FETCH_REQ: begin
                    if (ddr_req && ddr_ready) begin
                        ddr_req <= 1'b0;
                        if (ddr_valid) begin
                            fetched_line <= ddr_rdata;
                            state        <= S_REFILL;
                        end else begin
                            state <= S_FETCH_WAIT;
                        end
                    end
                end

                S_FETCH_WAIT: begin
                    if (ddr_valid) begin
                        fetched_line <= ddr_rdata;
                        state        <= S_REFILL;
                    end
                end

                S_REFILL: begin
                    // Install fetched 32-byte line into cache, then re-run lookup as a guaranteed hit
                    data_mem[req_index]   <= fetched_line;
                    tag_mem[req_index]    <= req_tag;
                    valid_bits[req_index] <= 1'b1;
                    dirty_bits[req_index] <= 1'b0;
                    state                 <= S_LOOKUP;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule