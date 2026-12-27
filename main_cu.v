module main_cu
(
    input wire [6:0] opcode,
    output reg [1:0] branch_jump_controller, // 00 = PC+4, 01 = Branch, 10 = JAL, 11 = JALR
    output reg mem_read,
    output reg [1:0] mem_to_reg, //(00 = ALU, 01 = Memory, 10 = PC+4, 11 = immediate(U-Type))
    output reg [1:0] alu_op,
    output reg mem_write,
    output reg alu_src_2,
    output reg alu_src_1,
    output reg reg_write,
    output reg is_wType, 
    output reg is_mul
);

    always @(*) 
    begin

        {branch_jump_controller, mem_read, mem_to_reg, alu_op, mem_write, alu_src_1, alu_src_2, reg_write, is_wType} = 12'b0;
        case (opcode)
            7'b0110011: 
            begin // R-Type (ADD, SUB, AND)
                reg_write = 1;
                alu_src_2   = 0;
                alu_op    = 2'b10; // 10 means "Look at funct3/funct7"
            end
            
            7'b0111011: //RW type
            begin
                reg_write = 1;
                alu_src_2   = 0;
                alu_op    = 2'b10; // 10 means "Look at funct3/funct7"
                is_wType = 1;
            end

            7'b0011011://IW type
            begin
                is_wType = 1;
                alu_src_2 = 1;
                reg_write = 1;
                alu_op = 2'b11; 
            end


            //I-Type Arith
            7'b0010011:
            begin
                alu_src_2 = 1;
                reg_write = 1;
                alu_op = 2'b11; 
            end


            7'b0000011: 
            begin // I-Type Load (LW)
                reg_write  = 1;
                alu_src_2    = 1; // ALU takes Immediate instead of rs2
                mem_read   = 1;
                mem_to_reg = 2'b01; // Register gets data from Memory
                alu_op     = 2'b00; // 00 means "Always ADD" (for addr calculation)
            end

            7'b0100011:
            begin //S-type, Store Word
            mem_write = 1;
            alu_src_2 = 1;
            alu_op = 2'b00;
            end
            
            7'b1100011: 
            begin // B-Type Branch (BEQ)
                branch_jump_controller = 2'b01;
                alu_src_2 = 0;
                alu_op = 2'b01; // 01 means "Always SUB" (for comparison)
            end

            7'b1101111: 
            begin //J-Type jal
                branch_jump_controller = 2'b10;
                // alu_src_2 = 1;
                reg_write = 1;
                mem_to_reg = 2'b10;
            end

            7'b1100111: //jalr
            begin
                branch_jump_controller = 2'b11;
                reg_write = 1;
                mem_to_reg = 2'b10;
                alu_src_2 = 1;
                alu_op = 2'b00;
            end

            7'b0110111: //lui
            begin
                reg_write = 1;
                mem_to_reg = 2'b11;
            end

            7'b0010111: // AUIPC
            begin
                alu_src_1 = 1;      // Route PC to ALU input 1
                alu_src_2 = 1;      // Route Immediate to ALU input 2
                alu_op = 2'b00;     // Force ADD
                reg_write = 1;
                mem_to_reg = 2'b00; // Save ALU Result to Register
            end

            // 7'b0110011:
            // begin 
            //     is_mul = 1;
            //     reg_write = 1;
            // end
            



        endcase
    end
endmodule