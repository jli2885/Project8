module ID(
    input  wire        i_clk,
    input  wire        i_rst,

    // ID stage input
    input  wire [31:0] inst,

    // WB stage input (register file write port)
    input  wire [31:0] wb_data,
    input  wire [ 4:0] wb_rd_waddr,
    input  wire        wb_regwrite,

    // Pipeline state used to pre-compute forwarding selects
    input  wire        ex_valid,
    input  wire        ex_regwrite,
    input  wire        ex_memread,
    input  wire [ 4:0] ex_rd_waddr,
    input  wire        mem_valid,
    input  wire        mem_regwrite,
    input  wire [ 4:0] mem_rd_waddr,

    // ID stage output
    output wire [31:0] rs1_rdata,
    output wire [31:0] rs2_rdata,
    output wire [31:0] imm,

    // Control signals
    output wire        regwrite,
    output wire        memread,
    output wire        memwrite,
    output wire        branch,
    output wire        jal,
    output wire        jalr,
    output wire        ALUsrc,
    output wire        AUIPC,
    output wire        alu_sub,
    output wire        res_sum,
    output wire        res_slt,
    output wire        res_sltu,
    output wire        res_and,
    output wire        res_or,
    output wire        res_xor,
    output wire        res_sll,
    output wire        res_sr,
    output wire        res_lui,
    output wire        res_link,
    output wire        sh_arith,
    output wire        fwd_a_mem,
    output wire        fwd_a_wb,
    output wire        fwd_b_mem,
    output wire        fwd_b_wb
);

    wire [5:0] i_format;
    wire [6:0] opcode;
    wire [2:0] funct3;
    wire [6:0] funct7;
    wire [4:0] rs1_raddr;
    wire [4:0] rs2_raddr;
    wire [4:0] rd_waddr;
    wire       lui;
    wire       alu_op;
    wire       rtype;

    decoder u_decoder(
        .inst(inst),
        .opcode(opcode),
        .funct3(funct3),
        .funct7(funct7),
        .i_rs1_raddr(rs1_raddr),
        .i_rs2_raddr(rs2_raddr),
        .i_rd_waddr(rd_waddr),
        .i_format(i_format)
    );

    control_unit u_control_unit(
        .opcode(opcode),
        .funct3(funct3),
        .ALUsrc(ALUsrc),
        .AUIPC(AUIPC),
        .branch(branch),
        .memread(memread),
        .memwrite(memwrite),
        .regwrite(regwrite),
        .jal(jal),
        .jalr(jalr),
        .lui(lui),
        .alu_op(alu_op),
        .rtype(rtype)
    );

    ALU_Control u_alu_control(
        .alu_op(alu_op),
        .rtype(rtype),
        .branch(branch),
        .jump(jal | jalr),
        .lui(lui),
        .funct3(funct3),
        .funct7b5(funct7[5]),
        .alu_sub(alu_sub),
        .res_sum(res_sum),
        .res_slt(res_slt),
        .res_sltu(res_sltu),
        .res_and(res_and),
        .res_or(res_or),
        .res_xor(res_xor),
        .res_sll(res_sll),
        .res_sr(res_sr),
        .res_lui(res_lui),
        .res_link(res_link),
        .sh_arith(sh_arith)
    );

    Forwarding_Unit u_forwarding(
        .id_rs1_raddr(rs1_raddr),
        .id_rs2_raddr(rs2_raddr),
        .ex_valid(ex_valid),
        .ex_regwrite(ex_regwrite),
        .ex_memread(ex_memread),
        .ex_rd_waddr(ex_rd_waddr),
        .mem_valid(mem_valid),
        .mem_regwrite(mem_regwrite),
        .mem_rd_waddr(mem_rd_waddr),
        .fwd_a_mem(fwd_a_mem),
        .fwd_a_wb(fwd_a_wb),
        .fwd_b_mem(fwd_b_mem),
        .fwd_b_wb(fwd_b_wb)
    );

    rf #(.BYPASS_EN(1)) u_rf(
        .i_clk(i_clk),
        .i_rst(i_rst),
        .i_rs1_raddr(rs1_raddr),
        .i_rs2_raddr(rs2_raddr),
        .i_rd_waddr(wb_rd_waddr),
        .i_rd_wdata(wb_data),
        .i_rd_wen(wb_regwrite),
        .o_rs1_rdata(rs1_rdata),
        .o_rs2_rdata(rs2_rdata)
    );

    imm u_imm(
        .i_inst(inst),
        .i_format(i_format),
        .o_immediate(imm)
    );

endmodule
