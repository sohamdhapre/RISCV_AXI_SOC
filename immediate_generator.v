module immediate_generator 
(
    input wire [31:0] instruction_word,
    output reg [63:0] immediate      // Widen output to 64 bits
);

    wire [6:0] opcode = instruction_word[6:0];

    // Combinational logic block to decode the immediate
    always @(*) 
    begin
        case (opcode)
            // I-Type (e.g., ADDI, LW, LD, JALR) 
            // Note: Added RV64I OP-IMM-32 opcode (7'b0011011) for ADDIW, SLLIW, etc.
            7'b0010011, 7'b0000011, 7'b1100111, 7'b0011011: 
            begin
                // Sign-extend bit 31 by 52 bits to fill the 64-bit width
                immediate = { {52{instruction_word[31]}}, instruction_word[31:20] };
            end
            
            // S-Type (e.g., SW, SD - Store Doubleword)
            7'b0100011: 
            begin
                // Sign-extend bit 31 by 52 bits
                immediate = { {52{instruction_word[31]}}, instruction_word[31:25], instruction_word[11:7] };
            end
            
            // B-Type (e.g., BEQ - Branch if Equal)
            7'b1100011: 
            begin
                // Sign-extend bit 31 by 51 bits (plus the 0 LSB makes 52 padded bits total)
                immediate = { {51{instruction_word[31]}}, instruction_word[31], instruction_word[7], instruction_word[30:25], instruction_word[11:8], 1'b0 };
            end
            
            // U-Type (e.g., LUI, AUIPC)
            7'b0110111, 7'b0010111: 
            begin
                // CRITICAL RV64I RULE: U-Type immediates are evaluated as 32-bit signed numbers,
                // and then sign-extended to 64 bits. Therefore, bit 31 must be replicated 32 times.
                immediate = { {32{instruction_word[31]}}, instruction_word[31:12], 12'b0 };
            end
            
            // J-Type (e.g., JAL - Jump and Link)
            7'b1101111: 
            begin
                // Sign-extend bit 31 by 43 bits
                immediate = { {43{instruction_word[31]}}, instruction_word[31], instruction_word[19:12], instruction_word[20], instruction_word[30:21], 1'b0 };
            end
            
            // Default fallback to prevent latches
            default: 
            begin
                immediate = 64'b0;
            end
        endcase
    end

endmodule