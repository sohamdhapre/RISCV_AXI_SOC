module memory_cu (
    input wire clk,
    input wire mem_read,
    input wire mem_write,
    input wire [2:0]  funct3,
    input wire [63:0] alu_out,     
    input wire [63:0] store_data,   
    output reg [63:0] read_data
);

    wire [63:0] raw_mem_read;
    reg  [63:0] formatted_store_data;
    reg  [7:0]  write_mask;
    
    memory data_ram (
        .clk(clk),
        .word_address(alu_out[31:3]),
        .write_data(formatted_store_data),
        .read_data(raw_mem_read),
        .write_mask(write_mask)
    );

    reg [7:0]  byte_ext;
    reg [15:0] half_ext;
    reg [31:0] word_ext;

    always @(*) begin
        case (alu_out[2:0])
            3'b000: byte_ext = raw_mem_read[7:0];
            3'b001: byte_ext = raw_mem_read[15:8];
            3'b010: byte_ext = raw_mem_read[23:16];
            3'b011: byte_ext = raw_mem_read[31:24];
            3'b100: byte_ext = raw_mem_read[39:32];
            3'b101: byte_ext = raw_mem_read[47:40];
            3'b110: byte_ext = raw_mem_read[55:48];
            3'b111: byte_ext = raw_mem_read[63:56];
        endcase

        case (alu_out[2:1])
            2'b00: half_ext = raw_mem_read[15:0];
            2'b01: half_ext = raw_mem_read[31:16];
            2'b10: half_ext = raw_mem_read[47:32];
            2'b11: half_ext = raw_mem_read[63:48];
        endcase

        case (alu_out[2])
            1'b0: word_ext = raw_mem_read[31:0];
            1'b1: word_ext = raw_mem_read[63:32];
        endcase
    end

    always @(*) begin
        read_data = 64'b0; 
        if (mem_read) begin
            case (funct3)
                3'b000: read_data = {{56{byte_ext[7]}}, byte_ext};  // LB
                3'b100: read_data = {56'b0, byte_ext};              // LBU
                3'b001: read_data = {{48{half_ext[15]}}, half_ext}; // LH
                3'b101: read_data = {48'b0, half_ext};              // LHU
                3'b010: read_data = {{32{word_ext[31]}}, word_ext}; // LW                
                3'b110: read_data = {32'b0, word_ext};              // LWU
                3'b011: read_data = raw_mem_read;                   // LD
                default: read_data = 64'b0;
            endcase
        end
    end

    always @(*) begin
        write_mask = 8'b0000_0000;
        formatted_store_data = 64'b0;
        if (mem_write) begin
            case (funct3)
                3'b000: begin
                    formatted_store_data = {8{store_data[7:0]}}; 
                    write_mask = 8'b0000_0001 << alu_out[2:0]; 
                end
                3'b001: begin
                    formatted_store_data = {4{store_data[15:0]}}; 
                    write_mask = 8'b0000_0011 << alu_out[2:0]; 
                end
                3'b010: begin
                    formatted_store_data = {2{store_data[31:0]}}; 
                    write_mask = 8'b0000_1111 << alu_out[2:0]; 
                end
                3'b011: begin
                    formatted_store_data = store_data;
                    write_mask = 8'b1111_1111;
                end
                default: begin
                    formatted_store_data = 64'b0;
                    write_mask = 8'b0;
                end
            endcase
        end
    end
endmodule