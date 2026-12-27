module mem_wb_reg (
    input  wire        clk,
    input  wire        reset,
    input  wire        stall,

    // Control Signals In
    input  wire        ctrl_reg_write_in,

    // Data In (pre-muxed at end of MEM stage)
    input  wire [63:0] wb_data_in,
    input  wire [4:0]  rd_in,

    // Control Signals Out
    output reg         ctrl_reg_write_out,

    // Data Out
    output reg  [63:0] wb_data_out,
    output reg  [4:0]  rd_out
);
    always @(posedge clk) begin
        if (reset) begin
            ctrl_reg_write_out <= 1'b0;
            wb_data_out        <= 64'b0;
            rd_out             <= 5'b0;
        end else if (!stall) begin
            ctrl_reg_write_out <= ctrl_reg_write_in;
            wb_data_out        <= wb_data_in;
            rd_out             <= rd_in;
        end
    end
endmodule