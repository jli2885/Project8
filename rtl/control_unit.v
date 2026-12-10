// Main decoder (ID stage). One flag per instruction class; the EX stage
// only sees pre-decoded, registered control bits.
module control_unit(
    input  wire [6:0] opcode,
    input  wire [2:0] funct3,

    output wire ALUsrc,     // op2 = immediate
    output wire AUIPC,      // op1 = pc
    output wire branch,     // conditional branch with a defined funct3
    output wire memread,
    output wire memwrite,
    output wire regwrite,
    output wire jal,
    output wire jalr,
    output wire lui,
    output wire alu_op,     // OP / OP-IMM
    output wire rtype       // OP (register-register)
);
    // Instruction class, one-hot. A case statement (rather than equality
    // compares) makes an unknown / undefined opcode decode to "no class",
    // i.e. a harmless NOP, exactly like the original decoder.
    reg [8:0] cls;   // {auipc, lui, jalr, jal, branch, store, load, op-imm, op}
    always @(*) begin
        case (opcode)
            7'b0110011: cls = 9'b000000001;
            7'b0010011: cls = 9'b000000010;
            7'b0000011: cls = 9'b000000100;
            7'b0100011: cls = 9'b000001000;
            7'b1100011: cls = 9'b000010000;
            7'b1101111: cls = 9'b000100000;
            7'b1100111: cls = 9'b001000000;
            7'b0110111: cls = 9'b010000000;
            7'b0010111: cls = 9'b100000000;
            default:    cls = 9'b000000000;
        endcase
    end

    wire op_r      = cls[0];
    wire op_i      = cls[1];
    wire op_load   = cls[2];
    wire op_store  = cls[3];
    wire op_branch = cls[4];
    wire op_jal    = cls[5];
    wire op_jalr   = cls[6];
    wire op_lui    = cls[7];
    wire op_auipc  = cls[8];

    assign ALUsrc   = op_i | op_load | op_store | op_jal | op_jalr | op_lui | op_auipc;
    assign AUIPC    = op_auipc;
    // funct3 = 010/011 are not branches; they are never taken.
    assign branch   = op_branch & (funct3[2:1] != 2'b01);
    assign memread  = op_load;
    assign memwrite = op_store;
    assign regwrite = op_r | op_i | op_load | op_jal | op_jalr | op_lui | op_auipc;
    assign jal      = op_jal;
    assign jalr     = op_jalr;
    assign lui      = op_lui;
    assign alu_op   = op_r | op_i;
    assign rtype    = op_r;

endmodule
