`timescale 1ns / 1ps

module l1_icache (
    input  wire         clk,
    input  wire         reset,

    // --- Upstream: CPU Instruction Fetch Interface ---
    input  wire [31:0]  pc_current,   // Current PC in IF stage
    input  wire         pc_stall_in,  // High when external stall (bus/load-use/mul/div) freezes PC
    output reg  [31:0]  instruction,  // 32-bit RISC-V instruction (NOP on stall/miss)
    output wire         ibus_stall,   // High when IF stage must wait for lookup or DDR refill

    // --- Downstream: 32-Byte Read-Only DDR Interface (To DDR Arbiter) ---
    output reg          ddr_req,      // High when requesting a 32-byte line fetch
    output reg  [31:0]  ddr_addr,     // 32-byte aligned physical address ({tag, index, 5'b0})
    input  wire         ddr_ready,    // Arbiter/DDR accepted the request
    input  wire [255:0] ddr_rdata,    // 32-byte cache line returned from DDR
    input  wire         ddr_valid     // High for 1 cycle when DDR read completes
);

    // --- Cache Storage Arrays (256 lines x 32 bytes = 8 KB) ---
    (* ram_style = "block" *) reg [255:0] data_mem [0:255];
    (* ram_style = "block" *) reg [18:0]  tag_mem  [0:255];
    reg [255:0] valid_bits; // Flip-flops so hardware reset invalidates all lines in 1 cycle

    // Performance counters for Vivado waveform verification
    reg [31:0] hit_count;
    reg [31:0] miss_count;

    integer i;
    initial begin
        for (i = 0; i < 256; i = i + 1) begin
            data_mem[i] = 256'b0;
            tag_mem[i]  = 19'b0;
        end
        valid_bits = 256'b0;
    end

    // --- FSM States ---
    localparam [1:0] S_RUN        = 2'd0,
                     S_FETCH_REQ  = 2'd1,
                     S_FETCH_WAIT = 2'd2,
                     S_REFILL     = 2'd3;

    reg [1:0]   state;

    // --- Synchronous BRAM Read Outputs & Metadata ---
    reg [255:0] line_data_reg;
    reg [18:0]  line_tag_reg;
    reg         line_valid_reg;
    reg [7:0]   fetched_index_reg;
    reg         fetched_valid;

    // --- Active Miss Tracking ---
    reg [18:0]  miss_tag;
    reg [7:0]   miss_index;
    reg [255:0] fetched_line;

    // --- Hit / Miss Detection ---
    wire [18:0] pc_tag      = pc_current[31:13];
    wire [7:0]  pc_index    = pc_current[12:5];
    wire [2:0]  pc_word_off = pc_current[4:2];

    // Confirm the BRAM output actually corresponds to pc_current's index
    wire index_match = fetched_valid && (fetched_index_reg == pc_index);
    wire tag_match   = line_valid_reg && (line_tag_reg == pc_tag);

    wire cache_hit   = (state == S_RUN) && index_match && tag_match;
    wire is_tag_miss = (state == S_RUN) && index_match && !tag_match;

    assign ibus_stall = !cache_hit;

    // Next-cycle BRAM address:
    // - On hit & running: speculatively prefetch pc_current + 4
    // - On stall or branch index mismatch: read pc_current's own index
    wire [31:0] prefetch_pc    = (pc_stall_in || !cache_hit) ? pc_current : (pc_current + 32'd4);
    wire [7:0]  prefetch_index = prefetch_pc[12:5];

    wire        mem_we   = (state == S_REFILL);
    wire [7:0]  mem_addr = mem_we ? miss_index : prefetch_index;

    // --- Single-Port WRITE_FIRST BRAM Blocks (Clean Artix-7 BRAM Inference) ---
    always @(posedge clk) begin
        if (mem_we) begin
            data_mem[mem_addr] <= fetched_line;
            line_data_reg      <= fetched_line;
        end else begin
            line_data_reg      <= data_mem[mem_addr];
        end
    end

    always @(posedge clk) begin
        if (mem_we) begin
            tag_mem[mem_addr] <= miss_tag;
            line_tag_reg      <= miss_tag;
        end else begin
            line_tag_reg      <= tag_mem[mem_addr];
        end
    end

    // --- 8-to-1 Instruction Word Multiplexer (NOP when stalled) ---
    always @(*) begin
        if (!cache_hit) begin
            instruction = 32'h0000_0013; // ADDI x0, x0, 0 (NOP)
        end else begin
            case (pc_word_off)
                3'd0: instruction = line_data_reg[31:0];
                3'd1: instruction = line_data_reg[63:32];
                3'd2: instruction = line_data_reg[95:64];
                3'd3: instruction = line_data_reg[127:96];
                3'd4: instruction = line_data_reg[159:128];
                3'd5: instruction = line_data_reg[191:160];
                3'd6: instruction = line_data_reg[223:192];
                3'd7: instruction = line_data_reg[255:224];
            endcase
        end
    end

    // --- Cache Controller FSM ---
    always @(posedge clk) begin
        if (reset) begin
            state             <= S_RUN;
            valid_bits        <= 256'b0;
            line_valid_reg    <= 1'b0;
            fetched_index_reg <= 8'b0;
            fetched_valid     <= 1'b0;
            ddr_req           <= 1'b0;
            ddr_addr          <= 32'b0;
            miss_tag          <= 19'b0;
            miss_index        <= 8'b0;
            fetched_line      <= 256'b0;
            hit_count         <= 32'd0;
            miss_count        <= 32'd0;
        end else begin
            case (state)
                S_RUN: begin
                    line_valid_reg    <= valid_bits[prefetch_index];
                    fetched_index_reg <= prefetch_index;
                    fetched_valid     <= 1'b1;

                    if (cache_hit && !pc_stall_in) begin
                        hit_count <= hit_count + 32'd1;
                    end else if (is_tag_miss) begin
                        miss_count <= miss_count + 32'd1;
                        ddr_req    <= 1'b1;
                        ddr_addr   <= {pc_tag, pc_index, 5'b00000};
                        miss_tag   <= pc_tag;
                        miss_index <= pc_index;
                        state      <= S_FETCH_REQ;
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
                    valid_bits[miss_index] <= 1'b1;
                    line_valid_reg         <= 1'b1;
                    fetched_index_reg      <= miss_index;
                    fetched_valid          <= 1'b1;
                    state                  <= S_RUN;
                end

                default: state <= S_RUN;
            endcase
        end
    end

endmodule