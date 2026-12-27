module proc (
    input wire clk,
    input wire reset,
    output wire [15:0] led,
    
    //--------------IF------------------------------
    output wire [31:0] if_pc,
    output wire        if_pc_stall,
    input  wire [31:0] if_instruction,
    input  wire        ibus_stall,

    output wire [31:0] m_axi_awaddr,
    output wire        m_axi_awvalid,
    input  wire        m_axi_awready,
    
    output wire [63:0] m_axi_wdata,
    output wire [7:0]  m_axi_wstrb,
    output wire        m_axi_wvalid,
    input  wire        m_axi_wready,
    
    input  wire [1:0]  m_axi_bresp,
    input  wire        m_axi_bvalid,
    output wire        m_axi_bready,
    
    output wire [31:0] m_axi_araddr,
    output wire        m_axi_arvalid,
    input  wire        m_axi_arready,
    
    input  wire [63:0] m_axi_rdata,
    input  wire [1:0]  m_axi_rresp,
    input  wire        m_axi_rvalid,
    output wire        m_axi_rready
);



    // =========================================================================
    // 1. Wire & Register Declarations by Stage
    // =========================================================================

    // --- Hazard & Forwarding Control Signals ---
    wire        pc_stall;
    wire        if_id_stall;
    wire        if_id_flush;
    wire        id_ex_flush;
    wire [1:0]  forward_a;
    wire [1:0]  forward_b;
    wire        id_ex_stall;   
    wire        ex_mem_flush;

    // --- IF Stage Wires ---
    wire [63:0] if_pc_current;
    wire [63:0] if_pc_next;
    wire [63:0] if_pc_plus_4;
    // wire [31:0] if_instruction;

    // --- ID Stage Wires (Outputs of IF/ID & Decode Logic) ---
    wire [63:0] id_pc;
    wire [31:0] id_instruction;
    wire [1:0]  id_ctrl_branch_jump;
    wire        id_ctrl_mem_read;
    wire [1:0]  id_ctrl_mem_to_reg;
    wire [1:0]  id_ctrl_alu_op;
    wire        id_ctrl_mem_write;
    wire        id_ctrl_alu_src_1;
    wire        id_ctrl_alu_src_2;
    wire        id_ctrl_reg_write;
    wire        id_is_wType;
    wire [63:0] id_reg_read_data1;
    wire [63:0] id_reg_read_data2;
    wire [63:0] id_imm_val;

    // --- EX Stage Wires (Outputs of ID/EX & Execute Logic) ---
    wire        ex_ctrl_reg_write;
    wire        ex_ctrl_mem_read;
    wire        ex_ctrl_mem_write;
    wire        ex_is_wType;
    wire [1:0]  ex_ctrl_mem_to_reg;
    wire [1:0]  ex_ctrl_alu_op;
    wire [1:0]  ex_ctrl_branch_jump;
    wire        ex_ctrl_alu_src_1;
    wire        ex_ctrl_alu_src_2;
    wire [63:0] ex_pc;
    wire [63:0] ex_reg_data1;
    wire [63:0] ex_reg_data2;
    wire [63:0] ex_imm_val;
    wire [4:0]  ex_rs1;
    wire [4:0]  ex_rs2;
    wire [4:0]  ex_rd;
    wire [2:0]  ex_funct3;
    wire [6:0]  ex_funct7;

    reg  [63:0] ex_forwarded_rs1;
    reg  [63:0] ex_forwarded_rs2;
    wire [63:0] ex_alu_operand1;
    wire [63:0] ex_alu_operand2;
    wire [3:0]  ex_alu_ctrl_code;
    wire [63:0] ex_alu_result;
    wire        ex_alu_zero_flag;
    wire        ex_alu_sign_flag;
    wire        ex_alu_unsigned_lt_flag;
    wire        ex_alu_signed_lt_flag;
    wire        ex_pc_src;
    wire [63:0] ex_pc_branch_target;
    wire [63:0] ex_pc_plus_4;

    wire [2:0] ex_mul_control;
    wire mul_ready;
    reg mul_running;
    wire [63:0] mul_result;   

    wire ex_is_M_ext = (ex_ctrl_alu_op == 2'b10) && (ex_funct7 == 7'b0000001);    
    wire ex_is_div   = ex_is_M_ext && ex_funct3[2];
    wire ex_is_mul   = ex_is_M_ext && !ex_funct3[2];

    wire [63:0] div_result;
    wire div_ready;

    wire [63:0] ex_jalr_target;

    // --- MEM Stage Wires (Outputs of EX/MEM & Memory Logic) ---
    wire        mem_ctrl_reg_write;
    wire        mem_ctrl_mem_read;
    wire        mem_ctrl_mem_write;
    wire [1:0]  mem_ctrl_mem_to_reg;
    wire [1:0]  mem_ctrl_branch_jump;
    wire        mem_branch_decision;
    wire [63:0] mem_alu_result;
    wire [63:0] mem_store_data;
    wire [63:0] mem_pc_target;
    wire [63:0] mem_pc_plus_4;
    wire [63:0] mem_imm_val;
    wire [4:0]  mem_rd;
    wire [2:0]  mem_funct3;
    wire [63:0] mem_read_data;

    // --- WB Stage Wires (Outputs of MEM/WB & Writeback Mux) ---
    wire        wb_ctrl_reg_write;
    wire [4:0]  wb_rd;
    wire [63:0] wb_write_data;

    // --- AXI4-Lite Master Wires ---
    wire        bus_stall;
// =========================================================================
    // 2. Stage 1: Instruction Fetch (IF)
    // =========================================================================

    assign if_pc_plus_4 = if_pc_current + 64'd4;

    // Next PC Priority Multiplexer (Resolved from EX stage control/branch targets)
    assign if_pc_next = (ex_ctrl_branch_jump == 2'b11) ? ex_jalr_target :                   // JALR: Target is ALU Result
                        (ex_ctrl_branch_jump == 2'b10) ? ex_pc_branch_target :             // JAL: Target is PC + Imm
                        ((ex_ctrl_branch_jump == 2'b01) & ex_pc_src) ? ex_pc_branch_target : // Branch Taken
                        if_pc_plus_4;                                                      // Default: Sequential PC + 4

    program_counter_reg pc_reg_inst (
        .clk(clk),
        .reset(reset),
        .stall(pc_stall),
        .next_pc(if_pc_next),
        .current_pc(if_pc_current)
    );

    // instruction_fetcher fetch_inst (
    //     .current_pc(if_pc_current),
    //     .current_instruction(if_instruction)
    // );

    assign if_pc = if_pc_current[31:0];


    // --- IF/ID Pipeline Register ---
    if_id_reg if_id_inst (
        .clk(clk),
        .reset(reset),
        .flush(if_id_flush),
        .stall(if_id_stall),
        .if_pc(if_pc_current),
        .if_instruction(if_instruction),
        .id_pc(id_pc),
        .id_instruction(id_instruction)
    );


    // =========================================================================
    // 3. Stage 2: Instruction Decode (ID) & Hazard Detection  & forwarding
    // =========================================================================

    hazard_detection_unit hazard_unit_inst (
        .bus_stall(bus_stall),
        .ibus_stall(ibus_stall),
        .pc_ext_stall(if_pc_stall),
        .if_id_rs1(id_instruction[19:15]),
        .if_id_rs2(id_instruction[24:20]),
        .id_ex_mem_read(ex_ctrl_mem_read),
        .id_ex_rd(ex_rd),
        .id_ex_branch_jump(ex_ctrl_branch_jump),
        .ex_branch_taken(ex_pc_src),
        .ex_is_div(ex_is_div),
        .div_ready(div_ready),
        .ex_is_mul(ex_is_mul),
        .mul_ready(mul_ready),
        .pc_stall(pc_stall),
        .if_id_stall(if_id_stall),
        .if_id_flush(if_id_flush),
        .id_ex_stall(id_ex_stall),
        .id_ex_flush(id_ex_flush),
        .ex_mem_flush(ex_mem_flush)
    );


    main_cu main_ctrl_inst (
        .opcode(id_instruction[6:0]),
        .branch_jump_controller(id_ctrl_branch_jump),
        .mem_read(id_ctrl_mem_read),
        .mem_to_reg(id_ctrl_mem_to_reg),
        .alu_op(id_ctrl_alu_op),
        .is_wType(id_is_wType),
        .mem_write(id_ctrl_mem_write),
        .alu_src_2(id_ctrl_alu_src_2),
        .alu_src_1(id_ctrl_alu_src_1),
        .reg_write(id_ctrl_reg_write)
    );

    // Note: Reads happen in ID, but Writes come back from the WB stage!
    register_file reg_file_inst (
        .clk(clk),
        .write_enable(wb_ctrl_reg_write),
        .rs1(id_instruction[19:15]),
        .rs2(id_instruction[24:20]),
        .rd(wb_rd),
        .write_data(wb_write_data),
        .read_data1(id_reg_read_data1),
        .read_data2(id_reg_read_data2)
    );

    immediate_generator imm_gen_inst (
        .instruction_word(id_instruction),
        .immediate(id_imm_val)
    );

    forwarding_unit fwd_unit_inst (
        .clk(clk),
        .reset(reset),
        .flush(id_ex_flush),
        .stall(id_ex_stall),
        .id_rs1(id_instruction[19:15]),
        .id_rs2(id_instruction[24:20]),
        .ex_rd(ex_rd),
        .ex_reg_write(ex_ctrl_reg_write),
        .mem_rd(mem_rd),
        .mem_reg_write(mem_ctrl_reg_write),
        .forward_a(forward_a),
        .forward_b(forward_b)
    );

    // --- ID/EX Pipeline Register ---
    id_ex_reg id_ex_inst (
        .clk(clk),
        .reset(reset),
        .flush(id_ex_flush),
        // Control Signals In
        .ctrl_reg_write_in(id_ctrl_reg_write),
        .ctrl_mem_read_in(id_ctrl_mem_read),
        .ctrl_mem_write_in(id_ctrl_mem_write),
        .is_wType_in(id_is_wType),
        .ctrl_mem_to_reg_in(id_ctrl_mem_to_reg),
        .ctrl_alu_op_in(id_ctrl_alu_op),
        .ctrl_branch_jump_in(id_ctrl_branch_jump),
        .ctrl_alu_src_1_in(id_ctrl_alu_src_1),
        .ctrl_alu_src_2_in(id_ctrl_alu_src_2),
        // Data In
        .pc_in(id_pc),
        .reg_data1_in(id_reg_read_data1),
        .reg_data2_in(id_reg_read_data2),
        .imm_in(id_imm_val),
        .rs1_in(id_instruction[19:15]),
        .rs2_in(id_instruction[24:20]),
        .rd_in(id_instruction[11:7]),
        .funct3_in(id_instruction[14:12]),
        .funct7_in(id_instruction[31:25]),
        // Control Signals Out
        .ctrl_reg_write_out(ex_ctrl_reg_write),
        .ctrl_mem_read_out(ex_ctrl_mem_read),
        .ctrl_mem_write_out(ex_ctrl_mem_write),
        .is_wType_out(ex_is_wType),
        .ctrl_mem_to_reg_out(ex_ctrl_mem_to_reg),
        .ctrl_alu_op_out(ex_ctrl_alu_op),
        .ctrl_branch_jump_out(ex_ctrl_branch_jump),
        .ctrl_alu_src_1_out(ex_ctrl_alu_src_1),
        .ctrl_alu_src_2_out(ex_ctrl_alu_src_2),
        // Data Out
        .pc_out(ex_pc),
        .reg_data1_out(ex_reg_data1),
        .reg_data2_out(ex_reg_data2),
        .imm_out(ex_imm_val),
        .rs1_out(ex_rs1),
        .rs2_out(ex_rs2),
        .rd_out(ex_rd),
        .funct3_out(ex_funct3),
        .funct7_out(ex_funct7),
        .stall(id_ex_stall)
    );


    // =========================================================================
    // 4. Stage 3: Execute (EX) 
    // =========================================================================

    assign ex_jalr_target = ex_forwarded_rs1 + ex_imm_val;


    wire [63:0] ex_mem_forward_data = mem_alu_result;

    // 3-to-1 Forwarding Multiplexers (Placed BEFORE alu_src_1 and alu_src_2)
    always @(*) begin
        case (forward_a)
            2'b00:   ex_forwarded_rs1 = ex_reg_data1;
            2'b10:   ex_forwarded_rs1 = ex_mem_forward_data;
            2'b01:   ex_forwarded_rs1 = wb_write_data;
            default: ex_forwarded_rs1 = ex_reg_data1;
        endcase

        case (forward_b)
            2'b00:   ex_forwarded_rs2 = ex_reg_data2;
            2'b10:   ex_forwarded_rs2 = ex_mem_forward_data;
            2'b01:   ex_forwarded_rs2 = wb_write_data;
            default: ex_forwarded_rs2 = ex_reg_data2;
        endcase
    end

    // ALU Source Multiplexers
    assign ex_alu_operand1 = (ex_ctrl_alu_src_1) ? ex_pc      : ex_forwarded_rs1;
    assign ex_alu_operand2 = (ex_ctrl_alu_src_2) ? ex_imm_val : ex_forwarded_rs2;

    // EX Stage PC Adders (Using the instruction's own PC from ID/EX)
    assign ex_pc_branch_target = ex_pc + ex_imm_val;
    assign ex_pc_plus_4        = ex_pc + 64'd4;

    alu_cu alu_ctrl_inst (
        .alu_op(ex_ctrl_alu_op),
        .funct3(ex_funct3),
        .funct7(ex_funct7),
        .alu_control(ex_alu_ctrl_code)
    );

    alu alu_inst (
        .alu_control(ex_alu_ctrl_code),
        .src1(ex_alu_operand1),
        .src2(ex_alu_operand2),
        .is_wType(ex_is_wType),
        .out(ex_alu_result),
        .zero(ex_alu_zero_flag),
        .sign(ex_alu_sign_flag),
        .unsigned_lt(ex_alu_unsigned_lt_flag),
        .signed_lt(ex_alu_signed_lt_flag)
    );

    wire ex_branch_eq  = (ex_forwarded_rs1 == ex_forwarded_rs2);
    wire ex_branch_ult = (ex_forwarded_rs1 < ex_forwarded_rs2);
    wire ex_branch_slt = ($signed(ex_forwarded_rs1) < $signed(ex_forwarded_rs2));

    branch_cu branch_verifier (
        .clk(clk),
        .funct3(ex_funct3),
        .zero(ex_branch_eq),
        .sign(ex_alu_sign_flag),
        .unsigned_lt(ex_branch_ult),
        .signed_lt(ex_branch_slt),
        .branch(ex_pc_src)
    );

    mul_cu mul_controller (
        .is_wType(ex_is_wType),
        .funct3(ex_funct3),
        .mul_control(ex_mul_control)
    );

// Wait until any preceding AXI bus transaction in MEM completes before starting MUL
    always @(posedge clk) begin
        if (reset) mul_running <= 0;
        else if (mul_ready) mul_running <= 0;
        else if (ex_is_mul && !bus_stall) mul_running <= 1;
    end
    wire mul_start = ex_is_mul && !mul_running && !bus_stall;

    multiplier mul_inst (
        .clk(clk),           
        .start(mul_start),  
        .reset(reset), 
        .src1(ex_alu_operand1),
        .src2(ex_alu_operand2),
        .mul_control(ex_mul_control),
        .mul_out(mul_result),
        .ready(mul_ready)    
    );


    reg div_running;
    always @(posedge clk) begin
        if (reset) div_running <= 0;
        else if (div_ready) div_running <= 0;
        else if (ex_is_div && !bus_stall) div_running <= 1;
    end
    wire div_start = ex_is_div && !div_running && !bus_stall;

    divider div_inst (
        .clk(clk),
        .reset(reset),
        .start(div_start),
        .src1(ex_alu_operand1),
        .src2(ex_alu_operand2),
        .funct3(ex_funct3),
        .is_wType(ex_is_wType),
        .div_out(div_result),
        .ready(div_ready)
    );

    wire [63:0] ex_math_result = ex_is_div ? div_result :
                                 ex_is_mul ? mul_result : 
                                             ex_alu_result;

    wire [63:0] final_ex_payload = (ex_ctrl_mem_to_reg == 2'b10) ? ex_pc_plus_4 :
                                   (ex_ctrl_mem_to_reg == 2'b11) ? ex_imm_val :
                                   ex_math_result;

    // --- EX/MEM Pipeline Register ---
    ex_mem_reg ex_mem_inst (
        .clk(clk),
        .reset(reset),
        .stall(bus_stall),
        // Control In
        .ctrl_reg_write_in(ex_ctrl_reg_write),
        .ctrl_mem_read_in(ex_ctrl_mem_read),
        .ctrl_mem_write_in(ex_ctrl_mem_write),
        .ctrl_mem_to_reg_in(ex_ctrl_mem_to_reg),
        .ctrl_branch_jump_in(ex_ctrl_branch_jump),
        // Data In (Notice store_data_in gets ex_forwarded_rs2!)
        .branch_decision_in(ex_pc_src),
        .alu_result_in(final_ex_payload),
        .store_data_in(ex_forwarded_rs2),
        .pc_target_in(ex_pc_branch_target),
        .pc_plus_4_in(ex_pc_plus_4),
        .imm_in(ex_imm_val),
        .rd_in(ex_rd),
        .funct3_in(ex_funct3),
        // Control Out
        .ctrl_reg_write_out(mem_ctrl_reg_write),
        .ctrl_mem_read_out(mem_ctrl_mem_read),
        .ctrl_mem_write_out(mem_ctrl_mem_write),
        .ctrl_mem_to_reg_out(mem_ctrl_mem_to_reg),
        .ctrl_branch_jump_out(mem_ctrl_branch_jump),
        // Data Out
        .branch_decision_out(mem_branch_decision),
        .alu_result_out(mem_alu_result),
        .store_data_out(mem_store_data),
        .pc_target_out(mem_pc_target),
        .pc_plus_4_out(mem_pc_plus_4),
        .imm_out(mem_imm_val),
        .rd_out(mem_rd),
        .funct3_out(mem_funct3),
        .flush(ex_mem_flush)
    );


    // =========================================================================
    // 5. Stage 4: Memory (MEM)
    // =========================================================================

    // memory_cu mem_ctrl_inst (
    //     .clk(clk),
    //     .mem_read(mem_ctrl_mem_read),
    //     .mem_write(mem_ctrl_mem_write),
    //     .alu_out(mem_alu_result),
    //     .store_data(mem_store_data),
    //     .read_data(mem_read_data),
    //     .funct3(mem_funct3)
    // );
    

    axi_lite_master axi_master_inst (
        .clk(clk),
        .reset(reset),
        
        // CPU Pipeline Interface
        .cpu_mem_read(mem_ctrl_mem_read),
        .cpu_mem_write(mem_ctrl_mem_write),
        .cpu_addr(mem_alu_result),
        .cpu_write_data(mem_store_data),
        .cpu_funct3(mem_funct3),
        .cpu_read_data(mem_read_data),
        .bus_stall(bus_stall),
        
        // AXI4-Lite Master Output Ports (Exposed to top-level or Block Design)
        .m_axi_awaddr(m_axi_awaddr),
        .m_axi_awvalid(m_axi_awvalid),
        .m_axi_awready(m_axi_awready),
        .m_axi_wdata(m_axi_wdata),
        .m_axi_wstrb(m_axi_wstrb),
        .m_axi_wvalid(m_axi_wvalid),
        .m_axi_wready(m_axi_wready),
        .m_axi_bresp(m_axi_bresp),
        .m_axi_bvalid(m_axi_bvalid),
        .m_axi_bready(m_axi_bready),
        .m_axi_araddr(m_axi_araddr),
        .m_axi_arvalid(m_axi_arvalid),
        .m_axi_arready(m_axi_arready),
        .m_axi_rdata(m_axi_rdata),
        .m_axi_rresp(m_axi_rresp),
        .m_axi_rvalid(m_axi_rvalid),
        .m_axi_rready(m_axi_rready)
    );

    wire [63:0] mem_final_wb_data = (mem_ctrl_mem_to_reg == 2'b01) ? mem_read_data : mem_alu_result;

    // --- MEM/WB Pipeline Register ---
    mem_wb_reg mem_wb_inst (
        .clk(clk),
        .reset(reset),
        .stall(bus_stall),
        // Control In
        .ctrl_reg_write_in(mem_ctrl_reg_write),
        // Data In
        .wb_data_in(mem_final_wb_data),
        .rd_in(mem_rd),
        // Control Out
        .ctrl_reg_write_out(wb_ctrl_reg_write),
        // Data Out
        .wb_data_out(wb_write_data),
        .rd_out(wb_rd)
    );


    // =========================================================================
    // 6. Stage 5: Writeback (WB)
    // =========================================================================

assign led = wb_write_data[15:0];
endmodule