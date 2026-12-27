`timescale 1ns / 1ps

module axi_interconnect (
    // --- Master Port (From CPU Data AXI4-Lite Master) ---
    input  wire [31:0] s_awaddr,  input  wire        s_awvalid, output wire        s_awready,
    input  wire [63:0] s_wdata,   input  wire [7:0]  s_wstrb,   input  wire        s_wvalid,  output wire        s_wready,
    output wire [1:0]  s_bresp,   output wire        s_bvalid,  input  wire        s_bready,
    input  wire [31:0] s_araddr,  input  wire        s_arvalid, output wire        s_arready,
    output wire [63:0] s_rdata,   output wire [1:0]  s_rresp,   output wire        s_rvalid,  input  wire        s_rready,

    // --- Slave 0: Unified DDR2 RAM via L1 D-Cache (0x8000_0000 - 0x8FFF_FFFF) ---
    output wire [31:0] m0_awaddr, output wire        m0_awvalid, input  wire        m0_awready,
    output wire [63:0] m0_wdata,  output wire [7:0]  m0_wstrb,   output wire        m0_wvalid,  input  wire        m0_wready,
    input  wire [1:0]  m0_bresp,  input  wire        m0_bvalid,  output wire        m0_bready,
    output wire [31:0] m0_araddr, output wire        m0_arvalid, input  wire        m0_arready,
    input  wire [63:0] m0_rdata,  input  wire [1:0]  m0_rresp,   input  wire        m0_rvalid,  output wire        m0_rready,

    // --- Slave 1: VGA Framebuffer (0x4000_0000 - 0x4FFF_FFFF) ---
    output wire [31:0] m1_awaddr, output wire        m1_awvalid, input  wire        m1_awready,
    output wire [63:0] m1_wdata,  output wire [7:0]  m1_wstrb,   output wire        m1_wvalid,  input  wire        m1_wready,
    input  wire [1:0]  m1_bresp,  input  wire        m1_bvalid,  output wire        m1_bready,
    output wire [31:0] m1_araddr, output wire        m1_arvalid, input  wire        m1_arready,
    input  wire [63:0] m1_rdata,  input  wire [1:0]  m1_rresp,   input  wire        m1_rvalid,  output wire        m1_rready,

    // --- Slave 2: PS/2 Keyboard (0x1000_0000 - 0x1000_0FFF) ---
    output wire [31:0] m2_awaddr, output wire        m2_awvalid, input  wire        m2_awready,
    output wire [63:0] m2_wdata,  output wire [7:0]  m2_wstrb,   output wire        m2_wvalid,  input  wire        m2_wready,
    input  wire [1:0]  m2_bresp,  input  wire        m2_bvalid,  output wire        m2_bready,
    output wire [31:0] m2_araddr, output wire        m2_arvalid, input  wire        m2_arready,
    input  wire [63:0] m2_rdata,  input  wire [1:0]  m2_rresp,   input  wire        m2_rvalid,  output wire        m2_rready,

    // --- Slave 3: Hardware Timer (0x1000_1000 - 0x1000_1FFF) ---
    output wire [31:0] m3_awaddr, output wire        m3_awvalid, input  wire        m3_awready,
    output wire [63:0] m3_wdata,  output wire [7:0]  m3_wstrb,   output wire        m3_wvalid,  input  wire        m3_wready,
    input  wire [1:0]  m3_bresp,  input  wire        m3_bvalid,  output wire        m3_bready,
    output wire [31:0] m3_araddr, output wire        m3_arvalid, input  wire        m3_arready,
    input  wire [63:0] m3_rdata,  input  wire [1:0]  m3_rresp,   input  wire        m3_rvalid,  output wire        m3_rready
);

    localparam [1:0] AXI_DECERR = 2'b11;

    // --- Explicit Address Decoding (Princeton Memory Map) ---
    wire sel_ram_w = (s_awaddr[31:28] == 4'h8);     // 0x8000_0000 (Unified DDR2)
    wire sel_ram_r = (s_araddr[31:28] == 4'h8);

    wire sel_vga_w = (s_awaddr[31:28] == 4'h4);     // 0x4000_0000 (VGA Framebuffer)
    wire sel_vga_r = (s_araddr[31:28] == 4'h4);

    wire sel_key_w = (s_awaddr[31:12] == 20'h10000); // 0x1000_0000 (PS/2 Keyboard)
    wire sel_key_r = (s_araddr[31:12] == 20'h10000);

    wire sel_tim_w = (s_awaddr[31:12] == 20'h10001); // 0x1000_1000 (Hardware Timer)
    wire sel_tim_r = (s_araddr[31:12] == 20'h10001);

    // --- Broadcast Address & Write Data ---
    assign m0_awaddr = s_awaddr; assign m0_wdata = s_wdata; assign m0_wstrb = s_wstrb;
    assign m1_awaddr = s_awaddr; assign m1_wdata = s_wdata; assign m1_wstrb = s_wstrb;
    assign m2_awaddr = s_awaddr; assign m2_wdata = s_wdata; assign m2_wstrb = s_wstrb;
    assign m3_awaddr = s_awaddr; assign m3_wdata = s_wdata; assign m3_wstrb = s_wstrb;

    assign m0_araddr = s_araddr;
    assign m1_araddr = s_araddr;
    assign m2_araddr = s_araddr;
    assign m3_araddr = s_araddr;

    // --- Demultiplex Valid Signals ---
    assign m0_awvalid = s_awvalid & sel_ram_w;
    assign m1_awvalid = s_awvalid & sel_vga_w;
    assign m2_awvalid = s_awvalid & sel_key_w;
    assign m3_awvalid = s_awvalid & sel_tim_w;

    assign m0_wvalid  = s_wvalid & sel_ram_w;
    assign m1_wvalid  = s_wvalid & sel_vga_w;
    assign m2_wvalid  = s_wvalid & sel_key_w;
    assign m3_wvalid  = s_wvalid & sel_tim_w;

    assign m0_arvalid = s_arvalid & sel_ram_r;
    assign m1_arvalid = s_arvalid & sel_vga_r;
    assign m2_arvalid = s_arvalid & sel_key_r;
    assign m3_arvalid = s_arvalid & sel_tim_r;

    // --- Multiplex Write Responses (Unmapped -> Immediate DECERR, prevents bus hang) ---
    assign s_awready = sel_ram_w ? m0_awready :
                       sel_vga_w ? m1_awready :
                       sel_key_w ? m2_awready :
                       sel_tim_w ? m3_awready : 1'b1;

    assign s_wready  = sel_ram_w ? m0_wready :
                       sel_vga_w ? m1_wready :
                       sel_key_w ? m2_wready :
                       sel_tim_w ? m3_wready : 1'b1;

    assign s_bresp   = sel_ram_w ? m0_bresp :
                       sel_vga_w ? m1_bresp :
                       sel_key_w ? m2_bresp :
                       sel_tim_w ? m3_bresp : AXI_DECERR;

    assign s_bvalid  = sel_ram_w ? m0_bvalid :
                       sel_vga_w ? m1_bvalid :
                       sel_key_w ? m2_bvalid :
                       sel_tim_w ? m3_bvalid : 1'b1;

    // --- Multiplex Read Responses (Unmapped -> Zero data + DECERR, prevents bus hang) ---
    assign s_arready = sel_ram_r ? m0_arready :
                       sel_vga_r ? m1_arready :
                       sel_key_r ? m2_arready :
                       sel_tim_r ? m3_arready : 1'b1;

    assign s_rdata   = sel_ram_r ? m0_rdata :
                       sel_vga_r ? m1_rdata :
                       sel_key_r ? m2_rdata :
                       sel_tim_r ? m3_rdata : 64'b0;

    assign s_rresp   = sel_ram_r ? m0_rresp :
                       sel_vga_r ? m1_rresp :
                       sel_key_r ? m2_rresp :
                       sel_tim_r ? m3_rresp : AXI_DECERR;

    assign s_rvalid  = sel_ram_r ? m0_rvalid :
                       sel_vga_r ? m1_rvalid :
                       sel_key_r ? m2_rvalid :
                       sel_tim_r ? m3_rvalid : 1'b1;

    // --- Demultiplex Ready Acks ---
    assign m0_bready = s_bready & sel_ram_w;
    assign m1_bready = s_bready & sel_vga_w;
    assign m2_bready = s_bready & sel_key_w;
    assign m3_bready = s_bready & sel_tim_w;

    assign m0_rready = s_rready & sel_ram_r;
    assign m1_rready = s_rready & sel_vga_r;
    assign m2_rready = s_rready & sel_key_r;
    assign m3_rready = s_rready & sel_tim_r;

endmodule