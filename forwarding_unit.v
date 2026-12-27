module forwarding_unit (
    input wire       clk,
    input wire       reset,
    input wire       flush,
    input wire       stall,

    // Source registers of instruction in ID (about to enter EX)
    input wire [4:0] id_rs1,
    input wire [4:0] id_rs2,

    // Destination register of instruction in EX (about to enter MEM)
    input wire [4:0] ex_rd,
    input wire       ex_reg_write,

    // Destination register of instruction in MEM (about to enter WB)
    input wire [4:0] mem_rd,
    input wire       mem_reg_write,

    // Registered Mux select outputs for the EX stage
    (* max_fanout = "16" *) output reg [1:0] forward_a,
    (* max_fanout = "16" *) output reg [1:0] forward_b
);

    reg [1:0] next_forward_a;
    reg [1:0] next_forward_b;

    always @(*) begin
        // Pre-compute Operand A (rs1) forwarding for the upcoming EX cycle
        if (ex_reg_write && (ex_rd != 5'd0) && (ex_rd == id_rs1))
            next_forward_a = 2'b10; // Distance 1: Will forward from EX/MEM
        else if (mem_reg_write && (mem_rd != 5'd0) && (mem_rd == id_rs1))
            next_forward_a = 2'b01; // Distance 2: Will forward from MEM/WB
        else 
            next_forward_a = 2'b00;

        // Pre-compute Operand B (rs2) forwarding for the upcoming EX cycle
        if (ex_reg_write && (ex_rd != 5'd0) && (ex_rd == id_rs2))
            next_forward_b = 2'b10; // Distance 1: Will forward from EX/MEM
        else if (mem_reg_write && (mem_rd != 5'd0) && (mem_rd == id_rs2))
            next_forward_b = 2'b01; // Distance 2: Will forward from MEM/WB
        else
            next_forward_b = 2'b00;
    end

    always @(posedge clk) begin
        if (reset || flush) begin
            forward_a <= 2'b00;
            forward_b <= 2'b00;
        end else if (!stall) begin
            forward_a <= next_forward_a;
            forward_b <= next_forward_b;
        end
    end

endmodule