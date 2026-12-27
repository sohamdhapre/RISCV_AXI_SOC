module multiplier (
    input  wire        clk,            
    input  wire        start,  
    input wire         reset,       
    input  wire [63:0] src1,
    input  wire [63:0] src2,
    input  wire [2:0]  mul_control,
    output wire [63:0] mul_out,
    output reg         ready   
);

    reg [63:0] in_src1, in_src2;
    reg [2:0]  in_ctrl0, in_ctrl1, in_ctrl2, in_ctrl3;
    
    // Stage 0: Lock inputs ONLY on 'start' so WB forwarding changes on Cycle 2 cannot corrupt them!
    always @(posedge clk) begin
        if (start) begin
            in_src1  <= src1;
            in_src2  <= src2;
            in_ctrl0 <= mul_control;
        end
        in_ctrl1 <= in_ctrl0;
        in_ctrl2 <= in_ctrl1;
        in_ctrl3 <= in_ctrl2;
    end

    wire is_signed_1 = (in_ctrl0 == 3'b001) || (in_ctrl0 == 3'b010);
    wire is_signed_2 = (in_ctrl0 == 3'b001);
    wire signed [64:0] src1_ext = { (is_signed_1 & in_src1[63]), in_src1 };
    wire signed [64:0] src2_ext = { (is_signed_2 & in_src2[63]), in_src2 };

    // 3-Stage DSP Multiplier Pipeline
    (* use_dsp = "yes" *) reg signed [129:0] p1, p2, p3;

    always @(posedge clk) begin
        p1 <= src1_ext * src2_ext; // Stage 1
        p2 <= p1;                  // Stage 2
        p3 <= p2;                  // Stage 3
    end

    wire [63:0] lower_64 = p3[63:0];
    wire [63:0] upper_64 = p3[127:64];
    wire [63:0] mulw_ext = {{32{lower_64[31]}}, lower_64[31:0]};
    
    reg [63:0] formatted_res;
    always @(*) begin
        case (in_ctrl3)
            3'b000: formatted_res = lower_64;
            3'b001: formatted_res = upper_64;
            3'b010: formatted_res = upper_64;
            3'b011: formatted_res = upper_64;
            3'b100: formatted_res = mulw_ext;
            default: formatted_res = 64'b0;
        endcase
    end

    assign mul_out = formatted_res;

    // 4 clock edges total from 'start' to valid 'p3':
    // Edge 1 (start): in_src1 latched, wait_count <= 3
    // Edge 2 (wc=3):  p1 latched,      wait_count <= 2
    // Edge 3 (wc=2):  p2 latched,      wait_count <= 1
    // Edge 4 (wc=1):  p3 latched,      ready <= 1, wait_count <= 0
    reg [2:0] wait_count = 0;
    always @(posedge clk) begin
        if (reset) begin            
            wait_count <= 0;
            ready      <= 0;
        end
        else if (start && wait_count == 0) begin
            wait_count <= 3;
            ready      <= 0;
        end 
        else if (wait_count > 1) begin
            wait_count <= wait_count - 1;
            ready      <= 0;
        end 
        else if (wait_count == 1) begin
            ready      <= 1;
            wait_count <= 0;
        end 
        else begin
            ready      <= 0;
        end
    end

endmodule