`timescale 1ns / 1ps

module axi_slave_mem (
    input wire clk,
    input wire reset,
    
    input  wire [31:0] awaddr,
    input  wire        awvalid,
    output reg         awready,
    
    input  wire [63:0] wdata,
    input  wire [7:0]  wstrb,
    input  wire        wvalid,
    output reg         wready,
    
    output reg  [1:0]  bresp,
    output reg         bvalid,
    input  wire        bready,
    
    input  wire [31:0] araddr,
    input  wire        arvalid,
    output reg         arready,
    
    output reg  [63:0] rdata,
    output reg  [1:0]  rresp,
    output reg         rvalid,
    input  wire        rready
);
    // 4KB memory array (512 x 64-bit words)
    reg [63:0] mem [0:511]; 
    integer i;

    reg aw_latch;
    reg w_latch;
    reg [31:0] captured_awaddr;
    reg [63:0] captured_wdata;
    reg [7:0]  captured_wstrb;


    // Zero out memory and signals to prevent simulation Xs
    initial begin
        for (i = 0; i < 512; i = i + 1) mem[i] = 64'b0;
        awready = 0; wready = 0; bvalid = 0;
        arready = 0; rvalid = 0; rdata = 64'b0;
        bresp = 2'b00; rresp = 2'b00;
    end
    always @(posedge clk) begin
        // Fully Synchronous Reset applied to all control signals
        if (reset) begin
            awready <= 0; wready <= 0; bvalid <= 0; bresp <= 2'b00;
            arready <= 0; rvalid <= 0; rdata <= 64'b0; rresp <= 2'b00;
            aw_latch <= 0; w_latch <= 0;
        end else begin
            // --- Independent Write Channel Handshakes ---
            
            // 1. Accept Address
            if (awvalid && !awready && !bvalid && !aw_latch) begin
                awready <= 1;
            end else if (awvalid && awready) begin
                awready <= 0;
                aw_latch <= 1;
                captured_awaddr <= awaddr;
            end

            // 2. Accept Data
            if (wvalid && !wready && !bvalid && !w_latch) begin
                wready <= 1;
            end else if (wvalid && wready) begin
                wready <= 0;
                w_latch <= 1;
                captured_wdata <= wdata;
                captured_wstrb <= wstrb;
            end
            
            // 3. Commit Write and Assert Response
            if (aw_latch && w_latch && !bvalid) begin
                if (captured_wstrb[0]) mem[captured_awaddr[11:3]][7:0]   <= captured_wdata[7:0];
                if (captured_wstrb[1]) mem[captured_awaddr[11:3]][15:8]  <= captured_wdata[15:8];
                if (captured_wstrb[2]) mem[captured_awaddr[11:3]][23:16] <= captured_wdata[23:16];
                if (captured_wstrb[3]) mem[captured_awaddr[11:3]][31:24] <= captured_wdata[31:24];
                if (captured_wstrb[4]) mem[captured_awaddr[11:3]][39:32] <= captured_wdata[39:32];
                if (captured_wstrb[5]) mem[captured_awaddr[11:3]][47:40] <= captured_wdata[47:40];
                if (captured_wstrb[6]) mem[captured_awaddr[11:3]][55:48] <= captured_wdata[55:48];
                if (captured_wstrb[7]) mem[captured_awaddr[11:3]][63:56] <= captured_wdata[63:56];
                
                bvalid  <= 1;
                bresp   <= 2'b00; // OKAY
                aw_latch <= 0; 
                w_latch  <= 0;
            end
            
            // 4. Hold Response until Master accepts
            if (bvalid && bready) bvalid <= 0;

            // --- Read Channel (Keep existing code) ---
            arready <= arvalid && !arready && !rvalid;
            if (arvalid && arready) begin
                rdata   <= mem[araddr[11:3]];
                rvalid  <= 1;
                arready <= 0;
            end
            if (rvalid && rready) rvalid <= 0;
        end
    end
endmodule