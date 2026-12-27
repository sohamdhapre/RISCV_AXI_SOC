module branch_cu 
(
    input wire       clk,
    input wire [2:0] funct3,
    input wire       zero,
    input wire       sign,
    input wire       unsigned_lt,
    input wire       signed_lt,
    output reg      branch
);

always @ (*)
    begin
    case(funct3)
        3'b000: branch = zero; //beq

        3'b001: branch = !zero; //bne

        3'b100: branch = signed_lt; //blt

        3'b101: branch = !signed_lt; //bge

        3'b110: branch = unsigned_lt;    //bltu
            
        3'b111: branch = !unsigned_lt;   //bgeu

        default: branch = 1'b0;
    endcase
    end

endmodule
