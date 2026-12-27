`timescale 1ns / 1ps

module axi_vga_framebuffer #(
    parameter BASE_ADDR = 32'h4000_0000
)(
    input  wire        clk,
    input  wire        reset,
    
    // --- Port A: 64-Bit AXI4-Lite Slave (CPU Side) ---
    // Write Channels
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
    
    // Read Channels
    input  wire [31:0] araddr,
    input  wire        arvalid,
    output reg         arready,
    output wire [63:0] rdata,
    output reg  [1:0]  rresp,
    output reg         rvalid,
    input  wire        rready,
    
    // --- Port B: VGA Physical Outputs (Monitor Side) ---
    output wire [3:0]  vga_r,
    output wire [3:0]  vga_g,
    output wire [3:0]  vga_b,
    output wire        vga_hsync,
    output wire        vga_vsync
);

    // 75KB Video RAM (9,600 x 64-bit words = 320x240 @ 8-bit color)
    (* ram_style = "block" *) reg [63:0] vram [0:9599];

    integer i;
    initial begin
        for (i = 0; i < 9600; i = i + 1) vram[i] = 64'b0;
    end

    // --- 1. AXI4-Lite Channel Capture Latches ---
    reg        aw_latch;
    reg        w_latch;
    reg        ar_latch;
    reg [31:0] captured_awaddr;
    reg [63:0] captured_wdata;
    reg [7:0]  captured_wstrb;
    reg [31:0] captured_araddr;

    // Bounds checking (prevents upper-bit aliasing/wrap-around)
    wire [31:0] local_awaddr         = captured_awaddr - BASE_ADDR;
    wire [13:0] captured_write_index = local_awaddr[16:3];
    wire        valid_captured_waddr = (captured_awaddr >= BASE_ADDR) && (local_awaddr[31:3] < 29'd9600);

    wire [31:0] local_araddr         = captured_araddr - BASE_ADDR;
    wire [13:0] captured_read_index  = local_araddr[16:3];
    wire        valid_captured_raddr = (captured_araddr >= BASE_ADDR) && (local_araddr[31:3] < 29'd9600);

    // Single Port A arbitration: Write takes priority over Read on same cycle
    wire        do_axi_write = aw_latch && w_latch && !bvalid;
    wire        do_axi_read  = ar_latch && !rvalid && !do_axi_write;
    wire [13:0] port_a_addr  = do_axi_write ? captured_write_index : captured_read_index;

    // AXI4-Lite Control & Handshake Logic
    always @(posedge clk) begin
        if (reset) begin
            awready  <= 1'b0; wready  <= 1'b0; bvalid <= 1'b0; bresp <= 2'b00;
            arready  <= 1'b0; rvalid  <= 1'b0; rresp  <= 2'b00;
            aw_latch <= 1'b0; w_latch <= 1'b0; ar_latch <= 1'b0;
        end else begin
            // Write Address Channel
            if (awvalid && !awready && !bvalid && !aw_latch) begin
                awready <= 1'b1;
            end else if (awvalid && awready) begin
                awready         <= 1'b0;
                aw_latch        <= 1'b1;
                captured_awaddr <= awaddr;
            end

            // Write Data Channel
            if (wvalid && !wready && !bvalid && !w_latch) begin
                wready <= 1'b1;
            end else if (wvalid && wready) begin
                wready         <= 1'b0;
                w_latch        <= 1'b1;
                captured_wdata <= wdata;
                captured_wstrb <= wstrb;
            end

            // Read Address Channel
            if (arvalid && !arready && !rvalid && !ar_latch) begin
                arready <= 1'b1;
            end else if (arvalid && arready) begin
                arready         <= 1'b0;
                ar_latch        <= 1'b1;
                captured_araddr <= araddr;
            end

            // Commit Write Response
            if (do_axi_write) begin
                bresp    <= valid_captured_waddr ? 2'b00 : 2'b10; // OKAY or SLVERR
                bvalid   <= 1'b1;
                aw_latch <= 1'b0;
                w_latch  <= 1'b0;
            end else if (bvalid && bready) begin
                bvalid <= 1'b0;
            end

            // Commit Read Response
            if (do_axi_read) begin
                rresp    <= valid_captured_raddr ? 2'b00 : 2'b10; // OKAY or SLVERR
                rvalid   <= 1'b1;
                ar_latch <= 1'b0;
            end else if (rvalid && rready) begin
                rvalid <= 1'b0;
            end
        end
    end

    // --- 2. Pure True Dual-Port BRAM Port A (AXI Write / Read) ---
    reg [63:0] bram_rdata_a;
    always @(posedge clk) begin
        if (do_axi_write && valid_captured_waddr) begin
            if (captured_wstrb[0]) vram[port_a_addr][7:0]   <= captured_wdata[7:0];
            if (captured_wstrb[1]) vram[port_a_addr][15:8]  <= captured_wdata[15:8];
            if (captured_wstrb[2]) vram[port_a_addr][23:16] <= captured_wdata[23:16];
            if (captured_wstrb[3]) vram[port_a_addr][31:24] <= captured_wdata[31:24];
            if (captured_wstrb[4]) vram[port_a_addr][39:32] <= captured_wdata[39:32];
            if (captured_wstrb[5]) vram[port_a_addr][47:40] <= captured_wdata[47:40];
            if (captured_wstrb[6]) vram[port_a_addr][55:48] <= captured_wdata[55:48];
            if (captured_wstrb[7]) vram[port_a_addr][63:56] <= captured_wdata[63:56];
        end else if (do_axi_read && valid_captured_raddr) begin
            bram_rdata_a <= vram[port_a_addr];
        end
    end

    assign rdata = (rresp == 2'b00) ? bram_rdata_a : 64'b0;

    // --- 3. Clock Divider (100MHz -> 25MHz Enable) ---
    reg [1:0] clk_div;
    always @(posedge clk) begin
        if (reset) clk_div <= 2'b0;
        else       clk_div <= clk_div + 2'b1;
    end
    wire en_25mhz = (clk_div == 2'b11);

    // --- 4. VGA Timing Generator ---
    wire [9:0] x, y;
    wire       hsync_raw, vsync_raw, video_on_raw;

    vga_timing timing_inst (
        .clk_100mhz(clk),
        .reset(reset),
        .en_25mhz(en_25mhz),
        .hsync(hsync_raw),
        .vsync(vsync_raw),
        .video_on(video_on_raw),
        .x(x),
        .y(y)
    );

    // --- 5. Pure True Dual-Port BRAM Port B (VGA Scanout) ---
    // Pixel-doubling (320x240 -> 640x480): (Y * 256) + (Y * 64) + X
    wire [16:0] pixel_index = (y[9:1] << 8) + (y[9:1] << 6) + x[9:1];
    wire [13:0] read_index  = video_on_raw ? pixel_index[16:3] : 14'd0;
    wire [2:0]  byte_offset = pixel_index[2:0];

    reg [63:0] prefetch_word;
    always @(posedge clk) begin
        if (en_25mhz) begin
            prefetch_word <= vram[read_index];
        end
    end

    // Pipeline sync & blanking signals by 1 pixel tick to match BRAM read latency
    reg [2:0] byte_offset_q;
    reg       hsync_q, vsync_q, video_on_q;
    always @(posedge clk) begin
        if (reset) begin
            byte_offset_q <= 3'b0;
            hsync_q       <= 1'b1;
            vsync_q       <= 1'b1;
            video_on_q    <= 1'b0;
        end else if (en_25mhz) begin
            byte_offset_q <= byte_offset;
            hsync_q       <= hsync_raw;
            vsync_q       <= vsync_raw;
            video_on_q    <= video_on_raw;
        end
    end

    // Extract target 8-bit pixel from 64-bit word
    reg [7:0] current_pixel;
    always @(*) begin
        case (byte_offset_q)
            3'b000: current_pixel = prefetch_word[7:0];
            3'b001: current_pixel = prefetch_word[15:8];
            3'b010: current_pixel = prefetch_word[23:16];
            3'b011: current_pixel = prefetch_word[31:24];
            3'b100: current_pixel = prefetch_word[39:32];
            3'b101: current_pixel = prefetch_word[47:40];
            3'b110: current_pixel = prefetch_word[55:48];
            3'b111: current_pixel = prefetch_word[63:56];
        endcase
    end

    // Map 8-bit color (RRRGGGBB) to 12-bit Nexys A7 VGA pins
    assign vga_hsync = hsync_q;
    assign vga_vsync = vsync_q;
    assign vga_r     = video_on_q ? {current_pixel[7:5], 1'b0} : 4'h0;
    assign vga_g     = video_on_q ? {current_pixel[4:2], 1'b0} : 4'h0;
    assign vga_b     = video_on_q ? {current_pixel[1:0], 2'b00} : 4'h0;

endmodule