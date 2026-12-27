module if_id_reg 
(
    input wire clk,
    input wire reset,
    input wire flush,
    input wire stall,
    
    // Inputs from IF stage
    input wire [63:0] if_pc,
    input wire [31:0] if_instruction,
    
    // Outputs to ID stage
    output reg [63:0] id_pc,
    output reg [31:0] id_instruction
);
    always @(posedge clk)
    begin
        if (reset || flush) 
        begin
            id_instruction <= 32'h00000013; // NOP (ADDI x0, x0, 0)
        end else if (!stall) 
        begin
            id_instruction <= if_instruction;
        end
    end

    // PC only clears on global reset (Saves 64 flip-flops of flush fanout!)
    always @(posedge clk) 
    begin
        if (reset) 
        begin
            id_pc <= 64'd0;
        end else if (!stall) 
        begin
            id_pc <= if_pc;
        end
    end
endmodule