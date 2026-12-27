`timescale 1ns / 1ps

module hazard_detection_unit (
    input wire [4:0] if_id_rs1,
    input wire [4:0] if_id_rs2,
    input wire       id_ex_mem_read,
    input wire [4:0] id_ex_rd,
    input wire [1:0] id_ex_branch_jump,
    input wire       ex_branch_taken,
    
    input wire       ex_is_div,
    input wire       div_ready,

    input wire       ex_is_mul,
    input wire       mul_ready,

    input wire       bus_stall,
    input wire       ibus_stall,

    (* max_fanout = "32" *) output wire      pc_ext_stall,
    (* max_fanout = "32" *) output wire      pc_stall,
    (* max_fanout = "32" *) output wire      if_id_stall,
    (* max_fanout = "32" *) output wire      if_id_flush,
    (* max_fanout = "32" *) output wire      id_ex_stall,
    (* max_fanout = "32" *) output wire      id_ex_flush,
    (* max_fanout = "32" *) output wire      ex_mem_flush
);

    wire control_hazard = (id_ex_branch_jump == 2'b10) || 
                          (id_ex_branch_jump == 2'b11) || 
                          ((id_ex_branch_jump == 2'b01) && ex_branch_taken);

    wire load_use_hazard = id_ex_mem_read && (id_ex_rd != 5'd0) && 
                           ((id_ex_rd == if_id_rs1) || (id_ex_rd == if_id_rs2));

    wire div_stall = ex_is_div && !div_ready;

    wire mul_stall = ex_is_mul && !mul_ready;

    wire ex_stall  = div_stall || mul_stall; 

    // External/back-end PC stall (feeds l1_icache.pc_stall_in without a combinational loop)
    assign pc_ext_stall =
        load_use_hazard || ex_stall || bus_stall;

    // Freeze PC on I-cache miss, but allow a resolved EX branch/jump to redirect PC immediately
    assign pc_stall =
        pc_ext_stall || (ibus_stall && !control_hazard);

    assign if_id_stall =
        load_use_hazard || ex_stall || bus_stall;

    assign id_ex_stall =
        ex_stall || bus_stall;

    // Don't flush instructions while a memory transaction is pending.
    // Inject a NOP bubble into ID on an I-cache miss when the back-end is not stalled.
    assign if_id_flush =
        (control_hazard && !bus_stall) || (ibus_stall && !pc_ext_stall);

    assign id_ex_flush =
        !bus_stall &&
        (control_hazard || (load_use_hazard && !ex_stall));

    // A pending bus transaction must not be flushed out of EX/MEM.
    assign ex_mem_flush =
        ex_stall && !bus_stall;

endmodule