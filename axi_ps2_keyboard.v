module axi_ps2_keyboard #(
    parameter BASE_ADDR = 32'h8000_0000
)(
    input  wire        clk,
    input  wire        reset,
    
    // --- PS/2 Physical Pins ---
    input  wire        ps2_clk,
    input  wire        ps2_data,
    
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
    // 1. PS/2 Synchronization & Edge Detection
    // =========================================================================
    reg [2:0] ps2c_sync;
    reg [1:0] ps2d_sync;

    always @(posedge clk) begin
        if (reset) begin
            ps2c_sync <= 3'b111;
            ps2d_sync <= 2'b11;
        end else begin
            ps2c_sync <= {ps2c_sync[1:0], ps2_clk};
            ps2d_sync <= {ps2d_sync[0], ps2_data};
        end
    end

    wire ps2c_falling_edge = (ps2c_sync[2:1] == 2'b10);


    // =========================================================================
    // 2. PS/2 Deserialization & Protocol Validation
    // =========================================================================
    reg [3:0]  bit_count;
    reg [10:0] shift_reg;
    reg [7:0]  raw_scan_code;
    reg        raw_valid;

    always @(posedge clk) begin
        if (reset) begin
            bit_count <= 0;
            shift_reg <= 0;
            raw_scan_code <= 0;
            raw_valid <= 0;
        end else begin
            raw_valid <= 1'b0; // Default to 0, pulses high for 1 cycle on valid frame

            if (ps2c_falling_edge) begin
                shift_reg <= {ps2d_sync[1], shift_reg[10:1]};
                
                if (bit_count == 10) begin
                    // Validate Protocol: Start (0), Stop (1), and Odd Parity (XOR sum == 1)
                    if (shift_reg[1] == 1'b0 && ps2d_sync[1] == 1'b1 && (^shift_reg[10:2] == 1'b1)) begin
                        raw_scan_code <= shift_reg[9:2];
                        raw_valid     <= 1'b1;
                    end
                    bit_count <= 0;
                end else begin
                    bit_count <= bit_count + 1;
                end
            end
        end
    end


    // =========================================================================
    // 3. Prefix State Machine & 16-Deep Event FIFO
    // =========================================================================
    reg [9:0] fifo [0:15]; // Stores: {is_extended, is_released, scan_code[7:0]}
    reg [3:0] fifo_head;
    reg [3:0] fifo_tail;
    reg [4:0] fifo_count;

    reg is_ext;
    reg is_rel;

    wire fifo_push = raw_valid && (raw_scan_code != 8'hE0) && (raw_scan_code != 8'hF0) && (fifo_count < 16);
    wire fifo_pop  = arvalid && arready && (fifo_count > 0);

    always @(posedge clk) begin
        if (reset) begin
            is_ext     <= 0;
            is_rel     <= 0;
            fifo_head  <= 0;
            fifo_tail  <= 0;
            fifo_count <= 0;
        end else begin
            // Track Prefixes
            if (raw_valid) begin
                if (raw_scan_code == 8'hE0) begin
                    is_ext <= 1'b1;
                end else if (raw_scan_code == 8'hF0) begin
                    is_rel <= 1'b1;
                end else begin
                    // Actual keystroke arrived: Push to FIFO and clear prefixes
                    if (fifo_count < 16) begin
                        fifo[fifo_head] <= {is_ext, is_rel, raw_scan_code};
                        fifo_head <= fifo_head + 1;
                    end
                    is_ext <= 1'b0;
                    is_rel <= 1'b0;
                end
            end

            // Manage FIFO Count securely during simultaneous read/write
            case ({fifo_push, fifo_pop})
                2'b10: fifo_count <= fifo_count + 1;
                2'b01: fifo_count <= fifo_count - 1;
                default: fifo_count <= fifo_count; // 11 or 00 yields no net change
            endcase

            if (fifo_pop) fifo_tail <= fifo_tail + 1;
        end
    end


    // =========================================================================
    // 4. AXI4-Lite Decoupled Write Channel (Read-Only Peripheral)
    // =========================================================================
    reg aw_latch;
    reg w_latch;

    always @(posedge clk) begin
        if (reset) begin
            awready <= 0; wready <= 0; bvalid <= 0; bresp <= 2'b00;
            aw_latch <= 0; w_latch <= 0;
        end else begin
            if (awvalid && !awready && !bvalid && !aw_latch) awready <= 1;
            else if (awvalid && awready) begin awready <= 0; aw_latch <= 1; end

            if (wvalid && !wready && !bvalid && !w_latch) wready <= 1;
            else if (wvalid && wready) begin wready <= 0; w_latch <= 1; end
            
            if (aw_latch && w_latch && !bvalid) begin
                bvalid  <= 1;
                bresp   <= 2'b00; // OKAY
                aw_latch <= 0; w_latch  <= 0;
            end
            
            if (bvalid && bready) bvalid <= 0;
        end
    end


    // =========================================================================
    // 5. AXI4-Lite Read Channel (FIFO Pop)
    // =========================================================================
    always @(posedge clk) begin
        if (reset) begin
            arready <= 0; rvalid <= 0; rresp <= 2'b00; rdata <= 64'b0;
        end else begin
            arready <= arvalid && !arready && !rvalid;
            
            if (arvalid && arready) begin
                if (fifo_count > 0) begin
                    // Payload format: [31] Valid | [30:10] Zeros | [9] Ext | [8] Rel | [7:0] Code
                    rdata <= {32'b0, 1'b1, 21'b0, fifo[fifo_tail]}; 
                end else begin
                    rdata <= 64'b0; // Valid bit is 0 if FIFO is empty
                end
                rresp <= 2'b00; // OKAY
                rvalid <= 1;
                arready <= 0;
            end
            
            if (rvalid && rready) rvalid <= 0;
        end
    end

endmodule