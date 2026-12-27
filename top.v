`timescale 1ns / 1ps

module top (
    input  wire        CLK100MHZ,
    input  wire        CPU_RESETN, // Active low reset button on Nexys A7
    output wire [15:0] LED,

    // VGA Physical Pins
    output wire [3:0]  VGA_R,
    output wire [3:0]  VGA_G,
    output wire [3:0]  VGA_B,
    output wire        VGA_HS,
    output wire        VGA_VS,

    // PS/2 Keyboard Physical Pins
    input  wire        PS2_CLK,
    input  wire        PS2_DATA,

    // DDR2 Physical Pins (Constrained automatically by MIG's internal .xdc)
    inout  wire [15:0] ddr2_dq,
    inout  wire [1:0]  ddr2_dqs_n,
    inout  wire [1:0]  ddr2_dqs_p,
    output wire [12:0] ddr2_addr,
    output wire [2:0]  ddr2_ba,
    output wire        ddr2_ras_n,
    output wire        ddr2_cas_n,
    output wire        ddr2_we_n,
    output wire [0:0]  ddr2_ck_p,
    output wire [0:0]  ddr2_ck_n,
    output wire [0:0]  ddr2_cke,
    output wire [0:0]  ddr2_cs_n,
    output wire [1:0]  ddr2_dm,
    output wire [0:0]  ddr2_odt
);

    // System Clock & Reset (100 MHz SoC Domain)
    wire soc_clk;
    wire soc_reset;

    // Instruction Fetch Bus between CPU and L1 I-Cache
    wire [31:0] cpu_if_pc;
    wire        cpu_if_pc_stall;
    wire [31:0] cpu_if_instruction;
    wire        cpu_ibus_stall;

    // AXI Bus from CPU to Interconnect
    wire [31:0] cpu_awaddr, cpu_araddr;
    wire [63:0] cpu_wdata, cpu_rdata;
    wire [7:0]  cpu_wstrb;
    wire [1:0]  cpu_bresp, cpu_rresp;
    wire cpu_awvalid, cpu_awready, cpu_wvalid, cpu_wready, cpu_bvalid, cpu_bready;
    wire cpu_arvalid, cpu_arready, cpu_rvalid, cpu_rready;

    // AXI Bus from Interconnect Slave 0 to L1 Data Cache
    wire [31:0] ram_awaddr, ram_araddr;
    wire [63:0] ram_wdata, ram_rdata;
    wire [7:0]  ram_wstrb;
    wire [1:0]  ram_bresp, ram_rresp;
    wire ram_awvalid, ram_awready, ram_wvalid, ram_wready, ram_bvalid, ram_bready;
    wire ram_arvalid, ram_arready, ram_rvalid, ram_rready;

    // D-Cache <-> DDR Arbiter Wires (256-bit)
    wire         dc_ddr_req;
    wire         dc_ddr_we;
    wire [31:0]  dc_ddr_addr;
    wire [255:0] dc_ddr_wdata;
    wire         dc_ddr_ready;
    wire [255:0] dc_ddr_rdata;
    wire         dc_ddr_valid;

    // I-Cache <-> DDR Arbiter Wires (256-bit, Read-Only)
    wire         ic_ddr_req;
    wire [31:0]  ic_ddr_addr;
    wire         ic_ddr_ready;
    wire [255:0] ic_ddr_rdata;
    wire         ic_ddr_valid;

    // Shared DDR Arbiter <-> DDR Backend Wires (256-bit)
    wire         ddr_req;
    wire         ddr_we;
    wire [31:0]  ddr_addr;
    wire [255:0] ddr_wdata;
    wire         ddr_ready;
    wire [255:0] ddr_rdata;
    wire         ddr_valid;

    // AXI Bus from Interconnect Slave 1 to VGA Framebuffer
    wire [31:0] vga_awaddr, vga_araddr;
    wire [63:0] vga_wdata, vga_rdata;
    wire [7:0]  vga_wstrb;
    wire [1:0]  vga_bresp, vga_rresp;
    wire vga_awvalid, vga_awready, vga_wvalid, vga_wready, vga_bvalid, vga_bready;
    wire vga_arvalid, vga_arready, vga_rvalid, vga_rready;

    // AXI Bus from Interconnect Slave 2 to PS/2 Keyboard
    wire [31:0] key_awaddr, key_araddr;
    wire [63:0] key_wdata, key_rdata;
    wire [7:0]  key_wstrb;
    wire [1:0]  key_bresp, key_rresp;
    wire key_awvalid, key_awready, key_wvalid, key_wready, key_bvalid, key_bready;
    wire key_arvalid, key_arready, key_rvalid, key_rready;

    // AXI Bus from Interconnect Slave 3 to Hardware Timer
    wire [31:0] tim_awaddr, tim_araddr;
    wire [63:0] tim_wdata, tim_rdata;
    wire [7:0]  tim_wstrb;
    wire [1:0]  tim_bresp, tim_rresp;
    wire tim_awvalid, tim_awready, tim_wvalid, tim_wready, tim_bvalid, tim_bready;
    wire tim_arvalid, tim_arready, tim_rvalid, tim_rready;

    // 1. The CPU
    proc rv64_cpu (
        .clk(soc_clk), .reset(soc_reset), .led(LED),

        // Instruction Cache Interface
        .if_pc(cpu_if_pc),
        .if_pc_stall(cpu_if_pc_stall),
        .if_instruction(cpu_if_instruction),
        .ibus_stall(cpu_ibus_stall),

        // Data AXI4-Lite Master Interface
        .m_axi_awaddr(cpu_awaddr), .m_axi_awvalid(cpu_awvalid), .m_axi_awready(cpu_awready),
        .m_axi_wdata(cpu_wdata), .m_axi_wstrb(cpu_wstrb), .m_axi_wvalid(cpu_wvalid), .m_axi_wready(cpu_wready),
        .m_axi_bresp(cpu_bresp), .m_axi_bvalid(cpu_bvalid), .m_axi_bready(cpu_bready),
        .m_axi_araddr(cpu_araddr), .m_axi_arvalid(cpu_arvalid), .m_axi_arready(cpu_arready),
        .m_axi_rdata(cpu_rdata), .m_axi_rresp(cpu_rresp), .m_axi_rvalid(cpu_rvalid), .m_axi_rready(cpu_rready)
    );

    // 2. The Interconnect
    axi_interconnect router (
        .s_awaddr(cpu_awaddr), .s_awvalid(cpu_awvalid), .s_awready(cpu_awready),
        .s_wdata(cpu_wdata), .s_wstrb(cpu_wstrb), .s_wvalid(cpu_wvalid), .s_wready(cpu_wready),
        .s_bresp(cpu_bresp), .s_bvalid(cpu_bvalid), .s_bready(cpu_bready),
        .s_araddr(cpu_araddr), .s_arvalid(cpu_arvalid), .s_arready(cpu_arready),
        .s_rdata(cpu_rdata), .s_rresp(cpu_rresp), .s_rvalid(cpu_rvalid), .s_rready(cpu_rready),

        .m0_awaddr(ram_awaddr), .m0_awvalid(ram_awvalid), .m0_awready(ram_awready),
        .m0_wdata(ram_wdata), .m0_wstrb(ram_wstrb), .m0_wvalid(ram_wvalid), .m0_wready(ram_wready),
        .m0_bresp(ram_bresp), .m0_bvalid(ram_bvalid), .m0_bready(ram_bready),
        .m0_araddr(ram_araddr), .m0_arvalid(ram_arvalid), .m0_arready(ram_arready),
        .m0_rdata(ram_rdata), .m0_rresp(ram_rresp), .m0_rvalid(ram_rvalid), .m0_rready(ram_rready),

        .m1_awaddr(vga_awaddr), .m1_awvalid(vga_awvalid), .m1_awready(vga_awready),
        .m1_wdata(vga_wdata), .m1_wstrb(vga_wstrb), .m1_wvalid(vga_wvalid), .m1_wready(vga_wready),
        .m1_bresp(vga_bresp), .m1_bvalid(vga_bvalid), .m1_bready(vga_bready),
        .m1_araddr(vga_araddr), .m1_arvalid(vga_arvalid), .m1_arready(vga_arready),
        .m1_rdata(vga_rdata), .m1_rresp(vga_rresp), .m1_rvalid(vga_rvalid), .m1_rready(vga_rready),

        .m2_awaddr(key_awaddr), .m2_awvalid(key_awvalid), .m2_awready(key_awready),
        .m2_wdata(key_wdata), .m2_wstrb(key_wstrb), .m2_wvalid(key_wvalid), .m2_wready(key_wready),
        .m2_bresp(key_bresp), .m2_bvalid(key_bvalid), .m2_bready(key_bready),
        .m2_araddr(key_araddr), .m2_arvalid(key_arvalid), .m2_arready(key_arready),
        .m2_rdata(key_rdata), .m2_rresp(key_rresp), .m2_rvalid(key_rvalid), .m2_rready(key_rready),

        .m3_awaddr(tim_awaddr), .m3_awvalid(tim_awvalid), .m3_awready(tim_awready),
        .m3_wdata(tim_wdata), .m3_wstrb(tim_wstrb), .m3_wvalid(tim_wvalid), .m3_wready(tim_wready),
        .m3_bresp(tim_bresp), .m3_bvalid(tim_bvalid), .m3_bready(tim_bready),
        .m3_araddr(tim_araddr), .m3_arvalid(tim_arvalid), .m3_arready(tim_arready),
        .m3_rdata(tim_rdata), .m3_rresp(tim_rresp), .m3_rvalid(tim_rvalid), .m3_rready(tim_rready)
    );

    // 3A. 8KB Direct-Mapped L1 Instruction Cache (Read-Only)
    l1_icache icache_inst (
        .clk(soc_clk),
        .reset(soc_reset),
        .pc_current(cpu_if_pc),
        .pc_stall_in(cpu_if_pc_stall),
        .instruction(cpu_if_instruction),
        .ibus_stall(cpu_ibus_stall),

        .ddr_req(ic_ddr_req),
        .ddr_addr(ic_ddr_addr),
        .ddr_ready(ic_ddr_ready),
        .ddr_rdata(ic_ddr_rdata),
        .ddr_valid(ic_ddr_valid)
    );

    // 3B. 8KB Direct-Mapped Write-Back L1 Data Cache
    l1_cache dcache_inst (
        .clk(soc_clk), .reset(soc_reset),
        .awaddr(ram_awaddr), .awvalid(ram_awvalid), .awready(ram_awready),
        .wdata(ram_wdata), .wstrb(ram_wstrb), .wvalid(ram_wvalid), .wready(ram_wready),
        .bresp(ram_bresp), .bvalid(ram_bvalid), .bready(ram_bready),
        .araddr(ram_araddr), .arvalid(ram_arvalid), .arready(ram_arready),
        .rdata(ram_rdata), .rresp(ram_rresp), .rvalid(ram_rvalid), .rready(ram_rready),

        .ddr_req(dc_ddr_req),
        .ddr_we(dc_ddr_we),
        .ddr_addr(dc_ddr_addr),
        .ddr_wdata(dc_ddr_wdata),
        .ddr_ready(dc_ddr_ready),
        .ddr_rdata(dc_ddr_rdata),
        .ddr_valid(dc_ddr_valid)
    );

    // 3C. 2-to-1 DDR Arbiter (D-Cache Priority over I-Cache)
    ddr_arbiter ddr_arb (
        .clk(soc_clk),
        .reset(soc_reset),

        .d_ddr_req(dc_ddr_req),
        .d_ddr_we(dc_ddr_we),
        .d_ddr_addr(dc_ddr_addr),
        .d_ddr_wdata(dc_ddr_wdata),
        .d_ddr_ready(dc_ddr_ready),
        .d_ddr_rdata(dc_ddr_rdata),
        .d_ddr_valid(dc_ddr_valid),

        .i_ddr_req(ic_ddr_req),
        .i_ddr_addr(ic_ddr_addr),
        .i_ddr_ready(ic_ddr_ready),
        .i_ddr_rdata(ic_ddr_rdata),
        .i_ddr_valid(ic_ddr_valid),

        .m_ddr_req(ddr_req),
        .m_ddr_we(ddr_we),
        .m_ddr_addr(ddr_addr),
        .m_ddr_wdata(ddr_wdata),
        .m_ddr_ready(ddr_ready),
        .m_ddr_rdata(ddr_rdata),
        .m_ddr_valid(ddr_valid)
    );

    // 3D. DDR Memory Backend (Simulation Model vs. Xilinx MIG DDR2 Hardware)
`ifndef SYNTHESIS
    assign soc_clk    = CLK100MHZ;
    assign soc_reset  = ~CPU_RESETN;

    // Tie off unused physical DDR2 pins in behavioral simulation
    assign ddr2_addr  = 13'b0;
    assign ddr2_ba    = 3'b0;
    assign ddr2_ras_n = 1'b1;
    assign ddr2_cas_n = 1'b1;
    assign ddr2_we_n  = 1'b1;
    assign ddr2_ck_p  = 1'b0;
    assign ddr2_ck_n  = 1'b1;
    assign ddr2_cke   = 1'b0;
    assign ddr2_cs_n  = 1'b1;
    assign ddr2_dm    = 2'b00;
    assign ddr2_odt   = 1'b0;

    ddr_sim_model #(
        .LATENCY(25),
        .MEM_LINES(16384),
        .PROG_WORDS(4096)
    ) ddr_mem (
        .clk(soc_clk),
        .reset(soc_reset),
        .ddr_req(ddr_req),
        .ddr_we(ddr_we),
        .ddr_addr(ddr_addr),
        .ddr_wdata(ddr_wdata),
        .ddr_ready(ddr_ready),
        .ddr_rdata(ddr_rdata),
        .ddr_valid(ddr_valid)
    );
`else
    // --- Clocking Wizard (100 MHz System Clock + 200 MHz MIG Reference Clock) ---
    wire clk_100m;
    wire clk_200m;
    wire pll_locked;

    clk_wiz_0 sys_clk_gen (
        .clk_out1(clk_100m),
        .clk_out2(clk_200m),
        .resetn(CPU_RESETN),
        .locked(pll_locked),
        .clk_in1(CLK100MHZ)
    );

    // --- MIG UI Clocks, Resets & Calibration Status ---
    wire ui_clk;
    wire ui_clk_sync_rst;
    wire mmcm_locked;
    wire init_calib_complete;

    // Synchronize MIG status/reset from ui_clk into clk_100m
    (* ASYNC_REG = "TRUE" *) reg [1:0] ui_rst_sync_100m;
    (* ASYNC_REG = "TRUE" *) reg [1:0] calib_done_sync_100m;

    always @(posedge clk_100m or negedge CPU_RESETN) begin
        if (!CPU_RESETN) begin
            ui_rst_sync_100m     <= 2'b11;
            calib_done_sync_100m <= 2'b00;
        end else begin
            ui_rst_sync_100m     <= {ui_rst_sync_100m[0], ui_clk_sync_rst};
            calib_done_sync_100m <= {calib_done_sync_100m[0], init_calib_complete};
        end
    end

    // Register high-fanout resets on clk_100m (eliminates cross-clock & LUT-gated reset skew)
    (* max_fanout = 64 *) reg bridge_reset_reg;
    (* max_fanout = 64 *) reg soc_reset_reg;

    always @(posedge clk_100m or negedge CPU_RESETN) begin
        if (!CPU_RESETN) begin
            bridge_reset_reg <= 1'b1;
            soc_reset_reg    <= 1'b1;
        end else begin
            bridge_reset_reg <= (~pll_locked) || ui_rst_sync_100m[1];
            soc_reset_reg    <= (~pll_locked) || ui_rst_sync_100m[1] || (~calib_done_sync_100m[1]);
        end
    end

    wire bridge_reset = bridge_reset_reg;
    assign soc_clk    = clk_100m;
    assign soc_reset  = soc_reset_reg;

    // --- 128-Bit AXI4 Wires (100 MHz Bridge -> Clock Converter) ---
    wire [3:0]   br_awid;
    wire [26:0]  br_awaddr;
    wire [7:0]   br_awlen;
    wire [2:0]   br_awsize;
    wire [1:0]   br_awburst;
    wire         br_awlock;
    wire [3:0]   br_awcache;
    wire [2:0]   br_awprot;
    wire [3:0]   br_awqos;
    wire         br_awvalid;
    wire         br_awready;

    wire [127:0] br_wdata;
    wire [15:0]  br_wstrb;
    wire         br_wlast;
    wire         br_wvalid;
    wire         br_wready;

    wire [3:0]   br_bid;
    wire [1:0]   br_bresp;
    wire         br_bvalid;
    wire         br_bready;

    wire [3:0]   br_arid;
    wire [26:0]  br_araddr;
    wire [7:0]   br_arlen;
    wire [2:0]   br_arsize;
    wire [1:0]   br_arburst;
    wire         br_arlock;
    wire [3:0]   br_arcache;
    wire [2:0]   br_arprot;
    wire [3:0]   br_arqos;
    wire         br_arvalid;
    wire         br_arready;

    wire [3:0]   br_rid;
    wire [127:0] br_rdata;
    wire [1:0]   br_rresp;
    wire         br_rlast;
    wire         br_rvalid;
    wire         br_rready;

    // --- 128-Bit AXI4 Wires (Clock Converter -> MIG ui_clk Domain) ---
    wire [3:0]   mig_awid;
    wire [26:0]  mig_awaddr;
    wire [7:0]   mig_awlen;
    wire [2:0]   mig_awsize;
    wire [1:0]   mig_awburst;
    wire         mig_awlock;
    wire [3:0]   mig_awcache;
    wire [2:0]   mig_awprot;
    wire [3:0]   mig_awregion;
    wire [3:0]   mig_awqos;
    wire         mig_awvalid;
    wire         mig_awready;

    wire [127:0] mig_wdata;
    wire [15:0]  mig_wstrb;
    wire         mig_wlast;
    wire         mig_wvalid;
    wire         mig_wready;

    wire [3:0]   mig_bid;
    wire [1:0]   mig_bresp;
    wire         mig_bvalid;
    wire         mig_bready;

    wire [3:0]   mig_arid;
    wire [26:0]  mig_araddr;
    wire [7:0]   mig_arlen;
    wire [2:0]   mig_arsize;
    wire [1:0]   mig_arburst;
    wire         mig_arlock;
    wire [3:0]   mig_arcache;
    wire [2:0]   mig_arprot;
    wire [3:0]   mig_arregion;
    wire [3:0]   mig_arqos;
    wire         mig_arvalid;
    wire         mig_arready;

    wire [3:0]   mig_rid;
    wire [127:0] mig_rdata;
    wire [1:0]   mig_rresp;
    wire         mig_rlast;
    wire         mig_rvalid;
    wire         mig_rready;

    // --- 256-Bit Cache-Line to 128-Bit AXI4 Burst Bridge ---
    ddr_axi_bridge u_ddr_bridge (
        .clk           (soc_clk),
        .reset         (bridge_reset),

        .ddr_req       (ddr_req),
        .ddr_we        (ddr_we),
        .ddr_addr      (ddr_addr),
        .ddr_wdata     (ddr_wdata),
        .ddr_ready     (ddr_ready),
        .ddr_rdata     (ddr_rdata),
        .ddr_valid     (ddr_valid),

        .m_axi_awid    (br_awid),
        .m_axi_awaddr  (br_awaddr),
        .m_axi_awlen   (br_awlen),
        .m_axi_awsize  (br_awsize),
        .m_axi_awburst (br_awburst),
        .m_axi_awlock  (br_awlock),
        .m_axi_awcache (br_awcache),
        .m_axi_awprot  (br_awprot),
        .m_axi_awqos   (br_awqos),
        .m_axi_awvalid (br_awvalid),
        .m_axi_awready (br_awready),

        .m_axi_wdata   (br_wdata),
        .m_axi_wstrb   (br_wstrb),
        .m_axi_wlast   (br_wlast),
        .m_axi_wvalid  (br_wvalid),
        .m_axi_wready  (br_wready),

        .m_axi_bid     (br_bid),
        .m_axi_bresp   (br_bresp),
        .m_axi_bvalid  (br_bvalid),
        .m_axi_bready  (br_bready),

        .m_axi_arid    (br_arid),
        .m_axi_araddr  (br_araddr),
        .m_axi_arlen   (br_arlen),
        .m_axi_arsize  (br_arsize),
        .m_axi_arburst (br_arburst),
        .m_axi_arlock  (br_arlock),
        .m_axi_arcache (br_arcache),
        .m_axi_arprot  (br_arprot),
        .m_axi_arqos   (br_arqos),
        .m_axi_arvalid (br_arvalid),
        .m_axi_arready (br_arready),

        .m_axi_rid     (br_rid),
        .m_axi_rdata   (br_rdata),
        .m_axi_rresp   (br_rresp),
        .m_axi_rlast   (br_rlast),
        .m_axi_rvalid  (br_rvalid),
        .m_axi_rready  (br_rready)
    );

    // --- Asynchronous AXI4 Clock Domain Crossing (100 MHz <-> MIG ui_clk) ---
    axi_clock_converter_0 u_axi_cdc (
        .s_axi_aclk     (soc_clk),
        .s_axi_aresetn  (~bridge_reset),
        .s_axi_awid     (br_awid),
        .s_axi_awaddr   (br_awaddr),
        .s_axi_awlen    (br_awlen),
        .s_axi_awsize   (br_awsize),
        .s_axi_awburst  (br_awburst),
        .s_axi_awlock   (br_awlock),
        .s_axi_awcache  (br_awcache),
        .s_axi_awprot   (br_awprot),
        .s_axi_awregion (4'd0),
        .s_axi_awqos    (br_awqos),
        .s_axi_awvalid  (br_awvalid),
        .s_axi_awready  (br_awready),
        .s_axi_wdata    (br_wdata),
        .s_axi_wstrb    (br_wstrb),
        .s_axi_wlast    (br_wlast),
        .s_axi_wvalid   (br_wvalid),
        .s_axi_wready   (br_wready),
        .s_axi_bid      (br_bid),
        .s_axi_bresp    (br_bresp),
        .s_axi_bvalid   (br_bvalid),
        .s_axi_bready   (br_bready),
        .s_axi_arid     (br_arid),
        .s_axi_araddr   (br_araddr),
        .s_axi_arlen    (br_arlen),
        .s_axi_arsize   (br_arsize),
        .s_axi_arburst  (br_arburst),
        .s_axi_arlock   (br_arlock),
        .s_axi_arcache  (br_arcache),
        .s_axi_arprot   (br_arprot),
        .s_axi_arregion (4'd0),
        .s_axi_arqos    (br_arqos),
        .s_axi_arvalid  (br_arvalid),
        .s_axi_arready  (br_arready),
        .s_axi_rid      (br_rid),
        .s_axi_rdata    (br_rdata),
        .s_axi_rresp    (br_rresp),
        .s_axi_rlast    (br_rlast),
        .s_axi_rvalid   (br_rvalid),
        .s_axi_rready   (br_rready),

        .m_axi_aclk     (ui_clk),
        .m_axi_aresetn  (~ui_clk_sync_rst),
        .m_axi_awid     (mig_awid),
        .m_axi_awaddr   (mig_awaddr),
        .m_axi_awlen    (mig_awlen),
        .m_axi_awsize   (mig_awsize),
        .m_axi_awburst  (mig_awburst),
        .m_axi_awlock   (mig_awlock),
        .m_axi_awcache  (mig_awcache),
        .m_axi_awprot   (mig_awprot),
        .m_axi_awregion (mig_awregion),
        .m_axi_awqos    (mig_awqos),
        .m_axi_awvalid  (mig_awvalid),
        .m_axi_awready  (mig_awready),
        .m_axi_wdata    (mig_wdata),
        .m_axi_wstrb    (mig_wstrb),
        .m_axi_wlast    (mig_wlast),
        .m_axi_wvalid   (mig_wvalid),
        .m_axi_wready   (mig_wready),
        .m_axi_bid      (mig_bid),
        .m_axi_bresp    (mig_bresp),
        .m_axi_bvalid   (mig_bvalid),
        .m_axi_bready   (mig_bready),
        .m_axi_arid     (mig_arid),
        .m_axi_araddr   (mig_araddr),
        .m_axi_arlen    (mig_arlen),
        .m_axi_arsize   (mig_arsize),
        .m_axi_arburst  (mig_arburst),
        .m_axi_arlock   (mig_arlock),
        .m_axi_arcache  (mig_arcache),
        .m_axi_arprot   (mig_arprot),
        .m_axi_arregion (mig_arregion),
        .m_axi_arqos    (mig_arqos),
        .m_axi_arvalid  (mig_arvalid),
        .m_axi_arready  (mig_arready),
        .m_axi_rid      (mig_rid),
        .m_axi_rdata    (mig_rdata),
        .m_axi_rresp    (mig_rresp),
        .m_axi_rlast    (mig_rlast),
        .m_axi_rvalid   (mig_rvalid),
        .m_axi_rready   (mig_rready)
    );

    // --- Xilinx MIG 7 Series DDR2 Controller (AXI4 Interface Enabled) ---
    mig_7series_0 u_mig_7series_0 (
        // DDR2 Physical Memory Pins
        .ddr2_addr           (ddr2_addr),
        .ddr2_ba             (ddr2_ba),
        .ddr2_cas_n          (ddr2_cas_n),
        .ddr2_ck_n           (ddr2_ck_n),
        .ddr2_ck_p           (ddr2_ck_p),
        .ddr2_cke            (ddr2_cke),
        .ddr2_ras_n          (ddr2_ras_n),
        .ddr2_we_n           (ddr2_we_n),
        .ddr2_dq             (ddr2_dq),
        .ddr2_dqs_n          (ddr2_dqs_n),
        .ddr2_dqs_p          (ddr2_dqs_p),
        .ddr2_cs_n           (ddr2_cs_n),
        .ddr2_dm             (ddr2_dm),
        .ddr2_odt            (ddr2_odt),
        .init_calib_complete (init_calib_complete),

        // User Interface Clocks & Status
        .ui_clk              (ui_clk),
        .ui_clk_sync_rst     (ui_clk_sync_rst),
        .mmcm_locked         (mmcm_locked),
        .aresetn             (~ui_clk_sync_rst),
        .app_sr_req          (1'b0),
        .app_ref_req         (1'b0),
        .app_zq_req          (1'b0),
        .app_sr_active       (),
        .app_ref_ack         (),
        .app_zq_ack          (),

        // AXI4 Slave Interface
        .s_axi_awid          (mig_awid),
        .s_axi_awaddr        (mig_awaddr),
        .s_axi_awlen         (mig_awlen),
        .s_axi_awsize        (mig_awsize),
        .s_axi_awburst       (mig_awburst),
        .s_axi_awlock        (mig_awlock),
        .s_axi_awcache       (mig_awcache),
        .s_axi_awprot        (mig_awprot),
        .s_axi_awqos         (mig_awqos),
        .s_axi_awvalid       (mig_awvalid),
        .s_axi_awready       (mig_awready),

        .s_axi_wdata         (mig_wdata),
        .s_axi_wstrb         (mig_wstrb),
        .s_axi_wlast         (mig_wlast),
        .s_axi_wvalid        (mig_wvalid),
        .s_axi_wready        (mig_wready),

        .s_axi_bid           (mig_bid),
        .s_axi_bresp         (mig_bresp),
        .s_axi_bvalid        (mig_bvalid),
        .s_axi_bready        (mig_bready),

        .s_axi_arid          (mig_arid),
        .s_axi_araddr        (mig_araddr),
        .s_axi_arlen         (mig_arlen),
        .s_axi_arsize        (mig_arsize),
        .s_axi_arburst       (mig_arburst),
        .s_axi_arlock        (mig_arlock),
        .s_axi_arcache       (mig_arcache),
        .s_axi_arprot        (mig_arprot),
        .s_axi_arqos         (mig_arqos),
        .s_axi_arvalid       (mig_arvalid),
        .s_axi_arready       (mig_arready),

        .s_axi_rid           (mig_rid),
        .s_axi_rdata         (mig_rdata),
        .s_axi_rresp         (mig_rresp),
        .s_axi_rlast         (mig_rlast),
        .s_axi_rvalid        (mig_rvalid),
        .s_axi_rready        (mig_rready),

        // System & Reference Clocks
        .sys_clk_i           (clk_100m),
        .clk_ref_i           (clk_200m),
        .sys_rst             (CPU_RESETN)
    );
`endif

    // 4. The VGA Framebuffer (mapped to 0x4000_0000)
    axi_vga_framebuffer vga_ctrl (
        .clk(soc_clk), .reset(soc_reset),
        .awaddr(vga_awaddr), .awvalid(vga_awvalid), .awready(vga_awready),
        .wdata(vga_wdata), .wstrb(vga_wstrb), .wvalid(vga_wvalid), .wready(vga_wready),
        .bresp(vga_bresp), .bvalid(vga_bvalid), .bready(vga_bready),
        .araddr(vga_araddr), .arvalid(vga_arvalid), .arready(vga_arready),
        .rdata(vga_rdata), .rresp(vga_rresp), .rvalid(vga_rvalid), .rready(vga_rready),
        .vga_r(VGA_R), .vga_g(VGA_G), .vga_b(VGA_B),
        .vga_hsync(VGA_HS), .vga_vsync(VGA_VS)
    );

    // 5. The PS/2 Keyboard Controller (mapped to 0x1000_0000)
    axi_ps2_keyboard #(
        .BASE_ADDR(32'h1000_0000)
    ) ps2_ctrl (
        .clk(soc_clk), .reset(soc_reset),
        .ps2_clk(PS2_CLK), .ps2_data(PS2_DATA),
        .awaddr(key_awaddr), .awvalid(key_awvalid), .awready(key_awready),
        .wdata(key_wdata), .wstrb(key_wstrb), .wvalid(key_wvalid), .wready(key_wready),
        .bresp(key_bresp), .bvalid(key_bvalid), .bready(key_bready),
        .araddr(key_araddr), .arvalid(key_arvalid), .arready(key_arready),
        .rdata(key_rdata), .rresp(key_rresp), .rvalid(key_rvalid), .rready(key_rready)
    );

    // 6. The Hardware Timer (mapped to 0x1000_1000)
    axi_hardware_timer #(
        .BASE_ADDR(32'h1000_1000)
    ) timer_ctrl (
        .clk(soc_clk), .reset(soc_reset),
        .awaddr(tim_awaddr), .awvalid(tim_awvalid), .awready(tim_awready),
        .wdata(tim_wdata), .wstrb(tim_wstrb), .wvalid(tim_wvalid), .wready(tim_wready),
        .bresp(tim_bresp), .bvalid(tim_bvalid), .bready(tim_bready),
        .araddr(tim_araddr), .arvalid(tim_arvalid), .arready(tim_arready),
        .rdata(tim_rdata), .rresp(tim_rresp), .rvalid(tim_rvalid), .rready(tim_rready)
    );

endmodule