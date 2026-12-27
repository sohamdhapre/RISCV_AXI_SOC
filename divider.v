module divider (
    input  wire clk,
    input  wire reset,
    input  wire start,
    input  wire [63:0] src1,
    input  wire [63:0] src2,
    input  wire [2:0]  funct3,
    input  wire        is_wType,
    output reg  [63:0] div_out,
    output reg         ready
);

    localparam IDLE    = 2'b00;
    localparam COMPUTE = 2'b01;
    localparam DONE    = 2'b10;

    reg [1:0] state, next_state;
    reg [6:0] count; 

    reg [64:0] A; 
    reg [63:0] Q, M; 
    
    reg out_sign_quotient;
    reg out_sign_remainder;
    reg is_div_op; // 1 for DIV, 0 for REM

    // 1. Pre-format inputs (handles 32-bit 'W' variants and signs)
    wire is_signed = (funct3 == 3'b100 || funct3 == 3'b110); // DIV, REM, DIVW, REMW
    wire [63:0] op1 = is_wType ? {{32{is_signed & src1[31]}}, src1[31:0]} : src1;
    wire [63:0] op2 = is_wType ? {{32{is_signed & src2[31]}}, src2[31:0]} : src2;
    
    wire op1_sign = is_signed & op1[63];
    wire op2_sign = is_signed & op2[63];
    
    wire [63:0] abs_op1 = op1_sign ? -op1 : op1;
    wire [63:0] abs_op2 = op2_sign ? -op2 : op2;


    wire [63:0] final_res = is_div_op ? 
                        (out_sign_quotient ? -Q : Q) : 
                        (out_sign_remainder ? -A[63:0] : A[63:0]);

    wire [63:0] orig_dividend = out_sign_remainder ? -Q : Q;

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            ready <= 0;
            div_out <= 0;
        end else begin
            case (state)
                IDLE: begin
                    ready <= 0;
                    if (start) begin
                        // Load Absolute Values
                        A <= 64'b0;
                        Q <= abs_op1;
                        M <= abs_op2;
                        count <= 64;
                        
                        // Determine final signs
                        out_sign_quotient  <= op1_sign ^ op2_sign;
                        out_sign_remainder <= op1_sign;
                        is_div_op          <= (funct3 == 3'b100 || funct3 == 3'b101); 
                        
                        // Protect against divide-by-zero
                        if (abs_op2 == 0) begin
                            state <= DONE; // Skip math if divide by 0
                        end else begin
                            state <= COMPUTE;
                        end
                    end
                end

                COMPUTE: begin
                    // Shift Left and Subtract using 65-bit precision
                    if ({A[63:0], Q[63]} >= {1'b0, M}) begin  
                        A <= {A[63:0], Q[63]} - {1'b0, M};
                        Q <= {Q[62:0], 1'b1};
                    end else begin
                        A <= {A[63:0], Q[63]};
                        Q <= {Q[62:0], 1'b0};
                    end
                    
                    count <= count - 1;
                    if (count == 1) state <= DONE;
                end
                DONE: begin
                    ready <= 1;
                    state <= IDLE; 
                    
                    if (M == 0) begin
                        // FIX: Correct RV64M W-Type divide-by-zero padding
                        div_out <= is_div_op ? {64{1'b1}} : 
                                   (is_wType ? {{32{orig_dividend[31]}}, orig_dividend[31:0]} 
                                             : orig_dividend);
                    end else begin
                        div_out <= is_wType ? {{32{final_res[31]}}, final_res[31:0]} : final_res;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule