module mul_cu
(
    input wire       is_wType,  
    input wire [2:0] funct3,
    output reg [2:0] mul_control
);

    always @(*) begin
       
        if (is_wType && (funct3 == 3'b000)) begin
            mul_control = 3'b100; // MULW (Multiplier module handles 32-bit sign extension)
        end 
        // Otherwise, for all 64-bit multiply instructions, 
        // the required control signal maps exactly to the funct3 bits!
        else begin
            mul_control = funct3; 
            /*
              Maps to:
              3'b000 -> MUL
              3'b001 -> MULH
              3'b010 -> MULHSU
              3'b011 -> MULHU
            */
        end
    end

endmodule