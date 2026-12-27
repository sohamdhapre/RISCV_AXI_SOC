module alu
(
    input  wire [3:0]  alu_control,
    input  wire [63:0] src1,
    input  wire [63:0] src2,
    input  wire        is_wType,
    output reg  [63:0] out,
    output wire        zero,
    output wire        sign,
    output wire        unsigned_lt,
    output wire        signed_lt    
);

    (* max_fanout = "16" *) wire [5:0] s_amt = is_wType ? {1'b0, src2[4:0]} : src2[5:0];

    assign zero        = (src1 == src2);
    assign unsigned_lt = (src1 < src2);
    assign signed_lt   = ($signed(src1) < $signed(src2)); 
    assign sign        = ~out[63];

    wire [63:0] sra_in  = is_wType ? {{32{src1[31]}}, src1[31:0]} : src1;
    wire [63:0] srl_in  = is_wType ? {32'b0, src1[31:0]}          : src1;

    wire [63:0] add_raw = src1 + src2;
    wire [63:0] sub_raw = src1 - src2;
    wire [63:0] sra_raw = $signed(sra_in) >>> s_amt;
    wire [63:0] srl_raw = srl_in >> s_amt;
    wire [63:0] sll_raw = src1 << s_amt;

    always @(*) begin
        case (alu_control)
            4'b0010: out = is_wType ? {{32{add_raw[31]}}, add_raw[31:0]} : add_raw; // ADD / ADDW
            4'b0110: out = is_wType ? {{32{sub_raw[31]}}, sub_raw[31:0]} : sub_raw; // SUB / SUBW
            4'b0000: out = src1 & src2;                                             // AND
            4'b0001: out = src1 | src2;                                             // OR
            4'b0011: out = src1 ^ src2;                                             // XOR
            4'b1101: out = sra_raw;                                                 // SRA / SRAW (Already sign-extended!)
            4'b0101: out = is_wType ? {{32{srl_raw[31]}}, srl_raw[31:0]} : srl_raw; // SRL / SRLW
            4'b0100: out = is_wType ? {{32{sll_raw[31]}}, sll_raw[31:0]} : sll_raw; // SLL / SLLW
            4'b0111: out = {63'b0, signed_lt};                                      // SLT
            4'b1111: out = {63'b0, unsigned_lt};                                    // SLTU
            default: out = 64'b0;
        endcase
    end

endmodule