module id_ex_reg (
    input wire clk,
    input wire reset,
    input wire flush,
    input wire stall,
    
    // Control Signals In (from main_cu)
    input wire ctrl_reg_write_in,
    input wire ctrl_mem_read_in,
    input wire ctrl_mem_write_in,
    input wire is_wType_in,
    input wire [1:0] ctrl_mem_to_reg_in,
    input wire [1:0] ctrl_alu_op_in,
    input wire [1:0] ctrl_branch_jump_in,
    input wire ctrl_alu_src_1_in,
    input wire ctrl_alu_src_2_in,
    
    // Data In
    input wire [63:0] pc_in,
    input wire [63:0] reg_data1_in,
    input wire [63:0] reg_data2_in,
    input wire [63:0] imm_in,
    input wire [4:0]  rs1_in,
    input wire [4:0]  rs2_in,
    input wire [4:0]  rd_in,
    input wire [2:0]  funct3_in,
    input wire [6:0]  funct7_in,
    
    // Control Signals Out
    output reg ctrl_reg_write_out,
    output reg ctrl_mem_read_out,
    output reg ctrl_mem_write_out,
    output reg is_wType_out,
    output reg [1:0] ctrl_mem_to_reg_out,
    output reg [1:0] ctrl_alu_op_out,
    output reg [1:0] ctrl_branch_jump_out,
    output reg ctrl_alu_src_1_out,
    output reg ctrl_alu_src_2_out,
    
    // Data Out
    output reg [63:0] pc_out,
    output reg [63:0] reg_data1_out,
    output reg [63:0] reg_data2_out,
    output reg [63:0] imm_out,
    output reg [4:0]  rs1_out,
    output reg [4:0]  rs2_out,
    output reg [4:0]  rd_out,
    output reg [2:0]  funct3_out,
    output reg [6:0]  funct7_out
);

    // 1. Control Signals Register Block (Clears on reset OR pipeline flush)
    always @(posedge clk) begin
        if (reset || flush) begin
            ctrl_reg_write_out   <= 1'b0;
            ctrl_mem_read_out    <= 1'b0;
            ctrl_mem_write_out   <= 1'b0;
            is_wType_out         <= 1'b0;
            ctrl_mem_to_reg_out  <= 2'b00;
            ctrl_alu_op_out      <= 2'b00;
            ctrl_branch_jump_out <= 2'b00;
            ctrl_alu_src_1_out   <= 1'b0;
            ctrl_alu_src_2_out   <= 1'b0;
        end else if (!stall) begin
            ctrl_reg_write_out   <= ctrl_reg_write_in;
            ctrl_mem_read_out    <= ctrl_mem_read_in;
            ctrl_mem_write_out   <= ctrl_mem_write_in;
            is_wType_out         <= is_wType_in;
            ctrl_mem_to_reg_out  <= ctrl_mem_to_reg_in;
            ctrl_alu_op_out      <= ctrl_alu_op_in;
            ctrl_branch_jump_out <= ctrl_branch_jump_in;
            ctrl_alu_src_1_out   <= ctrl_alu_src_1_in;
            ctrl_alu_src_2_out   <= ctrl_alu_src_2_in;
        end
    end

    // 2. Data Buses Register Block (Clears ONLY on global reset)
    always @(posedge clk) begin
        if (reset) begin
            pc_out        <= 64'd0;
            reg_data1_out <= 64'd0;
            reg_data2_out <= 64'd0;
            imm_out       <= 64'd0;
            rs1_out       <= 5'd0;
            rs2_out       <= 5'd0;
            rd_out        <= 5'd0;
            funct3_out    <= 3'd0;
            funct7_out    <= 7'd0;
        end else if (!stall) begin
            pc_out        <= pc_in;
            reg_data1_out <= reg_data1_in;
            reg_data2_out <= reg_data2_in;
            imm_out       <= imm_in;
            rs1_out       <= rs1_in;
            rs2_out       <= rs2_in;
            rd_out        <= rd_in;
            funct3_out    <= funct3_in;
            funct7_out    <= funct7_in;
        end
    end

endmodule