module program_counter_reg 
(
    input wire clk,
    input wire reset,
    input wire stall,
    input wire [63:0] next_pc,
    output reg [63:0] current_pc
);

    always @(posedge clk) 
    begin
        if (reset) 
        begin
            current_pc <= 64'h0000_0000_8000_0000;
        end else if (!stall) 
        begin
            current_pc <= next_pc;
        end
    end

endmodule