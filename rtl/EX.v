module EX(
    input  wire        valid,

    // Register data (from ID/EX) and forwarding sources
    input  wire [31:0] rs1_rdata,
    input  wire [31:0] rs2_rdata,
    input  wire [31:0] mem_result,     // EX/MEM ALU result
    input  wire [31:0] wb_data,        // MEM/WB write data
    input  wire        fwd_a_mem,
    input  wire        fwd_a_wb,
    input  wire        fwd_b_mem,
    input  wire        fwd_b_wb,

    input  wire [31:0] immediate,
    input  wire [31:0] pc,
    input  wire [ 2:0] funct3,

    // Pre-decoded control
    input  wire        memread,
    input  wire        memwrite,
    input  wire        ALUSrc,
    input  wire        AUIPC,
    input  wire        branch,
    input  wire        jal,
    input  wire        jalr,
    input  wire        alu_sub,
    input  wire        res_sum,
    input  wire        res_slt,
    input  wire        res_sltu,
    input  wire        res_and,
    input  wire        res_or,
    input  wire        res_xor,
    input  wire        res_sll,
    input  wire        res_sr,
    input  wire        res_lui,
    input  wire        res_link,
    input  wire        sh_arith,

    // Outputs
    output wire [31:0] fwd_rs1,
    output wire [31:0] fwd_rs2,
    output wire [31:0] ALU_result,
    output wire [31:0] addr,           // adder output = load / store address
    output wire        redirect,       // taken branch or jump
    output wire [31:0] target_pc,
    output wire [31:0] next_pc,

    // Memory-access checks, decided here and registered into EX/MEM so the
    // MEM-stage stall only has to combine them with the cache's busy flag.
    output wire        acc_ok,         // legal, aligned load or store
    output wire        load_ok,        // legal, aligned load
    output wire        acc_trap        // misaligned load or store
);
    wire [31:0] op1;
    wire [31:0] op2;
    wire [31:0] sum;
    wire [31:0] pc4;
    wire [31:0] pc_imm;
    wire        eq, lt, ltu;
    wire        cond;

    // Forwarding muxes (selects come straight from ID/EX flops)
    assign fwd_rs1 = fwd_a_mem ? mem_result : fwd_a_wb ? wb_data : rs1_rdata;
    assign fwd_rs2 = fwd_b_mem ? mem_result : fwd_b_wb ? wb_data : rs2_rdata;

    assign op1 = AUIPC  ? pc        : fwd_rs1;
    assign op2 = ALUSrc ? immediate : fwd_rs2;

    assign pc4    = pc + 32'd4;
    assign pc_imm = pc + immediate;

    alu u_alu (
        .op1(op1),
        .op2(op2),
        .pc4(pc4),
        .sub(alu_sub),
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
        .sh_arith(sh_arith),
        .sum(sum),
        .ALU_result(ALU_result),
        .eq(eq),
        .lt(lt),
        .ltu(ltu)
    );

    // Branch condition: funct3[2:1] selects eq / lt / ltu, funct3[0] inverts.
    assign cond     = (funct3[2] ? (funct3[1] ? ltu : lt) : eq) ^ funct3[0];
    assign redirect = valid & ((branch & cond) | jal | jalr);

    // JAL / branch target: pc + imm. JALR target: (rs1 + imm) & ~1, which is
    // exactly the ALU adder output for JALR.
    assign target_pc = jalr ? {sum[31:1], 1'b0} : pc_imm;
    assign next_pc   = redirect ? target_pc : pc4;
    assign addr      = sum;

    // Same checks as the original MEM-stage Data_Memory, on the address
    // (rs1 + imm = adder output) bits [1:0].
    wire byte_acc  = (funct3 == 3'b000) || (memread && funct3 == 3'b100);
    wire half_acc  = (funct3 == 3'b001) || (memread && funct3 == 3'b101);
    wire word_acc  = (funct3 == 3'b010);
    wire acc_legal = byte_acc || half_acc || word_acc;
    wire acc_mis   = (half_acc && sum[0]) || (word_acc && (sum[1:0] != 2'b00));

    assign acc_ok   = (memread ^ memwrite) && acc_legal && !acc_mis;
    assign load_ok  = memread && acc_legal && !acc_mis;
    assign acc_trap = (memread || memwrite) && acc_mis;

endmodule
