module ex_mem_reg 
(
    input wire clk, reset, flush, stall,
    
    // Control Signals In (passed from ID/EX)
    input wire ctrl_reg_write_in, ctrl_mem_read_in, ctrl_mem_write_in,
    input wire [1:0] ctrl_mem_to_reg_in, ctrl_branch_jump_in,
    
    // Data In
    input wire branch_decision_in,
    input wire [63:0] alu_result_in, store_data_in, pc_target_in, pc_plus_4_in, imm_in,
    input wire [4:0] rd_in,
    input wire [2:0] funct3_in, // Needed by memory_cu for byte/halfword masks
    
    // Control Signals Out
    output reg ctrl_reg_write_out, ctrl_mem_read_out, ctrl_mem_write_out,
    output reg [1:0] ctrl_mem_to_reg_out, ctrl_branch_jump_out,
    
    // Data Out
    output reg branch_decision_out,
    output reg [63:0] alu_result_out, store_data_out, pc_target_out, pc_plus_4_out, imm_out,
    output reg [4:0] rd_out,
    output reg [2:0] funct3_out
);
    always @(posedge clk) 
    begin
        if (reset || flush) 
        begin
            {ctrl_reg_write_out, ctrl_mem_read_out, ctrl_mem_write_out, 
             ctrl_mem_to_reg_out, ctrl_branch_jump_out, branch_decision_out} <= 0;
            {alu_result_out, store_data_out, pc_target_out, pc_plus_4_out, imm_out} <= 0;
            {rd_out, funct3_out} <= 0;
        end 
        else if (!stall)
        begin
            ctrl_reg_write_out   <= ctrl_reg_write_in;
            ctrl_mem_read_out    <= ctrl_mem_read_in;
            ctrl_mem_write_out   <= ctrl_mem_write_in;
            ctrl_mem_to_reg_out  <= ctrl_mem_to_reg_in;
            ctrl_branch_jump_out <= ctrl_branch_jump_in;
            
            branch_decision_out <= branch_decision_in;
            alu_result_out      <= alu_result_in;
            store_data_out      <= store_data_in;
            pc_target_out       <= pc_target_in;
            pc_plus_4_out       <= pc_plus_4_in;
            imm_out             <= imm_in;
            rd_out              <= rd_in;
            funct3_out          <= funct3_in;
        end
    end
endmodule