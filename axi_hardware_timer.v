module axi_hardware_timer #(
    parameter BASE_ADDR = 32'h8000_0008
)(
    input  wire        clk,
    input  wire        reset,
    
    // --- 64-Bit AXI4-Lite Slave Interface ---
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

    // =========================================================================
    // 1. The 64-bit Free-Running Counter
    // =========================================================================
    reg [63:0] mtime;
    reg aw_latch;
    reg w_latch;

    always @(posedge clk) begin
        if (reset) begin
            mtime <= 64'b0;
        end else begin
            mtime <= mtime + 1'b1;
        end
    end

    // =========================================================================
    // 2. AXI4-Lite Slave Interface
    // =========================================================================
    
    // --- Write Channel (Read-Only Peripheral) ---
    always @(posedge clk) begin
        if (reset) begin
            awready <= 0; wready <= 0; bvalid <= 0; bresp <= 2'b00;
            aw_latch <= 0; w_latch <= 0;
        end else begin
            // 1. Accept Address
            if (awvalid && !awready && !bvalid && !aw_latch) begin
                awready <= 1;
            end else if (awvalid && awready) begin
                awready <= 0;
                aw_latch <= 1;
            end

            // 2. Accept Data
            if (wvalid && !wready && !bvalid && !w_latch) begin
                wready <= 1;
            end else if (wvalid && wready) begin
                wready <= 0;
                w_latch <= 1;
            end
            
            // 3. Assert Response (Discard payload)
            if (aw_latch && w_latch && !bvalid) begin
                bvalid  <= 1;
                bresp   <= 2'b00; // OKAY
                aw_latch <= 0; 
                w_latch  <= 0;
            end
            
            // 4. Hold Response
            if (bvalid && bready) bvalid <= 0;
        end
    end

    // --- Read Channel ---
    always @(posedge clk) begin
        if (reset) begin
            arready <= 0; rvalid <= 0; rresp <= 2'b00; rdata <= 64'b0;
        end else begin
            arready <= arvalid && !arready && !rvalid;
            
            if (arvalid && arready) begin
                rdata <= mtime; // Instantly capture the current counter value
                rresp <= 2'b00; // OKAY
                rvalid <= 1;
                arready <= 0;
            end
            
            if (rvalid && rready) rvalid <= 0;
        end
    end

endmodule