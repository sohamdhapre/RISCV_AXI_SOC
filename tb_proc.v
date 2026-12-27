`timescale 1ns / 1ps

module tb_top;

    // -------------------------------------------------------------------------
    // Parameters & Telemetry Constants (Must match mem_test.c)
    // -------------------------------------------------------------------------
    localparam integer MAX_CYCLES = 2000000; // 20 ms @ 100 MHz

    localparam [63:0] MAGIC_PASS    = 64'h0000_0000_5041_5353; // "PASS"
    localparam [63:0] MAGIC_FAIL    = 64'h0000_0000_4641_494C; // "FAIL"
    localparam [63:0] EXPECTED_MASK = 64'h0000_0000_0000_007E; // Bits 1..6 set
    localparam [63:0] REPORT_SIG    = 64'h1234_5678_9ABC_DEF0;

    // VGA_REPORT_BASE = 0x4001_2BC0 -> (0x12BC0 >> 3) = 9592..9599
    localparam integer VGA_REP_IDX = 9592;

    // DDR_REPORT_BASE = 0x8006_0000 -> ddr_addr[18:5] = 12288..12289
    localparam integer DDR_REP_LINE0 = 12288;
    localparam integer DDR_REP_LINE1 = 12289;

    // -------------------------------------------------------------------------
    // DUT I/O Signals
    // -------------------------------------------------------------------------
    reg         clk;
    reg         resetn;
    wire [15:0] led;

    wire [3:0]  vga_r, vga_g, vga_b;
    wire        vga_hs, vga_vs;

    reg         ps2_clk;
    reg         ps2_data;

    // -------------------------------------------------------------------------
    // Monitoring & Captured Telemetry Variables
    // -------------------------------------------------------------------------
    integer cycles;
    integer k;

    reg        report_done;
    reg        led_matched;
    reg [15:0] expected_led;

    reg [63:0] vga_magic, vga_mask, vga_fail_test, vga_fail_step;
    reg [63:0] vga_exp,   vga_act,  vga_checksum,  vga_reserved;

    reg [63:0] ddr_magic, ddr_mask, ddr_fail_test, ddr_fail_step;
    reg [63:0] ddr_exp,   ddr_act,  ddr_checksum,  ddr_reserved;

    reg        ddr_match;

    // -------------------------------------------------------------------------
    // Instantiate Complete SoC
    // -------------------------------------------------------------------------
    top uut (
        .CLK100MHZ (clk),
        .CPU_RESETN(resetn),
        .LED       (led),
        .VGA_R     (vga_r),
        .VGA_G     (vga_g),
        .VGA_B     (vga_b),
        .VGA_HS    (vga_hs),
        .VGA_VS    (vga_vs),
        .PS2_CLK   (ps2_clk),
        .PS2_DATA  (ps2_data)
    );

    // 100 MHz System Clock (10 ns period)
    always #5 clk = ~clk;

    // -------------------------------------------------------------------------
    // Main Simulation Sequence
    // -------------------------------------------------------------------------
    initial begin
        $dumpfile("soc_waves.vcd");
        $dumpvars(0, tb_top);

        clk      = 1'b0;
        resetn   = 1'b0;
        ps2_clk  = 1'b1;
        ps2_data = 1'b1;
        cycles   = 0;

        // Hold active-low reset for 10 cycles
        repeat (10) @(posedge clk);

        // Release reset cleanly away from posedge
        @(negedge clk);
        resetn = 1'b1;

        $display("==================================================================");
        $display("  RV64IM Princeton SoC Simulation: mem_test.c");
        $display("==================================================================");

        report_done = 1'b0;

        // Wait until finish() has written BOTH the uncached VGA report AND
        // evicted both DDR report lines to ddr_mem.
        while ((cycles < MAX_CYCLES) && !report_done) begin
            @(posedge clk);
            #1;
            cycles = cycles + 1;

            if ((uut.vga_ctrl.vram[VGA_REP_IDX + 7] === REPORT_SIG) &&
                (uut.ddr_mem.mem[DDR_REP_LINE1][255:192] === REPORT_SIG)) begin
                report_done = 1'b1;
            end
        end

        if (!report_done) begin
            $display("");
            $display("==================================================================");
            $display("  MEM_TEST TIMEOUT after %0d cycles", cycles);
            $display("==================================================================");
            $display("  PC                = 0x%016h", uut.rv64_cpu.if_pc_current);
            $display("  VGA vram[9592]    = 0x%016h", uut.vga_ctrl.vram[VGA_REP_IDX + 0]);
            $display("  VGA vram[9593]    = 0x%016h", uut.vga_ctrl.vram[VGA_REP_IDX + 1]);
            $display("  VGA vram[9599]    = 0x%016h", uut.vga_ctrl.vram[VGA_REP_IDX + 7]);
            $display("  DDR line1[255:192]= 0x%016h", uut.ddr_mem.mem[DDR_REP_LINE1][255:192]);
            $display("  I-Cache hits/miss = %0d / %0d",
                     uut.icache_inst.hit_count, uut.icache_inst.miss_count);
            $finish;
        end

        // Capture uncached VGA VRAM telemetry report
        vga_magic     = uut.vga_ctrl.vram[VGA_REP_IDX + 0];
        vga_mask      = uut.vga_ctrl.vram[VGA_REP_IDX + 1];
        vga_fail_test = uut.vga_ctrl.vram[VGA_REP_IDX + 2];
        vga_fail_step = uut.vga_ctrl.vram[VGA_REP_IDX + 3];
        vga_exp       = uut.vga_ctrl.vram[VGA_REP_IDX + 4];
        vga_act       = uut.vga_ctrl.vram[VGA_REP_IDX + 5];
        vga_checksum  = uut.vga_ctrl.vram[VGA_REP_IDX + 6];
        vga_reserved  = uut.vga_ctrl.vram[VGA_REP_IDX + 7];

        // Capture evicted DDR telemetry report
        ddr_magic     = uut.ddr_mem.mem[DDR_REP_LINE0][63:0];
        ddr_mask      = uut.ddr_mem.mem[DDR_REP_LINE0][127:64];
        ddr_fail_test = uut.ddr_mem.mem[DDR_REP_LINE0][191:128];
        ddr_fail_step = uut.ddr_mem.mem[DDR_REP_LINE0][255:192];
        ddr_exp       = uut.ddr_mem.mem[DDR_REP_LINE1][63:0];
        ddr_act       = uut.ddr_mem.mem[DDR_REP_LINE1][127:64];
        ddr_checksum  = uut.ddr_mem.mem[DDR_REP_LINE1][191:128];
        ddr_reserved  = uut.ddr_mem.mem[DDR_REP_LINE1][255:192];

        ddr_match = (vga_magic     === ddr_magic)     &&
                    (vga_mask      === ddr_mask)      &&
                    (vga_fail_test === ddr_fail_test) &&
                    (vga_fail_step === ddr_fail_step) &&
                    (vga_exp       === ddr_exp)       &&
                    (vga_act       === ddr_act)       &&
                    (vga_checksum  === ddr_checksum)  &&
                    (vga_reserved  === ddr_reserved);

        // Sample LED status loop (finish() pulses led_code on wb_write_data)
        expected_led = (vga_magic === MAGIC_PASS) ? 16'hACE0 :
                       (16'hFA00 | {8'h00, vga_fail_test[7:0]});
        led_matched = 1'b0;
        for (k = 0; k < 40; k = k + 1) begin
            @(posedge clk);
            #1;
            if (led === expected_led) led_matched = 1'b1;
        end

        // Print telemetry summary
        $display("  Completion cycles : %0d", cycles);
        $display("  I-Cache Hits/Miss : %0d / %0d",
                 uut.icache_inst.hit_count, uut.icache_inst.miss_count);
        $display("  VGA Magic         : 0x%016h", vga_magic);
        $display("  Pass Mask         : 0x%016h (expected 0x%016h)", vga_mask, EXPECTED_MASK);
        $display("    Test 1 (Princeton/Stack) : %s", vga_mask[1] ? "PASS" : "FAIL/SKIP");
        $display("    Test 2 (Subword/Strobes) : %s", vga_mask[2] ? "PASS" : "FAIL/SKIP");
        $display("    Test 3 (DCache Eviction) : %s", vga_mask[3] ? "PASS" : "FAIL/SKIP");
        $display("    Test 4 (Partial Evict)   : %s", vga_mask[4] ? "PASS" : "FAIL/SKIP");
        $display("    Test 5 (ICache/Arbiter)  : %s", vga_mask[5] ? "PASS" : "FAIL/SKIP");
        $display("    Test 6 (MMIO/Bus Errors) : %s", vga_mask[6] ? "PASS" : "FAIL/SKIP");
        $display("  Checksum (Test 5) : 0x%016h", vga_checksum);
        $display("  VGA == DDR Report : %s", ddr_match ? "MATCH" : "MISMATCH");
        $display("  LED Code (0x%04h) : %s", expected_led, led_matched ? "OBSERVED" : "NOT OBSERVED");

        if ((vga_magic     === MAGIC_PASS)    &&
            (vga_mask      === EXPECTED_MASK) &&
            (vga_fail_test === 64'd0)         &&
            (vga_fail_step === 64'd0)         &&
            ddr_match                         &&
            led_matched) begin
            $display("==================================================================");
            $display("  ALL MEM_TEST CHECKS PASSED");
            $display("==================================================================");
        end else begin
            $display("------------------------------------------------------------------");
            $display("  Fail Test ID      : %0d", vga_fail_test);
            $display("  Fail Step         : %0d", vga_fail_step);
            $display("  Expected          : 0x%016h", vga_exp);
            $display("  Actual            : 0x%016h", vga_act);
            $display("==================================================================");
            $display("  MEM_TEST FAILED");
            $display("==================================================================");
        end

        $finish;
    end

endmodule
