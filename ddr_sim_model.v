`timescale 1ns / 1ps

module ddr_sim_model #(
    parameter LATENCY    = 25,     // Simulated DRAM latency in clock cycles
    parameter MEM_LINES  = 16384,  // 16,384 x 32-byte lines = 512 KB simulated DRAM
    parameter PROG_WORDS = 4096,   // 4,096 x 32-bit words = 16 KB program image (must be a multiple of 8)
    parameter HEX_FILE   = "/home/soham/simd_extension_src/programs/mem_test.hex"
)(
    input  wire         clk,
    input  wire         reset,
    // --- 32-Byte Cache-Line Interface (Matches l1_cache.v & ddr_arbiter.v) ---
    input  wire         ddr_req,
    input  wire         ddr_we,      // 1 = Write-back 32B line, 0 = Read 32B line
    input  wire [31:0]  ddr_addr,    // 32-byte aligned address
    input  wire [255:0] ddr_wdata,
    output reg          ddr_ready,
    output reg  [255:0] ddr_rdata,
    output reg          ddr_valid
);
//cc
    reg [255:0] mem [0:MEM_LINES-1];
    reg [31:0]  prog_mem [0:PROG_WORDS-1];
    integer i;

    initial begin
        // 1. Zero out the entire 512 KB DDR array
        for (i = 0; i < MEM_LINES; i = i + 1) begin
            mem[i] = 256'b0;
        end

        // 2. Pre-fill program region with RISC-V NOPs and load 32-bit hex image
        for (i = 0; i < PROG_WORDS; i = i + 1) begin
            prog_mem[i] = 32'h0000_0013; // ADDI x0, x0, 0 (Standard NOP)
        end
        $readmemh(HEX_FILE, prog_mem);

        // 3. Pack 8 little-endian 32-bit words into each 256-bit cache line
        //    word 0 -> [31:0] (PC + 0x00) ... word 7 -> [255:224] (PC + 0x1C)
        for (i = 0; i < (PROG_WORDS / 8); i = i + 1) begin
            mem[i] = {
                prog_mem[i*8 + 7],
                prog_mem[i*8 + 6],
                prog_mem[i*8 + 5],
                prog_mem[i*8 + 4],
                prog_mem[i*8 + 3],
                prog_mem[i*8 + 2],
                prog_mem[i*8 + 1],
                prog_mem[i*8 + 0]
            };
        end
    end

    localparam S_IDLE = 1'b0,
               S_WAIT = 1'b1;

    reg         state;
    reg         latched_we;
    reg [13:0]  latched_line_idx;
    reg [255:0] latched_wdata;
    reg [7:0]   wait_cnt;

    always @(posedge clk) begin
        if (reset) begin
            state     <= S_IDLE;
            ddr_ready <= 1'b1;
            ddr_rdata <= 256'b0;
            ddr_valid <= 1'b0;
            wait_cnt  <= 8'd0;
        end else begin
            ddr_valid <= 1'b0;

            case (state)
                S_IDLE: begin
                    ddr_ready <= 1'b1;
                    if (ddr_req && ddr_ready) begin
                        latched_we       <= ddr_we;
                        latched_line_idx <= ddr_addr[18:5]; // 32-byte line index (0x8000_0000 -> 0)
                        latched_wdata    <= ddr_wdata;
                        ddr_ready        <= 1'b0;
                        wait_cnt         <= (LATENCY > 0) ? (LATENCY[7:0] - 8'd1) : 8'd0;
                        state            <= S_WAIT;
                    end
                end

                S_WAIT: begin
                    if (wait_cnt == 8'd0) begin
                        if (latched_we) begin
                            mem[latched_line_idx] <= latched_wdata;
                        end else begin
                            ddr_rdata <= mem[latched_line_idx];
                        end
                        ddr_valid <= 1'b1;
                        ddr_ready <= 1'b1;
                        state     <= S_IDLE;
                    end else begin
                        wait_cnt <= wait_cnt - 8'd1;
                    end
                end
            endcase
        end
    end

endmodule