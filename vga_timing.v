module vga_timing (
    input  wire       clk_100mhz,
    input  wire       reset,
    input  wire       en_25mhz,
    output reg        hsync,
    output reg        vsync,
    output reg        video_on,
    output reg  [9:0] x,
    output reg  [9:0] y
);
    // 640x480 @ 60Hz Industry Standard Timings
    localparam H_DISPLAY = 640;
    localparam H_FRONT   = 16;
    localparam H_SYNC    = 96;
    localparam H_TOTAL   = 800;

    localparam V_DISPLAY = 480;
    localparam V_FRONT   = 10;
    localparam V_SYNC    = 2;
    localparam V_TOTAL   = 525;

    always @(posedge clk_100mhz) begin
        if (reset) begin
            x <= 0;
            y <= 0;
            hsync <= 1;
            vsync <= 1;
            video_on <= 0;
        end else if (en_25mhz) begin // ONLY update counters when en_25mhz is high
            if (x == H_TOTAL - 1) begin
                x <= 0;
                if (y == V_TOTAL - 1) y <= 0;
                else y <= y + 1;
            end else begin
                x <= x + 1;
            end
            
            // Sync pulses are active low for 640x480
            hsync <= ~(x >= (H_DISPLAY + H_FRONT) && x < (H_DISPLAY + H_FRONT + H_SYNC));
            vsync <= ~(y >= (V_DISPLAY + V_FRONT) && y < (V_DISPLAY + V_FRONT + V_SYNC));
            video_on <= (x < H_DISPLAY) && (y < V_DISPLAY);
        end
    end
endmodule