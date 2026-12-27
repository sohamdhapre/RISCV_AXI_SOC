module instruction_fetcher 
(
    input wire [63:0] current_pc,
    output wire [31:0] current_instruction
);

    (* rom_style = "block" *) reg [31:0] instruction_memory [0:4095];
    integer i;

    initial 
    begin
        
        for (i = 0; i < 4096; i = i + 1) begin
            instruction_memory[i] = 32'h00000013; // ADDI x0, x0, 0 (Standard NOP)
        end
        $readmemh("/home/soham/RISCV_CPU_1/programs/arcade_os.hex", instruction_memory);    
    end

    
    assign current_instruction = instruction_memory[current_pc[13:2]];

endmodule